#import "NameSession.h"

@interface NameSession ()
@property NSTimer *timeout;
@property CBCharacteristic *security;

@property CBCharacteristic *configWriter, *configReply;
@property(copy) NSString *model, *requestedName;
@property(readwrite) RenamePhase renamePhase;
@property(copy) void (^changed)(NSString *message, BOOL finished);
@property(readwrite) NSString *savedName;
@property BOOL nameAck, nameResult;
@end

@implementation NameSession
- (instancetype)initWithDevice:(CBPeripheral *)device changed:(void (^)(NSString *, BOOL))changed {
    if ((self = [super init])) {
        _device = device;
        _securityMode = BadgeSecurityUnknown;
        _changed = [changed copy];
    }
    return self;
}
- (void)disconnected {
    if (_renamePhase == RenameRestart)
        [self finishRename:@"Name saved. Checking for the new name…"];
    else
        [self finishRename:_renamePhase == RenameIdle
                               ? @"Disconnected."
                               : @"Write interrupted. Restart the badge and check its name."];
}
- (void)stop {
    [_timeout invalidate];
    if (_device.delegate == self)
        _device.delegate = nil;
    _security = _configWriter = _configReply = nil;
    _renamePhase = RenameIdle;
    _changed = nil;
}
- (void)finishRename:(NSString *)message {
    void (^completion)(NSString *, BOOL) = _changed;
    [self stop];
    if (completion)
        completion(message, YES);
}
- (void)deadline:(double)seconds {
    [_timeout invalidate];
    __weak NameSession *weak = self;
    _timeout = [NSTimer scheduledTimerWithTimeInterval:seconds
                                               repeats:NO
                                                 block:^(NSTimer *timer) {
                                                     [weak timedOut];
                                                 }];
}
- (void)timedOut {
    if (_renamePhase == RenameRestart)
        [self disconnected];
    else
        [self finishRename:_renamePhase == RenameIdle
                               ? @"Badge check timed out. Try reconnecting."
                               : @"Write timed out. Restart the badge and check its name."];
}
- (void)inspect {
    _device.delegate = self;
    [self deadline:12];
    [_device discoverServices:@[ BadgeUUID(@"180A"), BadgeUUID(@"F055") ]];
}
- (void)peripheral:(CBPeripheral *)p didDiscoverServices:(NSError *)error {
    if (error) {
        [self finishRename:@"Cannot read badge services."];
        return;
    }
    BOOL info = NO, config = NO;
    for (CBService *service in p.services) {
        if ([service.UUID isEqual:BadgeUUID(@"180A")]) {
            info = YES;
            [p discoverCharacteristics:@[ BadgeUUID(@"2A24") ] forService:service];
        } else if ([service.UUID isEqual:BadgeUUID(@"F055")]) {
            config = YES;
            [p discoverCharacteristics:@[ BadgeUUID(@"F056"), BadgeUUID(@"F057"), BadgeUUID(@"F058") ]
                            forService:service];
        }
    }
    if (!info || !config)
        [self finishRename:@"This firmware does not expose badge naming."];
}
- (void)checkReady {
    if (self.canRename) {
        [_timeout invalidate];
        self.changed([NSString stringWithFormat:@"%@ connected. Enter up to %lu UTF-8 bytes.", _model,
                                                (unsigned long)self.nameLimit],
                     NO);
    }
}
- (void)peripheral:(CBPeripheral *)p
    didDiscoverCharacteristicsForService:(CBService *)service
                                   error:(NSError *)error {
    if (error) {
        [self finishRename:@"Cannot read badge characteristics."];
        return;
    }
    if ([service.UUID isEqual:BadgeUUID(@"180A")]) {
        for (CBCharacteristic *c in service.characteristics)
            if ([c.UUID isEqual:BadgeUUID(@"2A24")] && (c.properties & CBCharacteristicPropertyRead)) {
                [p readValueForCharacteristic:c];
                return;
            }
        [self finishRename:@"Missing badge model."];
        return;
    }
    if (![service.UUID isEqual:BadgeUUID(@"F055")])
        return;
    for (CBCharacteristic *c in service.characteristics) {
        if (BadgeSecurityCharacteristic(c))
            _security = c;
        if ([c.UUID isEqual:BadgeUUID(@"F056")] && (c.properties & CBCharacteristicPropertyNotify))
            _configReply = c;
        if ([c.UUID isEqual:BadgeUUID(@"F057")] && (c.properties & CBCharacteristicPropertyWrite))
            _configWriter = c;
    }
    if (!_configReply || !_configWriter)
        [self finishRename:@"This firmware does not support name updates."];
    else if (_security) {
        [self deadline:65];
        self.changed(@"Checking Bluetooth access. Complete pairing in macOS if prompted.", NO);
        [p readValueForCharacteristic:_security];
    } else
        [self finishRename:@"Install the native pairing firmware over USB."];
}
- (void)peripheral:(CBPeripheral *)p
    didUpdateNotificationStateForCharacteristic:(CBCharacteristic *)c
                                          error:(NSError *)error {
    if (c != _configReply || !_renamePhase || _renamePhase == RenameRestart)
        return;
    if (error || !c.isNotifying)
        [self finishRename:@"Notifications unavailable. Check the name after restart."];
    else if (_renamePhase == RenameSubscribe)
        [self writeRename:RenameSet];
}
- (void)peripheral:(CBPeripheral *)p
    didUpdateValueForCharacteristic:(CBCharacteristic *)c
                              error:(NSError *)error {
    if (c == _security) {
        _securityMode = error ? BadgeSecurityUnknown : BadgeReadSecurity(c.value);
        if (_securityMode == BadgeSecurityUnknown)
            [self finishRename:
                      @"Access failed. Disconnect, choose BLUETOOTH → PAIR NEW on the badge and reconnect."];
        else
            [self checkReady];
        return;
    }
    if (c == _configReply)
        [self renameResponse:c.value write:NO error:error];
    else if ([c.UUID isEqual:BadgeUUID(@"2A24")]) {
        _model = error ? nil
                       : CleanBluetoothName([[NSString alloc] initWithData:c.value
                                                                  encoding:NSUTF8StringEncoding]);
        if (!BadgeModelSupported(_model))
            [self finishRename:@"Unsupported or unreadable badge model."];
        else
            [self checkReady];
    }
}
- (void)peripheral:(CBPeripheral *)p
    didWriteValueForCharacteristic:(CBCharacteristic *)c
                             error:(NSError *)error {
    if (c == _configWriter)
        [self renameResponse:nil write:YES error:error];
}
- (BOOL)ready {
    return !_renamePhase && _device.state == CBPeripheralStateConnected && BadgeModelSupported(_model) &&
           _configWriter && _configReply && _security && _securityMode != BadgeSecurityUnknown;
}
- (BOOL)canRename {
    return self.ready;
}
- (NSUInteger)nameLimit {
    NSUInteger mtu = [self.device maximumWriteValueLengthForType:CBCharacteristicWriteWithResponse];
    return mtu > 2 ? MIN(20, mtu - 2) : 0;
}
+ (NSString *)normalizedName:(NSString *)value {
    return [[value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        precomposedStringWithCanonicalMapping];
}
- (NSString *)validatedName:(NSString *)value {
    NSString *name = [NameSession normalizedName:value];
    NSUInteger size = [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    if (!size || size > self.nameLimit ||
        [name rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound)
        return nil;
    return name;
}
- (void)beginRename:(NSString *)value {
    NSString *name = [self validatedName:value];
    if (!self.canRename || !name)
        return;
    self.requestedName = name;
    self.renamePhase = RenameSubscribe;
    self.changed(@"Waiting for badge notifications…", NO);
    [self deadline:10];
    if (self.configReply.isNotifying)
        [self writeRename:RenameSet];
    else
        [self.device setNotifyValue:YES forCharacteristic:self.configReply];
}
- (void)writeRename:(RenamePhase)phase {
    if (self.device.state != CBPeripheralStateConnected || !self.configReply.isNotifying ||
        !self.configWriter) {
        [self finishRename:@"Connection changed. Name not saved."];
        return;
    }
    self.renamePhase = phase;
    self.nameAck = self.nameResult = NO;
    BOOL save = phase == RenameSave;
    self.changed(save ? @"Saving badge settings…" : @"Setting Bluetooth name…", NO);
    [self deadline:10];
    NSMutableData *packet = [NSMutableData data];
    if (save)
        [packet appendBytes:"\x06" length:1];
    else {
        [packet appendBytes:"\x04\x01" length:2];
        [packet appendData:[_requestedName dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [self.device writeValue:packet
          forCharacteristic:self.configWriter
                       type:CBCharacteristicWriteWithResponse];
}
// F057 acknowledges the write and F056 reports firmware status, in either order.
- (void)renameResponse:(NSData *)result write:(BOOL)write error:(NSError *)error {
    if (self.renamePhase != RenameSet && self.renamePhase != RenameSave)
        return;
    if (error || (!write && (result.length != 1 || *(const uint8_t *)result.bytes != 0))) {
        [self finishRename:self.renamePhase == RenameSave ? @"Save unconfirmed. Restart and check the name."
                                                          : @"Rename failed. Configuration not saved."];
        return;
    }
    if (write)
        self.nameAck = YES;
    else
        self.nameResult = YES;
    if (!self.nameAck || !self.nameResult)
        return;
    if (self.renamePhase == RenameSet)
        [self writeRename:RenameSave];
    else {
        _savedName = _requestedName;
        [self restartAfterSave];
    }
}

- (void)restartAfterSave {
    // The chip resets inside the command handler, potentially before either BLE reply.
    // Wait for disconnect or the deadline, then verify by advertising data. Never retry reset.
    if (_device.state != CBPeripheralStateConnected || !_configWriter) {
        [self finishRename:@"Name saved. Checking for the new name…"];
        return;
    }
    _renamePhase = RenameRestart;
    [self deadline:5];
    self.changed(@"Name saved. Restarting the badge…", NO);
    [_device writeValue:[NSData dataWithBytes:"\x01\x02" length:2]
        forCharacteristic:_configWriter
                     type:CBCharacteristicWriteWithResponse];
}
@end
