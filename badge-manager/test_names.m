#import "Devices.h"
#import "NameSession.h"
#include <assert.h>
@interface Devices (Testing)
- (void)update:(NSString *)message finished:(BOOL)finished;
@end

@interface TestService : NSObject
@property CBUUID *UUID;
@property NSArray *characteristics;
@end
@implementation TestService
@end

@interface TestCharacteristic : NSObject
@property CBUUID *UUID;
@property CBCharacteristicProperties properties;
@property NSData *value;
@property BOOL isNotifying;
@end
@implementation TestCharacteristic
@end

@interface RenameDevice : NSObject
@property NSUUID *identifier;
@property NSString *name;
@property NSMutableArray *writes;
@property(weak) id<CBPeripheralDelegate> delegate;
@property TestCharacteristic *writer, *reply, *security;
@property NSArray *services;
@property NSUInteger maxWrite;
@end
@implementation RenameDevice
- (instancetype)init {
    if (!(self = [super init]))
        return nil;
    _identifier = NSUUID.UUID;
    _writes = [NSMutableArray array];
    _maxWrite = 100;
    _security = [TestCharacteristic new];
    _security.UUID = BadgeUUID(@"F058");
    _security.properties = CBCharacteristicPropertyRead;
    _security.value = [NSData dataWithBytes:"\x10" length:1];
    _reply = [TestCharacteristic new];
    _reply.UUID = BadgeUUID(@"F056");
    _reply.properties = CBCharacteristicPropertyNotify;
    _writer = [TestCharacteristic new];
    _writer.UUID = BadgeUUID(@"F057");
    _writer.properties = CBCharacteristicPropertyWrite;
    return self;
}
- (CBPeripheralState)state {
    return CBPeripheralStateConnected;
}
- (NSUInteger)maximumWriteValueLengthForType:(CBCharacteristicWriteType)type {
    return _maxWrite;
}
- (void)discoverServices:(NSArray *)services {
    assert([services containsObject:BadgeUUID(@"180A")] && [services containsObject:BadgeUUID(@"F055")]);
}
- (void)discoverCharacteristics:(NSArray *)uuids forService:(CBService *)service {
    [_delegate peripheral:(id)self didDiscoverCharacteristicsForService:service error:nil];
}
- (void)readValueForCharacteristic:(CBCharacteristic *)c {
    [_delegate peripheral:(id)self didUpdateValueForCharacteristic:c error:nil];
}
- (void)discoverModel:(NSString *)model {
    TestCharacteristic *field = [TestCharacteristic new];
    field.UUID = BadgeUUID(@"2A24");
    field.properties = CBCharacteristicPropertyRead;
    field.value = [model dataUsingEncoding:NSUTF8StringEncoding];
    TestService *info = [TestService new];
    info.UUID = BadgeUUID(@"180A");
    info.characteristics = @[ field ];
    TestService *config = [TestService new];
    config.UUID = BadgeUUID(@"F055");
    config.characteristics = _security ? @[ _reply, _writer, _security ] : @[ _reply, _writer ];
    _services = @[ config, info ];
    [_delegate peripheral:(id)self didDiscoverServices:nil];
}
- (void)setNotifyValue:(BOOL)on forCharacteristic:(CBCharacteristic *)c {
    assert(c == (id)_reply);
    _reply.isNotifying = on;
}
- (void)writeValue:(NSData *)value
    forCharacteristic:(CBCharacteristic *)c
                 type:(CBCharacteristicWriteType)type {
    assert((c == (id)_writer || c == (id)_security) && type == CBCharacteristicWriteWithResponse);
    [_writes addObject:value];
}
- (void)ack {
    [_delegate peripheral:(id)self didWriteValueForCharacteristic:(id)_writer error:nil];
}
- (void)respond:(uint8_t)code {
    _reply.value = [NSData dataWithBytes:&code length:1];
    [_delegate peripheral:(id)self didUpdateValueForCharacteristic:(id)_reply error:nil];
}
@end
@interface ScanRadio : NSObject
@property BOOL isScanning;
@end
@implementation ScanRadio
- (CBManagerState)state {
    return CBManagerStatePoweredOn;
}
- (void)scanForPeripheralsWithServices:(NSArray *)services options:(NSDictionary *)options {
    assert([services isEqual:BadgeScanServices()]);
    _isScanning = YES;
}
- (void)stopScan {
    _isScanning = NO;
}
- (void)cancelPeripheralConnection:(CBPeripheral *)device {
}
@end
static NameSession *start(RenameDevice *badge, Devices *view, NSString *model) {
    __weak Devices *weak = view;
    NameSession *session = [[NameSession alloc] initWithDevice:(id)badge
                                                       changed:^(NSString *message, BOOL finished) {
                                                           [weak update:message finished:finished];
                                                       }];
    [view setValue:session forKey:@"session"];
    [session inspect];
    [badge discoverModel:model];
    return session;
}

