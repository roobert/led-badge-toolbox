#import "BluetoothInternal.h"

#import "core/BadgeCore.h"

static NSTextField *label(NSView *view, NSRect r, CGFloat size, BOOL bold) {
    NSTextField *l = [NSTextField labelWithString:@""];
    l.frame = r;
    l.font = [NSFont systemFontOfSize:size weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    l.textColor = bold ? NSColor.labelColor : NSColor.secondaryLabelColor;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    [view addSubview:l];
    return l;
}
static NSButton *button(NSView *view, NSRect r, NSString *title, id target, SEL action) {
    NSButton *b = [NSButton buttonWithTitle:title target:target action:action];
    b.frame = r;
    [view addSubview:b];
    return b;
}

@interface FlippedList : NSView
@end
@implementation FlippedList
- (BOOL)isFlipped {
    return YES;
}
@end

// Both domains define error 15. Keep the operation and domain visible.
static NSString *bluetoothFailure(NSString *operation, NSError *error) {
    NSString *domain = error.domain;
    NSString *detail = error.localizedDescription;
    if ([domain isEqual:CBATTErrorDomain]) {
        domain = @"ATT";
        if (error.code == CBATTErrorInsufficientEncryption)
            detail = @"Link needs encryption.";
        else if (error.code == CBATTErrorInsufficientAuthentication)
            detail = @"Authentication required.";
    } else if ([domain isEqual:CBErrorDomain]) {
        domain = @"CB";
        if (error.code == CBErrorConnectionTimeout)
            detail = @"Connection timed out.";
        else if (error.code == CBErrorEncryptionTimedOut)
            detail = @"Encryption timed out.";
    }
    return [NSString stringWithFormat:@"%@ [%@ %ld] %@", operation, domain, (long)error.code, detail];
}

@implementation BadgeRow
- (void)drawRect:(NSRect)dirty {
    [NSColor.textBackgroundColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:12 yRadius:12] fill];
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    _selection = [NSButton checkboxWithTitle:@"" target:self action:@selector(selectRow:)];
    _selection.frame = NSMakeRect(12, 112, 22, 22);
    _selection.enabled = NO;
    _selection.toolTip = @"Include this badge in Send to selected";
    [self addSubview:_selection];
    _identity = label(self, NSMakeRect(40, 112, 305, 22), 14, YES);
    _details = label(self, NSMakeRect(14, 86, 335, 20), 13, NO);
    _status = label(self, NSMakeRect(14, 53, 332, 32), 12, NO);
    _status.maximumNumberOfLines = 2;
    _status.lineBreakMode = NSLineBreakByWordWrapping;
    _connect = button(self, NSMakeRect(12, 11, 150, 34), @"Connect", self, @selector(toggle:));
    _sendButton = button(self, NSMakeRect(170, 11, 178, 34), @"Send to badge", self, @selector(sendPreview:));
    _sendButton.enabled = NO;
    return self;
}
- (void)selectRow:(id)sender {
    [_browser selectionChanged:nil];
}
- (BOOL)ready {
    return _device.state == CBPeripheralStateConnected && _accessReady && _writer &&
           BadgeModelSupported(_model);
}
- (void)refresh {
    _details.stringValue = [NSString stringWithFormat:@"%@  ·  Firmware %@  ·  Battery %@",
                                                      _radioInfo ?: @"—", _version ?: @"—", _charge ?: @"—"];
    if (!self.ready)
        _selection.state = NSControlStateValueOff;
    _selection.enabled = self.ready && !_job;
    _sendButton.enabled = _selection.enabled && _browser.editorSource != nil;
    [_browser selectionChanged:nil];
    _connect.enabled = !_job && _device.state != CBPeripheralStateDisconnecting;
}
- (void)stopAccessCheck {
    [_accessRetry invalidate];
    _accessRetry = nil;
    _accessCharacteristic = nil;
    _accessStarted = 0;
}
- (void)retryAccessRead:(NSInteger)code {
    // The controller can reject the read while the security request is pending.
    // Retry only F058. Never resubmit a write or extend the connection deadline.
    NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - _accessStarted;
    NSTimeInterval delay = elapsed < 4 ? 1 : 3;
    BOOL auth = code == CBATTErrorInsufficientAuthentication;
    if (elapsed + delay >= 60) {
        [self stopAccessCheck];
        [_timeout invalidate];
        _status.stringValue =
            auth ? @"Authentication pending [ATT 5]. Disconnect and reconnect to the paired badge."
                 : @"No encryption [ATT 15]. Disconnect and reconnect to the badge.";
        return;
    }
    _status.stringValue =
        auth ? @"Waiting for authentication [ATT 5]. Complete pairing in macOS if prompted."
             : @"Waiting for encryption [ATT 15]. Enter the badge code in macOS if prompted.";
    __weak BadgeRow *weak = self;
    _accessRetry = [NSTimer
        scheduledTimerWithTimeInterval:delay
                               repeats:NO
                                 block:^(NSTimer *timer) {
                                     BadgeRow *row = weak;
                                     if (!row || row.accessRetry != timer)
                                         return;
                                     row.accessRetry = nil;
                                     if (row.device.state == CBPeripheralStateConnected &&
                                         row.accessCharacteristic)
                                         [row.device readValueForCharacteristic:row.accessCharacteristic];
                                 }];
}
- (void)deadline:(NSTimeInterval)seconds {
    [_timeout invalidate];
    __weak BadgeRow *weak = self;
    _timeout =
        [NSTimer scheduledTimerWithTimeInterval:seconds
                                        repeats:NO
                                          block:^(NSTimer *timer) {
                                              BadgeRow *row = weak;
                                              if (!row)
                                                  return;
                                              [row stopAccessCheck];
                                              row.status.stringValue = @"Timed out. Disconnecting…";
                                              [row.browser.central cancelPeripheralConnection:row.device];
                                          }];
}
- (void)toggle:(id)sender {
    if (_device.state != CBPeripheralStateDisconnected) {
        _accessReady = NO;
        _writer = nil;
        [self refresh];
        _connect.enabled = NO;
        _sendButton.enabled = NO;
        [self stopAccessCheck];
        _status.stringValue = @"Disconnecting…";
        [_browser.central cancelPeripheralConnection:_device];
        return;
    }
    _status.toolTip = nil;
    _status.stringValue = @"Connecting…";
    _connect.title = @"Cancel";
    [_browser.central connectPeripheral:_device options:nil];
    [self deadline:25];
}
- (void)connected {
    _device.delegate = self;
    _connect.title = @"Disconnect";
    _connect.enabled = YES;
    _status.stringValue = @"Reading badge information…";
    [self deadline:25];
    [_device
        discoverServices:@[ BadgeUUID(@"FEE0"), BadgeUUID(@"F055"), BadgeUUID(@"180A"), BadgeUUID(@"180F") ]];
}
- (NSString *)uploadFailure:(NSString *)reason {
    return [NSString stringWithFormat:@"%lu/%lu acknowledged. %@", (unsigned long)(_position / 16),
                                      (unsigned long)(_job.length / 16), reason];
}
- (void)disconnected:(NSString *)reason {
    [_timeout invalidate];
    if (_accessStarted && _device.state == CBPeripheralStateDisconnected &&
        ![_status.stringValue hasPrefix:@"Timed out"]) {
        NSTimeInterval elapsed = NSProcessInfo.processInfo.systemUptime - _accessStarted;
        _status.toolTip = reason;
        reason = [NSString stringWithFormat:@"Access check lost after %.1f s. %@", elapsed, reason];
    }
    [self stopAccessCheck];
    _device.delegate = nil;
    _accessReady = NO;
    _writer = nil;
    _battery = nil;
    _model = nil;
    _version = nil;
    _charge = nil;
    BOOL timedOut = [_status.stringValue hasPrefix:@"Timed out"];
    if (_job) {
        _status.stringValue = [self uploadFailure:timedOut ? @"Packet timed out." : reason];
        _status.toolTip = _status.stringValue;
    } else if (timedOut) {
        _status.stringValue = @"Timed out. Wake the badge and retry.";
    } else {
        _status.stringValue = reason;
    }
    _job = nil;
    _connect.title = @"Connect";
    _connect.enabled = YES;
    [self refresh];
}
- (void)peripheral:(CBPeripheral *)p didDiscoverServices:(NSError *)error {
    if (error || !p.services.count) {
        [_timeout invalidate];
        _status.stringValue = error ? bluetoothFailure(@"Services", error) : @"No compatible service found.";
        return;
    }
    CBService *access = nil;
    BOOL hasInfo = NO, hasUpload = NO;
    for (CBService *s in p.services) {
        if ([s.UUID isEqual:BadgeUUID(@"F055")])
            access = s;
        hasInfo |= [s.UUID isEqual:BadgeUUID(@"180A")];
        hasUpload |= [s.UUID isEqual:BadgeUUID(@"FEE0")];
    }
    if (!access || !hasInfo || !hasUpload) {
        [_timeout invalidate];
        _status.stringValue = @"Missing badge services. Update firmware over USB.";
        return;
    }
    // Leave the protected read as the only outstanding request during pairing.
    [p discoverCharacteristics:@[ BadgeUUID(@"F058") ] forService:access];
}
- (void)discoverAfterAccess:(CBPeripheral *)p {
    [self deadline:25];
    _status.stringValue = @"Reading badge information…";
    for (CBService *s in p.services) {
        if ([s.UUID isEqual:BadgeUUID(@"FEE0")])
            [p discoverCharacteristics:@[ BadgeUUID(@"FEE1") ] forService:s];
        if ([s.UUID isEqual:BadgeUUID(@"180A")])
            [p discoverCharacteristics:@[ BadgeUUID(@"2A24"), BadgeUUID(@"2A26") ] forService:s];
        if ([s.UUID isEqual:BadgeUUID(@"180F")])
            [p discoverCharacteristics:@[ BadgeUUID(@"2A19") ] forService:s];
    }
}
- (void)checkReady {
    if (_model && !BadgeModelSupported(_model)) {
        [_timeout invalidate];
        _status.stringValue = @"Unsupported model. Upload disabled.";
    } else if (self.ready && !_job) {
        [_timeout invalidate];
        _status.stringValue = [NSString stringWithFormat:@"%@ connected", _model];
    }
    [self refresh];
}
- (void)peripheral:(CBPeripheral *)p
    didDiscoverCharacteristicsForService:(CBService *)s
                                   error:(NSError *)error {
    if (error) {
        [_timeout invalidate];
        _status.stringValue =
            bluetoothFailure([NSString stringWithFormat:@"Discover %@", s.UUID.UUIDString], error);
        return;
    }
    if ([s.UUID isEqual:BadgeUUID(@"F055")]) {
        for (CBCharacteristic *c in s.characteristics) {
            if (BadgeSecurityCharacteristic(c)) {
                [self stopAccessCheck];
                _accessCharacteristic = c;
                _accessStarted = NSProcessInfo.processInfo.systemUptime;
                [self deadline:65];
                _status.stringValue = @"Checking access. Pair in macOS if prompted.";
                [p readValueForCharacteristic:c];
                return;
            }
        }
        [_timeout invalidate];
        _status.stringValue = @"USB firmware update required.";
        return;
    }
    for (CBCharacteristic *c in s.characteristics) {
        if ([c.UUID isEqual:BadgeUUID(@"FEE1")] && [s.UUID isEqual:BadgeUUID(@"FEE0")] &&
            (c.properties & CBCharacteristicPropertyWrite) &&
            [p maximumWriteValueLengthForType:CBCharacteristicWriteWithResponse] >= 16)
            _writer = c;
        if (![c.UUID isEqual:BadgeUUID(@"FEE1")] && (c.properties & CBCharacteristicPropertyRead)) {
            if ([c.UUID isEqual:BadgeUUID(@"2A19")])
                _battery = c;
            [p readValueForCharacteristic:c];
        }
    }
    [self checkReady];
}
- (void)peripheral:(CBPeripheral *)p
    didUpdateValueForCharacteristic:(CBCharacteristic *)c
                              error:(NSError *)error {
    if (BadgeSecurityCharacteristic(c)) {
        if (!_accessStarted || c != _accessCharacteristic || p != _device)
            return;
        if ([error.domain isEqual:CBATTErrorDomain] && (error.code == CBATTErrorInsufficientEncryption ||
                                                        error.code == CBATTErrorInsufficientAuthentication)) {
            if (!_accessRetry)
                [self retryAccessRead:error.code];
            return;
        }
        [self stopAccessCheck];
        _accessReady = !error && BadgeReadSecurity(c.value) != BadgeSecurityUnknown;
        if (!_accessReady) {
            [_timeout invalidate];
            _status.toolTip = error.localizedDescription;
            _status.stringValue =
                error ? bluetoothFailure(@"Access F058", error) : @"Unsupported Bluetooth access response.";
        } else {
            [self discoverAfterAccess:p];
        }
        [self checkReady];
        return;
    }
    if (error || !c.value.length) {
        if ([c.UUID isEqual:BadgeUUID(@"2A24")])
            _status.stringValue = @"Could not verify badge model.";
        return;
    }
    if ([c.UUID isEqual:BadgeUUID(@"2A19")]) {
        unsigned level = *(const uint8_t *)c.value.bytes;
        _charge = level <= 100 ? [NSString stringWithFormat:@"%u%%", level] : @"—";
    } else {
        NSString *s = [[NSString alloc] initWithData:c.value encoding:NSUTF8StringEncoding];
        if ([c.UUID isEqual:BadgeUUID(@"2A26")])
            _version = s;
        if ([c.UUID isEqual:BadgeUUID(@"2A24")]) {
            _model = s;
            [self checkReady];
        }
    }
    [self refresh];
}
- (void)peripheral:(CBPeripheral *)p didModifyServices:(NSArray<CBService *> *)invalidated {
    [self stopAccessCheck];
    _accessReady = NO;
    _writer = nil;
    [self refresh];
    [_browser.central cancelPeripheralConnection:p];
}
- (BOOL)canSend {
    if (!self.ready || _job || !_sendButton.enabled)
        return NO;
    return YES;
}
- (void)sendPreview:(id)sender {
    if (![self canSend])
        return;
    [self startUpload:_browser.editorSource ? _browser.editorSource() : nil];
}
- (void)startUpload:(NSData *)preview {
    if (preview.length < 80 || preview.length % 16) {
        _status.stringValue = @"Cannot encode this artwork. Nothing sent.";
        return;
    }
    NSMutableData *packets = [preview mutableCopy];
    // The badge uses the upload time to synchronize its clock, even after
    // a preview has been left on screen for a while.
    NSDateComponents *now = [NSCalendar.currentCalendar
        components:NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond
          fromDate:NSDate.date];
    uint8_t stamp[] = {(uint8_t)now.hour, (uint8_t)now.minute, (uint8_t)now.second};
    [packets replaceBytesInRange:NSMakeRange(41, 3) withBytes:stamp];
    _job = [packets copy];
    _position = 0;
    [self refresh];
    [self writeNext];
}
- (void)writeNext {
    if (_position == _job.length) {
        [_timeout invalidate];
        _job = nil;
        _status.stringValue = @"All packets acknowledged by badge.";
        if (_battery)
            [_device readValueForCharacteristic:_battery];
        [self refresh];
        return;
    }
    _status.stringValue =
        [NSString stringWithFormat:@"Sending packet %lu of %lu…", (unsigned long)(_position / 16 + 1),
                                   (unsigned long)(_job.length / 16)];
    [self deadline:10];
    [_device writeValue:[_job subdataWithRange:NSMakeRange(_position, 16)]
        forCharacteristic:_writer
                     type:CBCharacteristicWriteWithResponse];
}
- (void)peripheral:(CBPeripheral *)p
    didWriteValueForCharacteristic:(CBCharacteristic *)c
                             error:(NSError *)error {
    if (!_job || c != _writer)
        return;
    if (error) {
        [_timeout invalidate];
        _status.stringValue = [self uploadFailure:bluetoothFailure(@"FEE1", error)];
        _status.toolTip = _status.stringValue;
        _job = nil;
        [self refresh];
        return;
    }
    _position += 16;
    [self writeNext];
}
@end

