#import "Radio.h"
#import "Session.h"

static double uptime(void) { return NSProcessInfo.processInfo.systemUptime; }
static NSTextField *label(NSView *v, NSRect rect, NSString *s) {
    NSTextField *field = [NSTextField labelWithString:s];
    field.frame = rect;
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    [v addSubview:field];
    return field;
}

static BOOL transientError(NSError *error) {
    if (!error)
        return YES;
    if (![error.domain isEqual:CBErrorDomain])
        return NO;
    switch (error.code) {
    case CBErrorUnknown:
    case CBErrorNotConnected:
    case CBErrorOperationCancelled:
    case CBErrorConnectionTimeout:
    case CBErrorPeripheralDisconnected:
    case CBErrorConnectionFailed:
    case CBErrorConnectionLimitReached:
        return YES;
    default:
        return NO;
    }
}

@implementation Session
- (void)drawRect:(NSRect)dirty {
    [NSColor.textBackgroundColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:10 yRadius:10] fill];
}
- (instancetype)initWithDevice:(CBPeripheral *)p central:(CBCentralManager *)central names:(NSArray *)names {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, 360, 120)]))
        return nil;
    _device = p;
    _central = central;
    _identity = label(self, NSMakeRect(12, 86, 336, 22), @"");
    _identity.font = [NSFont boldSystemFontOfSize:14];
    _status = label(self, NSMakeRect(12, 57, 336, 22), @"Available");
    _status.textColor = NSColor.secondaryLabelColor;
    _source = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(12, 12, 202, 32) pullsDown:NO];
    [_source setAccessibilityLabel:@"Badge source"];
    [_source addItemWithTitle:@"Follow preview"];
    [_source addItemsWithTitles:names];
    [self addSubview:_source];
    _start = [NSButton buttonWithTitle:@"Go live" target:self action:@selector(toggle:)];
    _start.frame = NSMakeRect(222, 11, 126, 34);
    _start.bezelColor = NSColor.controlAccentColor;
    [self addSubview:_start];
    return self;
}
- (void)refreshIdentity {
    NSString *identifier = _device.identifier.UUIDString;
    _identity.stringValue =
        [NSString stringWithFormat:@"%@   ·   %@", _advertised, [identifier substringToIndex:6]];
    _identity.toolTip = [NSString stringWithFormat:@"%@\n%@", _advertised, identifier];
}
- (void)toggle:(id)sender {
    if (_requested) {
        [self stop:nil];
        return;
    }
    if (_closing || _central.state != CBManagerStatePoweredOn)
        return;
    _requested = YES;
    _attempts = 0;
    _reason = nil;
    _status.toolTip = nil;
    _start.title = @"Stop";
    [self connect];
}
- (void)connect {
    if (!_requested || _closing || _central.state != CBManagerStatePoweredOn)
        return;
    _retry = 0;
    _connecting = YES;
    // Core Bluetooth can hold a reconnect request while the badge is out of range.
    _deadline = _recoverable ? 0 : uptime() + 15;
    _status.stringValue = _recoverable ? @"Reconnecting…" : @"Connecting…";
    [_central connectPeripheral:_device options:nil];
}
- (void)connected {
    if (!_requested || _closing) {
        [self close];
        return;
    }
    _connecting = NO;
    _deadline = uptime() + 15;
    _status.stringValue = @"Checking model and stream support…";
    _device.delegate = self;
    [_device discoverServices:@[ BadgeUUID(@"F055"), BadgeUUID(@"180A") ]];
}
- (void)close {
    _closing = YES;
    _deadline = uptime() + 5;
    _start.enabled = _requested && _recoverable;
    if (_start.enabled)
        _status.stringValue = @"Reconnecting…";
    if (_device.state == CBPeripheralStateDisconnected && !_connecting)
        [self lost:nil];
    else
        [_central cancelPeripheralConnection:_device];
}
- (void)stop:(id)sender {
    _requested = _recoverable = NO;
    _retry = 0;
    if (_closing) {
        _start.enabled = NO;
        _status.stringValue = @"Stopping…";
        return;
    }
    if (_stream.busy) {
        _status.stringValue = @"Restoring saved playback…";
        _start.enabled = NO;
        [_stream stop];
    } else
        [self close];
}
- (void)fail:(NSString *)reason {
    _reason = reason;
    _requested = _recoverable = NO;
    if (_stream.busy)
        _reason = [reason stringByAppendingString:@". Check badge playback."];
    [self close];
}
- (void)bluetoothFailure:(NSError *)error {
    if (_recoverable && transientError(error))
        [self close];
    else
        [self fail:error.localizedDescription];
}
- (void)lost:(NSError *)error {
    BOOL retry = _requested && _recoverable && _central.state == CBManagerStatePoweredOn &&
                 transientError(error);
    if (!retry && _requested)
        _reason = error.localizedDescription ?: @"Connection lost.";
    _model = nil;
    _accessRetry = 0;
    _security = nil;
    _accessReady = NO;
    _stream = nil;
    _device.delegate = nil;
    _writer = nil;
    _reply = nil;
    _verified = _closing = _connecting = NO;
    _deadline = 0;
    _start.enabled = YES;
    if (retry) {
        int delay = _attempts ? MIN(30, 1 << (_attempts - 1)) : 0;
        _attempts = MIN(6, _attempts + 1);
        if (!delay) {
            [self connect];
            return;
        }
        _retry = uptime() + delay;
        _status.stringValue = [NSString stringWithFormat:@"Reconnecting in %d s…", delay];
    } else {
        _requested = _recoverable = NO;
        _retry = 0;
        _start.title = @"Go live";
        _status.stringValue = _reason ?: @"Stopped";
        _status.toolTip = _status.stringValue;
    }
}
- (void)tick:(double)now {
    if (_deadline && now >= _deadline) {
        if (_closing)
            [self lost:nil];
        else if (_model && _security && !_accessReady)
            [self fail:@"Pairing timed out. Select PAIR NEW and retry."];
        else if (_recoverable)
            [self close];
        else
            [self fail:@"Badge timed out"];
        return;
    }
    if (_retry && now >= _retry)
        [self connect];
    if (_accessRetry && now >= _accessRetry && !_closing) {
        _accessRetry = 0;
        [_device readValueForCharacteristic:_security];
    }
}
- (BOOL)running {
    // A stop request still needs the link until the badge confirms playback.
    return _requested || _stream.busy || _closing;
}
- (BOOL)live {
    return _requested && _stream.active && !_closing;
}
- (NSString *)sourceName:(Sources *)sources {
    return _source.indexOfSelectedItem ? _source.titleOfSelectedItem : sources.current;
}
- (void)offer:(NSData *)frame name:(NSString *)name {
    if (!self.live)
        return;
    [_stream offer:frame];
    _status.stringValue = [NSString stringWithFormat:@"Live  ·  %@  ·  %lu frames", name, _stream.delivered];
}
- (void)peripheral:(CBPeripheral *)p didDiscoverServices:(NSError *)error {
    if (_closing || !_requested || _connecting || _retry)
        return;
    if (error) {
        [self bluetoothFailure:error];
        return;
    }
    BOOL commands = NO, info = NO;
    for (CBService *s in p.services) {
        if ([s.UUID isEqual:BadgeUUID(@"F055")]) {
            commands = YES;
            [p discoverCharacteristics:@[ BadgeUUID(@"F056"), BadgeUUID(@"F057"), BadgeUUID(@"F058") ]
                            forService:s];
        } else if ([s.UUID isEqual:BadgeUUID(@"180A")]) {
            info = YES;
            [p discoverCharacteristics:@[ BadgeUUID(@"2A24") ] forService:s];
        }
    }
    if (!commands || !info)
        [self fail:@"Needs streaming firmware and model ID"];
}
- (void)peripheral:(CBPeripheral *)p
    didDiscoverCharacteristicsForService:(CBService *)s
                                   error:(NSError *)error {
    if (_closing || !_requested || _connecting || _retry)
        return;
    if (error) {
        [self bluetoothFailure:error];
        return;
    }
    if ([s.UUID isEqual:BadgeUUID(@"180A")]) {
        for (CBCharacteristic *c in s.characteristics)
            if ([c.UUID isEqual:BadgeUUID(@"2A24")] && (c.properties & CBCharacteristicPropertyRead)) {
                _model = c;
                break;
            }
        if (!_model) {
            [self fail:@"Missing model ID"];
            return;
        }
    } else if ([s.UUID isEqual:BadgeUUID(@"F055")]) {
        for (CBCharacteristic *c in s.characteristics) {
            if (BadgeSecurityCharacteristic(c))
                _security = c;
            if ([c.UUID isEqual:BadgeUUID(@"F057")] && (c.properties & CBCharacteristicPropertyWrite))
                _writer = c;
            if ([c.UUID isEqual:BadgeUUID(@"F056")] && (c.properties & CBCharacteristicPropertyNotify))
                _reply = c;
        }
        if (!_security) {
            [self fail:@"USB firmware update required"];
            return;
        }
        if (!_writer || !_reply) {
            [self fail:@"Missing streaming characteristics"];
            return;
        }
    } else
        return;
    if (!_model || !_security)
        return;
    if ([p maximumWriteValueLengthForType:CBCharacteristicWriteWithResponse] < 89) {
        [self fail:@"Requires 89-byte streaming writes"];
        return;
    }
    _deadline = uptime() + 65;
    _status.stringValue = @"Checking access · Pair in macOS if prompted";
    [p readValueForCharacteristic:_security];
}
- (void)beginIfReady {
    if (_stream || !_requested || _closing || !_accessReady || !_verified || !_writer || !_reply.isNotifying)
        return;
    _stream = [BadgeStream new];
    __weak Session *weak = self;
    _stream.write = ^(NSData *bytes) {
        Session *row = weak;
        row.deadline = uptime() + 6;
        [row.device writeValue:bytes forCharacteristic:row.writer type:CBCharacteristicWriteWithResponse];
    };
    _stream.finished = ^(NSString *error) {
        Session *row = weak;
        row.requested = row.recoverable = NO;
        row.reason = error ?: @"Playback restored";
        [row close];
    };
    [_stream start];
}
- (void)peripheral:(CBPeripheral *)p
    didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)c
                                          error:(NSError *)error {
    if (_closing || c != _reply)
        return;
    if (error) {
        [self bluetoothFailure:error];
        return;
    }
    if (!c.isNotifying) {
        [self fail:@"Cannot receive stream results"];
        return;
    }
    [self beginIfReady];
}
- (void)peripheral:(CBPeripheral *)p
    didUpdateValueForCharacteristic:(CBCharacteristic *)c
                              error:(NSError *)error {
    if (_closing || _connecting || _retry || (!_requested && !_stream.busy))
        return;
    if (error) {
        if (c == _security && !_accessReady && [error.domain isEqual:CBATTErrorDomain] &&
            (error.code == CBATTErrorInsufficientAuthentication ||
             error.code == CBATTErrorInsufficientEncryption)) {
            _status.stringValue = @"Waiting for pairing. Enter the code in macOS.";
            _accessRetry = uptime() + 2;
            return;
        }
        [self bluetoothFailure:error];
        return;
    }
    if (c == _security) {
        if (BadgeReadSecurity(c.value) == BadgeSecurityUnknown) {
            [self fail:@"USB firmware update required"];
            return;
        }
        _accessReady = YES;
        _accessRetry = 0;
        _deadline = uptime() + 10;
        _status.stringValue = @"Checking badge model…";
        [p readValueForCharacteristic:_model];
        return;
    }
    if (c == _model && _accessReady) {
        NSString *model = [[NSString alloc] initWithData:c.value encoding:NSUTF8StringEncoding];
        if (!BadgeModelSupported(model)) {
            [self fail:@"Unsupported badge model"];
            return;
        }
        _verified = YES;
        [p setNotifyValue:YES forCharacteristic:_reply];
    } else if (c == _reply && _stream.awaiting) {
        if (c.value.length != 1) {
            [self fail:@"Unexpected streaming response"];
            return;
        }
        [_stream result:*(const uint8_t *)c.value.bytes];
        [self checkIdle];
    }
}
- (void)checkIdle {
    if (self.live && (!_recoverable || _attempts)) {
        _recoverable = YES;
        _attempts = 0;
        if (_didStart)
            _didStart(self);
    }
    if (!_closing && !_stream.awaiting)
        _deadline = 0;
}
- (void)peripheral:(CBPeripheral *)p
    didWriteValueForCharacteristic:(CBCharacteristic *)c
                             error:(NSError *)error {
    if (_closing || c != _writer)
        return;
    if (error) {
        [self bluetoothFailure:error];
        return;
    }
    [_stream ack];
    [self checkIdle];
}
- (void)peripheral:(CBPeripheral *)p didModifyServices:(NSArray *)services {
    [self fail:@"Services changed. Discover again"];
}
@end