static void testFailures(void) {
    RenameDevice *badge = [RenameDevice new];
    NameSession *session = start(badge, nil, @"unknown");
    [session beginRename:@"Fail"];
    assert(!session.canRename && !badge.writes.count);
    badge.reply.isNotifying = YES;
    session = start(badge, nil, @"BM1144");
    [session beginRename:@"Stopped"];
    [badge respond:255];
    assert(!session.savedName && !session.canRename && badge.writes.count == 1);

    session = start(badge, nil, @"BM1144");
    [session beginRename:@"Rejected save"];
    [badge ack];
    [badge respond:0];
    [badge respond:255];
    assert(!session.savedName && !session.canRename && badge.writes.count == 3);

    session = start(badge, nil, @"BM1144");
    [session beginRename:@"Timeout"];
    [[session valueForKey:@"timeout"] fire];
    [badge ack];
    [badge respond:0];
    assert(!session.savedName && !session.canRename && badge.writes.count == 4);

    session = start(badge, nil, @"BM1144");
    [session beginRename:@"Interrupted"];
    [badge ack];
    [badge respond:0];
    [session disconnected];
    [badge ack];
    [badge respond:0];
    assert(!session.savedName && !session.canRename && badge.writes.count == 6);
    puts("Model gate, rejected writes, timeout and interrupted save passed");
}

static void testRename(BOOL timeout) {
    Devices *view = [[Devices alloc] initWithFrame:NSMakeRect(0, 0, 1210, 550)];
    ScanRadio *radio = [ScanRadio new];
    [view setValue:radio forKey:@"central"];
    RenameDevice *badge = [RenameDevice new];
    NameSession *session = start(badge, view, @"BM1144-C");
    assert(session.canRename && session.nameLimit == 20);
    assert([[session validatedName:@" e\u0301 "] isEqual:@"é"]);
    for (NSString *invalid in @[ @" ", @"1234567890123456789é", @"a\nb" ])
        [session beginRename:invalid];
    badge.maxWrite = 20;
    assert(session.nameLimit == 18 && ![session validatedName:@"1234567890123456789"]);
    [session beginRename:@" Desk "];
    assert(session.renamePhase == RenameSubscribe && !badge.writes.count);
    [session peripheral:(id)badge didUpdateNotificationStateForCharacteristic:(id)badge.reply error:nil];
    const uint8_t expected[] = {4, 1, 'D', 'e', 's', 'k'};
    assert([badge.writes.firstObject isEqual:[NSData dataWithBytes:expected length:sizeof expected]]);
    [badge respond:0];
    assert(badge.writes.count == 1);
    [badge ack];
    assert([badge.writes.lastObject isEqual:[NSData dataWithBytes:"\x06" length:1]]);
    [badge ack];
    assert(session.renamePhase == RenameSave && badge.writes.count == 2);
    [badge respond:0];
    assert(session.renamePhase == RenameRestart && [session.savedName isEqual:@"Desk"]);
    assert([badge.writes.lastObject isEqual:[NSData dataWithBytes:"\x01\x02" length:2]]);
    [badge ack];
    [badge respond:0];
    assert(badge.writes.count == 3 && session.renamePhase == RenameRestart);
    badge.name = @"Desk";
    id<CBCentralManagerDelegate> delegate = (id)view;
    if (timeout)
        [[session valueForKey:@"timeout"] fire];
    else
        [delegate centralManager:(id)radio didDisconnectPeripheral:(id)badge error:nil];
    assert(!session.renamePhase && badge.writes.count == 3);
    assert(radio.isScanning && [[view valueForKey:@"pendingID"] isEqual:badge.identifier]);
    void (^report)(NSDictionary *) = ^(NSDictionary *ad) {
        [delegate centralManager:(id)radio didDiscoverPeripheral:(id)badge advertisementData:ad RSSI:@(-47)];
    };
    RenameDevice *other = [RenameDevice new];

    [delegate centralManager:(id)radio
        didDiscoverPeripheral:(id)other
            advertisementData:@{CBAdvertisementDataLocalNameKey : @"Desk"}
                         RSSI:@(-50)];
    assert(radio.isScanning && [view valueForKey:@"pendingID"]);
    report(@{});
    assert([view valueForKey:@"pendingID"]);
    report(@{CBAdvertisementDataLocalNameKey : @"Old"});
    NSTableView *table = [view valueForKey:@"table"];
    [table selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    NSTextField *field = [view valueForKey:@"nameField"];
    assert([field.stringValue isEqual:@"Old"]);
    report(@{CBAdvertisementDataLocalNameKey : @"Desk\0\0"});
    assert(![view valueForKey:@"pendingID"] && table.numberOfRows == 2 && !radio.isScanning);
    assert([field.stringValue isEqual:@"Desk"]);
    puts(timeout ? "Restart timeout and advertised name verification passed"
                 : "Restart disconnect and advertised name verification passed");
}
static void testSecurity(void) {
    RenameDevice *badge = [RenameDevice new];
    badge.security.value = [NSData dataWithBytes:"\x11" length:1];
    NameSession *session = start(badge, nil, @"BM1144");
    assert(session.securityMode == BadgeSecurityPaired && session.canRename && !badge.writes.count);
    badge.security.value = [NSData dataWithBytes:"\x01" length:1];
    assert(!start(badge, nil, @"BM1144").canRename);
    badge.security = nil;
    assert(!start(badge, nil, @"BM1144").canRename);
    puts("Native security discovery and unsupported firmware rejection passed");
}
int main(void) {
    @autoreleasepool {
        testSecurity();
        testFailures();
        testRename(NO);
        testRename(YES);
    }
    return 0;
}