@implementation BadgeBrowser
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    NSView *v = self;
    label(v, NSMakeRect(18, 501, 238, 32), 21, YES).stringValue = @"Bluetooth badges";
    _scanButton = button(v, NSMakeRect(267, 502, 125, 34), @"Discover", self, @selector(toggleScan:));
    _status = label(v, NSMakeRect(18, 460, 374, 36), 13, NO);
    _status.maximumNumberOfLines = 2;
    _status.lineBreakMode = NSLineBreakByWordWrapping;
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(18, 141, 374, 310)];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    scroll.scrollerStyle = NSScrollerStyleOverlay;
    _list = [[FlippedList alloc] initWithFrame:NSMakeRect(0, 0, 360, 310)];
    _empty = [[NSView alloc] initWithFrame:NSMakeRect(18, 245, 374, 100)];
    NSImage *symbol = [NSImage imageWithSystemSymbolName:@"dot.radiowaves.left.and.right"
                                accessibilityDescription:nil];
    NSImageView *icon = [NSImageView imageViewWithImage:symbol];
    icon.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:30
                                                                               weight:NSFontWeightRegular];
    icon.contentTintColor = NSColor.secondaryLabelColor;
    icon.frame = NSMakeRect(157, 57, 60, 40);
    [_empty addSubview:icon];
    NSTextField *instructions = [NSTextField
        wrappingLabelWithString:
            @"Wake your badge and keep it nearby.\nDisconnect it from other apps before discovery."];
    instructions.frame = NSMakeRect(7, 0, 360, 46);
    instructions.alignment = NSTextAlignmentCenter;
    instructions.textColor = NSColor.secondaryLabelColor;
    [_empty addSubview:instructions];
    [self addSubview:_empty];
    scroll.documentView = _list;
    [v addSubview:scroll];
    _previewLabel = label(v, NSMakeRect(18, 106, 374, 23), 14, YES);
    NSTextField *hint = label(v, NSMakeRect(18, 55, 374, 46), 13, NO);
    hint.lineBreakMode = NSLineBreakByWordWrapping;
    hint.maximumNumberOfLines = 3;
    hint.stringValue =
        @"Sending replaces saved messages. Select connected badges to send to several at once.";
    _groupButton =
        button(v, NSMakeRect(174, 15, 218, 36), @"Send to selected", self, @selector(sendSelected:));
    _groupButton.enabled = NO;
    _groupButton.bezelColor = NSColor.controlAccentColor;
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    divider.frame = NSMakeRect(18, 135, 374, 1);
    [v addSubview:divider];
    _rows = [NSMutableDictionary dictionary];
    _status.stringValue = @"Choose Discover to find nearby badges.";
    return self;
}
- (NSArray *)selectedRows {
    NSMutableArray *targets = [NSMutableArray array];
    for (BadgeRow *row in _rows.allValues)
        if (row.selection.state == NSControlStateValueOn)
            [targets addObject:row];
    return targets;
}
- (void)selectionChanged:(id)sender {
    NSArray *targets = self.selectedRows;
    _groupButton.title = targets.count ? [NSString stringWithFormat:@"Send to selected (%lu)", targets.count]
                                       : @"Send to selected";
    BOOL ready = targets.count > 0;
    for (BadgeRow *row in targets)
        ready = ready && row.sendButton.enabled;
    _groupButton.enabled = ready;
}
- (void)sendSelected:(id)sender {
    NSArray *targets = self.selectedRows;
    if (!targets.count)
        return;
    for (BadgeRow *row in targets)
        if (![row canSend]) {
            _status.stringValue = @"Check the selected connections. Nothing sent.";
            return;
        }
    NSData *snapshot = _editorSource ? _editorSource() : nil;
    if (snapshot.length < 80 || snapshot.length % 16) {
        _status.stringValue = @"Cannot encode this artwork. Nothing sent.";
        return;
    }
    _status.stringValue = @"Each badge reports its own upload progress.";
    for (BadgeRow *row in targets)
        [row startUpload:snapshot];
}
- (void)setEditorSummary:(NSString *)value {
    _editorSummary = [value copy];
    [self refreshSource];
}
- (void)refreshSource {
    _previewLabel.stringValue = _editorSummary ?: @"";
    _previewLabel.toolTip = _previewLabel.stringValue;
    for (BadgeRow *row in _rows.allValues)
        [row refresh];
}
- (void)toggleScan:(id)sender {
    if (_central.isScanning)
        [self finishScan];
    else
        [self scan];
}
- (void)scan {
    _requested = YES;
    if (!_central) {
        _status.stringValue = @"Waiting for Bluetooth permission…";
        _central = [[CBCentralManager alloc] initWithDelegate:self queue:nil];
    } else
        [self centralManagerDidUpdateState:_central];
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central.state == CBManagerStatePoweredOn) {
        if (!_requested || central.isScanning)
            return;
        for (BadgeRow *row in _list.subviews.copy) {
            if (row.device.state == CBPeripheralStateDisconnected) {
                [_rows removeObjectForKey:row.device.identifier];
                [row removeFromSuperview];
            }
        }
        [self arrange];
        [central scanForPeripheralsWithServices:BadgeScanServices()
                                        options:@{CBCentralManagerScanOptionAllowDuplicatesKey : @YES}];
        _status.stringValue = @"Scanning for badges…";
        _scanButton.title = @"Stop scan";
        __weak BadgeBrowser *weak = self;
        _scanTimer = [NSTimer scheduledTimerWithTimeInterval:15
                                                     repeats:NO
                                                       block:^(NSTimer *t) {
                                                           [weak finishScan];
                                                       }];
        return;
    }
    [_scanTimer invalidate];
    _scanButton.title = @"Discover";
    for (BadgeRow *row in _rows.allValues)
        [row disconnected:@"Bluetooth unavailable."];
    [_rows removeAllObjects];
    [self selectionChanged:nil];
    _list.subviews = @[];
    [self arrange];
    switch (central.state) {
    case CBManagerStateUnauthorized:
        _status.stringValue = @"Allow Badge Studio in System Settings → Privacy & Security → Bluetooth.";
        break;
    case CBManagerStatePoweredOff:
        _status.stringValue = @"Turn on Bluetooth to scan.";
        break;
    case CBManagerStateUnsupported:
        _status.stringValue = @"Bluetooth LE is unavailable on this Mac.";
        break;
    default:
        _status.stringValue = @"Waiting for the Bluetooth adapter…";
        break;
    }
}
- (void)arrange {
    _empty.hidden = _list.subviews.count > 0;
    NSUInteger i = 0;
    for (BadgeRow *r in _list.subviews)
        [r setFrameOrigin:NSMakePoint(0, 154 * i++)];
    [_list setFrameSize:NSMakeSize(360, MAX(310, i * 154))];
}
- (void)finishScan {
    _requested = NO;
    if (_central.isScanning)
        [_central stopScan];
    [_scanTimer invalidate];
    _scanButton.title = @"Discover";
    _status.stringValue = _rows.count
                              ? @"Choose a badge by its local ID and signal strength."
                              : @"No badges found. Wake the badge and disconnect any other Bluetooth client.";
}
- (void)centralManager:(CBCentralManager *)central
    didDiscoverPeripheral:(CBPeripheral *)p
        advertisementData:(NSDictionary *)ad
                     RSSI:(NSNumber *)rssi {
    if (!_requested)
        return;

    BadgeRow *row = _rows[p.identifier];
    if (!row) {
        row = [[BadgeRow alloc] initWithFrame:NSMakeRect(0, 0, 360, 144)];
        row.device = p;
        row.browser = self;
        _rows[p.identifier] = row;
        [_list addSubview:row];
        [self arrange];
        row.status.stringValue = @"Available";
        [row refresh];
    }
    NSString *name = BadgeName(p, ad, row.advertisedName);
    row.advertisedName = name;
    NSString *shortID = [p.identifier.UUIDString substringToIndex:6];
    row.identity.stringValue = name;
    row.radioInfo = [NSString stringWithFormat:@"%@  ·  %@ dBm", shortID, rssi];
    [row refresh];
    [row.selection setAccessibilityLabel:[NSString stringWithFormat:@"Select %@, %@", name, shortID]];
    row.identity.toolTip = p.identifier.UUIDString;
    _status.stringValue = [NSString stringWithFormat:@"Scanning…  %lu found", (unsigned long)_rows.count];
}
- (void)centralManager:(CBCentralManager *)central didConnectPeripheral:(CBPeripheral *)p {
    if (self.hidden) {
        [central cancelPeripheralConnection:p];
        return;
    }
    [_rows[p.identifier] connected];
}
- (void)centralManager:(CBCentralManager *)central
    didFailToConnectPeripheral:(CBPeripheral *)p
                         error:(NSError *)error {
    [_rows[p.identifier] disconnected:error ? bluetoothFailure(@"Connect", error) : @"Could not connect."];
}
- (void)centralManager:(CBCentralManager *)central
    didDisconnectPeripheral:(CBPeripheral *)p
                      error:(NSError *)error {
    [_rows[p.identifier] disconnected:error ? bluetoothFailure(@"Link", error) : @"Disconnected"];
}
- (BOOL)sending {
    for (BadgeRow *row in _rows.allValues)
        if (row.job)
            return YES;
    return NO;
}
- (void)stop {
    if (!_central)
        return;
    [self finishScan];
    for (BadgeRow *row in _rows.allValues)
        if (row.device.state != CBPeripheralStateDisconnected)
            [_central cancelPeripheralConnection:row.device];
}

@end