@interface DeviceList : NSView
@end
@implementation DeviceList
- (BOOL)isFlipped {
    return YES;
}
@end

@interface Radio () <CBCentralManagerDelegate>
@end
@implementation Radio {
    CBCentralManager *central;
    NSMutableDictionary<NSUUID *, Session *> *rows;
    DeviceList *list;
    NSView *empty;
    Sources *sources;
    NSButton *scan, *stop;
    NSTextField *notice;
    double scanEnd;
}
- (instancetype)initWithFrame:(NSRect)frame sources:(Sources *)model {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    sources = model;
    rows = [NSMutableDictionary dictionary];
    NSTextField *title = label(self, NSMakeRect(18, 501, 238, 32), @"Bluetooth badges");
    title.font = [NSFont boldSystemFontOfSize:21];
    scan = [NSButton buttonWithTitle:@"Discover" target:self action:@selector(discover:)];
    scan.frame = NSMakeRect(267, 502, 125, 34);
    [self addSubview:scan];
    notice = label(self, NSMakeRect(18, 460, 374, 36), @"Discover a badge to start streaming.");
    notice.textColor = NSColor.secondaryLabelColor;
    notice.maximumNumberOfLines = 2;
    notice.lineBreakMode = NSLineBreakByWordWrapping;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(18, 66, 374, 385)];
    scroll.hasVerticalScroller = YES;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    scroll.drawsBackground = NO;
    list = [[DeviceList alloc] initWithFrame:NSMakeRect(0, 0, 360, 385)];
    empty = [[NSView alloc] initWithFrame:NSMakeRect(18, 208, 374, 100)];
    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"dot.radiowaves.left.and.right"
                                accessibilityDescription:nil];
    NSImageView *icon = [NSImageView imageViewWithImage:symbol];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:30
                                                                               weight:NSFontWeightRegular];
    icon.contentTintColor = NSColor.secondaryLabelColor;
    icon.frame = NSMakeRect(157, 57, 60, 40);
    [empty addSubview:icon];
    NSTextField *instructions = [NSTextField
        wrappingLabelWithString:
            @"Wake your badge and keep it nearby.\nDisconnect it from other apps before discovery."];
    instructions.frame = NSMakeRect(7, 0, 360, 46);
    instructions.alignment = NSTextAlignmentCenter;
    instructions.textColor = NSColor.secondaryLabelColor;
    [empty addSubview:instructions];
    [self addSubview:empty];
    scroll.documentView = list;
    [self addSubview:scroll];
    stop = [NSButton buttonWithTitle:@"Stop all streams" target:self action:@selector(stopAll:)];
    stop.enabled = NO;
    stop.frame = NSMakeRect(18, 15, 374, 36);
    [self addSubview:stop];
    return self;
}
- (void)discover:(id)sender {
    if (!central)
        central = [[CBCentralManager alloc] initWithDelegate:self queue:nil];
    else if (central.isScanning) {
        [central stopScan];
        scan.title = @"Discover";
        notice.stringValue = rows.count ? @"Choose a source, then Go live." : @"Discovery stopped.";
    } else
        [self centralManagerDidUpdateState:central];
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)manager {
    if (manager.state != CBManagerStatePoweredOn) {
        scan.title = @"Discover";
        for (Session *row in rows.allValues)
            [row lost:nil];
        notice.stringValue = manager.state == CBManagerStateUnauthorized
                                 ? @"Allow Bluetooth in System Settings."
                                 : @"Waiting for Bluetooth…";
        return;
    }
    for (Session *row in rows.allValues)
        if (!row.running) {
            [rows removeObjectForKey:row.device.identifier];
            [row removeFromSuperview];
        }
    [self arrange];
    scan.title = @"Stop scan";
    scanEnd = uptime() + 15;
    [central scanForPeripheralsWithServices:BadgeScanServices()
                                    options:@{CBCentralManagerScanOptionAllowDuplicatesKey : @YES}];
    notice.stringValue = @"Looking for badges…";
}
- (void)arrange {
    empty.hidden = list.subviews.count > 0;
    int i = 0;
    for (Session *row in list.subviews)
        row.frameOrigin = NSMakePoint(0, 130 * i++);
    list.frameSize = NSMakeSize(360, MAX(385, 130 * i));
}
- (void)centralManager:(CBCentralManager *)c
    didDiscoverPeripheral:(CBPeripheral *)p
        advertisementData:(NSDictionary *)ad
                     RSSI:(NSNumber *)rssi {
    Session *row = rows[p.identifier];
    if (!row) {
        row = [[Session alloc] initWithDevice:p central:c names:sources.names];
        // Send the current frame on entry, even at the slowest preview rate.
        Sources *model = sources;
        row.didStart = ^(Session *session) {
            NSString *name = [session sourceName:model];
            [session offer:[model frame:name time:uptime()] name:name];
        };
        rows[p.identifier] = row;
        [list addSubview:row];
        [self arrange];
    }
    row.advertised = BadgeName(p, ad, row.advertised);
    [row refreshIdentity];
    notice.stringValue = @"Choose a source, then Go live.";
}
- (void)centralManager:(CBCentralManager *)c didConnectPeripheral:(CBPeripheral *)p {
    [rows[p.identifier] connected];
}
- (void)centralManager:(CBCentralManager *)c
    didFailToConnectPeripheral:(CBPeripheral *)p
                         error:(NSError *)error {
    [rows[p.identifier] lost:error];
}
- (void)centralManager:(CBCentralManager *)c
    didDisconnectPeripheral:(CBPeripheral *)p
                      error:(NSError *)error {
    [rows[p.identifier] lost:error];
}
- (void)tick:(double)now {
    stop.enabled = self.running;
    if (central.isScanning && now >= scanEnd) {
        scan.title = @"Discover";
        [central stopScan];
        if (!rows.count)
            notice.stringValue = @"No badges found. Wake one and retry.";
    }
    for (Session *row in rows.allValues)
        [row tick:now];
}
- (void)stopAll:(id)sender {
    if (central.isScanning)
        [self discover:nil];
    for (Session *row in rows.allValues)
        if (row.requested)
            [row stop:nil];
}
- (NSSet *)activeSources {
    NSMutableSet *selected = [NSMutableSet set];
    for (Session *row in rows.allValues)
        if (row.live)
            [selected addObject:[row sourceName:sources]];
    return selected;
}
- (void)publish:(NSDictionary<NSString *, NSData *> *)frames {
    for (Session *row in rows.allValues) {
        if (!row.live)
            continue;
        NSString *name = [row sourceName:sources];
        [row offer:frames[name] name:name];
    }
}
- (NSString *)summary {
    int live = 0, pending = 0;
    for (Session *row in rows.allValues) {
        if (row.live)
            live++;
        else if (row.recoverable)
            pending++;
    }
    if (!pending)
        return live ? [NSString stringWithFormat:@"%d live", live] : @"Preview";
    if (!live)
        return pending == 1 ? @"Reconnecting…" : [NSString stringWithFormat:@"%d reconnecting", pending];
    return [NSString stringWithFormat:@"%d live · %d reconnecting", live, pending];
}
- (BOOL)running {
    for (Session *row in rows.allValues)
        if (row.running)
            return YES;
    return NO;
}
@end
