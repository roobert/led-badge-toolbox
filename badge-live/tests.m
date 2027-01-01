#import "Session.h"
#import "StreetLookup.h"
#import <CoreWLAN/CoreWLAN.h>
#include <assert.h>

static void checkRows(NSData *packet);
@interface TestStreets : StreetLookup
@property(nonatomic, copy) void (^reply)(NSString *);
@property(nonatomic) NSUInteger starts, cancellations;
@end
@implementation TestStreets
- (dispatch_block_t)request:(CLLocation *)position completion:(void (^)(NSString *))complete {
    self.reply = complete;
    self.starts++;
    __weak TestStreets *weakSelf = self;
    return ^{
        weakSelf.cancellations++;
    };
}
@end

@interface Nearby (Testing)
- (void)updateCoordinates:(double)now;
@end

static void testCoordinateDisplay(void) {
    Sources *model = [Sources new];
    Nearby *nearby = model.nearby;
    assert(nearby.splitCoordinates);
    TestStreets *lookup = [TestStreets new];
    [nearby setValue:lookup forKey:@"streets"];
    CLLocation *fix = [[CLLocation alloc] initWithLatitude:51.5012 longitude:-0.1234];
    [nearby setValue:fix forKey:@"position"];
    [nearby updateCoordinates:0];
    assert(lookup.starts == 1 && [nearby.values[Coordinates] isEqual:@"51.5012N|0.1234W"]);
    lookup.reply(@"14 Example Street");
    [nearby updateCoordinates:1];
    assert([nearby.values[Coordinates] isEqual:@"51.5012N 0.1234W|14 Example Street"]);
    checkRows(BadgeStreamPacket([model frame:Coordinates time:0]));
    [nearby updateCoordinates:62];
    assert(lookup.starts == 1);
    nearby.splitCoordinates = NO;
    [nearby updateCoordinates:63];
    assert([nearby.values[Coordinates] isEqual:@"51.5012N|0.1234W"]);
    nearby.splitCoordinates = YES;
    [nearby updateCoordinates:64];
    assert(lookup.starts == 2);
    [nearby setValue:nil forKey:@"position"];
    [nearby updateCoordinates:65];
    assert(lookup.cancellations == 1);
    lookup.reply(@"Outdated result");
    [nearby setValue:fix forKey:@"position"];
    [nearby updateCoordinates:66];
    assert(lookup.starts == 2 && [nearby.values[Coordinates] isEqual:@"51.5012N|0.1234W"]);
    puts("Split street display, fallback, lookup throttling and cancellation passed");
}

@interface TestNetwork : NSObject
@property(copy) NSString *ssid;
@property NSInteger rssiValue;
@end
@implementation TestNetwork
@end

static TestNetwork *network(NSString *name, NSInteger signal) {
    TestNetwork *item = [TestNetwork new];
    item.ssid = name;
    item.rssiValue = signal;
    return item;
}
@interface TestDevice : NSObject
@property NSMutableArray *writes;
@property(weak) id delegate;
@end
@implementation TestDevice
- (CBPeripheralState)state {
    return CBPeripheralStateConnected;
}
- (void)writeValue:(NSData *)data
    forCharacteristic:(CBCharacteristic *)writer
                 type:(CBCharacteristicWriteType)type {
    assert(type == CBCharacteristicWriteWithResponse);
    [_writes addObject:data];
}
- (BOOL)isNotifying {
    return YES;
}
@end
@interface TestCentral : NSObject
@property int connects, cancels;
@end
@implementation TestCentral
- (CBManagerState)state {
    return CBManagerStatePoweredOn;
}
- (void)connectPeripheral:(id)p options:(id)opts {
    _connects++;
}
- (void)cancelPeripheralConnection:(id)p {
    _cancels++;
}
@end
static void response(Session *row) {
    [row.stream result:0];
    [row peripheral:row.device didWriteValueForCharacteristic:row.writer error:nil];
}
static void checkRows(NSData *packet) {
    const uint8_t *bytes = packet.bytes;
    assert(packet.length == 89 && bytes[0] == 3);
    int rows = 0;
    for (int x = 0; x < 44; x++)
        rows |= bytes[2 * x + 1] | (bytes[2 * x + 2] << 8);
    assert((rows & 31) && (rows & 0x7c0) && !(rows & 32));
}
static void preview(Session *row, Sources *model) {
    NSString *name = [row sourceName:model];
    [row offer:[model frame:name time:NSProcessInfo.processInfo.systemUptime] name:name];
}
static void testRadio(Sources *model) {
    TestCentral *central = [TestCentral new];
    Session *rows[2];
    TestDevice *devices[2];
    for (int i = 0; i < 2; i++) {
        TestDevice *d = [TestDevice new];
        devices[i] = d;
        d.writes = [NSMutableArray array];
        Session *row = [[Session alloc] initWithDevice:(id)d central:(id)central names:model.names];
        rows[i] = row;
        [row toggle:nil];
        row.writer = (id)d;
        row.reply = (id)d;
        [row beginIfReady];
        assert(!d.writes.count);
        row.verified = YES;
        [row beginIfReady];
        assert(!d.writes.count);
        row.accessReady = YES;
        [row beginIfReady];
        assert(d.writes.count == 1 && !memcmp([d.writes[0] bytes], "\x02\x00", 2));
        response(row);
        [row.source selectItemWithTitle:i ? @"Live text" : @"Clock"];
        preview(row, model);
        assert(d.writes.count == 2 && [d.writes[1] length] == 89);
        response(row);
    }
    assert(![devices[0].writes[1] isEqual:devices[1].writes[1]]);
    [rows[0].source selectItemAtIndex:0];
    model.current = Coordinates;
    model.nearby.values[Coordinates] = FormatCoordinates(51.5012, -0.1234);
    preview(rows[0], model);
    NSData *blank = BadgeStreamPacket([NSMutableData dataWithLength:88]);
    assert(![devices[0].writes.lastObject isEqual:blank]);
    response(rows[0]);
    checkRows(devices[0].writes.lastObject);
    model.layoutIndex = TextLayoutTwoLines;
    model.current = StrongWiFi;
    model.nearby.values[StrongWiFi] = @"HOME";
    model.nearby.signals[StrongWiFi] = @(-52);
    preview(rows[0], model);
    checkRows(devices[0].writes.lastObject);
    model.message = @"HOME|-52 DBM";
    assert([devices[0].writes.lastObject isEqual:BadgeStreamPacket([model frame:@"Live text" time:0])]);
    response(rows[0]);
    model.current = @"Live text";
    model.message = @"HELLO WORLD";
    preview(rows[0], model);
    checkRows(devices[0].writes.lastObject);
    model.message = @"HELLO|WORLD";
    assert([devices[0].writes.lastObject isEqual:BadgeStreamPacket([model frame:@"Live text" time:0])]);
    response(rows[0]);
    model.message = @"ABCDEFGHIJKLM";
    checkRows(BadgeStreamPacket([model frame:@"Live text" time:0]));
    for (NSString *source in @[ @"Clock", @"Countdown", @"Stopwatch" ])
        checkRows(BadgeStreamPacket([model frame:source time:0]));
    puts("Two-line preview and BLE packet rows passed");
    [rows[0] lost:nil];
    assert(rows[0].requested && !rows[0].stream);
    [rows[0] tick:NSProcessInfo.processInfo.systemUptime + 3];
    assert(central.connects == 3);
    [rows[0] stop:nil];
    [rows[0] lost:nil];
    [rows[0] tick:NSProcessInfo.processInfo.systemUptime + 60];
    assert(central.connects == 3);
    [rows[1] stop:nil];
    assert(rows[1].running && !rows[1].live);
    assert(!memcmp([devices[1].writes.lastObject bytes], "\x02\x01", 2));
    response(rows[1]);
    assert(central.cancels == 2);
    assert(rows[1].running && rows[1].closing);
    [rows[1] lost:nil];
    assert(!rows[1].running);
    puts("Model gate, two independent streams, reconnect and explicit stop passed");
}
static void enterStream(Session *row) {
    row.connecting = NO;
    row.writer = row.reply = (id)row.device;
    row.verified = row.accessReady = YES;
    [row beginIfReady];
    response(row);
    assert(row.live && row.recoverable && !row.attempts);
}

static void testRecovery(Sources *model) {
    TestCentral *central = [TestCentral new];
    TestDevice *device = [TestDevice new];
    device.writes = [NSMutableArray array];
    Session *row = [[Session alloc] initWithDevice:(id)device central:(id)central names:model.names];
    NSError *timeout = [NSError errorWithDomain:CBErrorDomain code:CBErrorConnectionTimeout userInfo:nil];
    [row toggle:nil];
    [row lost:timeout];
    assert(!row.requested && !row.retry && central.connects == 1);

    [row.source selectItemWithTitle:@"Live text"];
    [row toggle:nil];
    enterStream(row);
    model.current = @"Clock";
    model.message = @"BEFORE";
    preview(row, model);
    double deadline = row.deadline;
    assert(deadline > NSProcessInfo.processInfo.systemUptime + 5);
    [row tick:deadline];
    assert(row.closing && row.requested && central.cancels == 1);
    [row lost:nil];
    assert(row.connecting && !row.deadline && central.connects == 3);
    assert(!row.verified && !row.accessReady && !row.writer && !row.stream);
    for (NSNumber *delay in @[ @1, @2, @4, @8, @16, @30, @30 ]) {
        double before = NSProcessInfo.processInfo.systemUptime;
        [row lost:timeout];
        assert(row.retry >= before + delay.intValue);
        assert(row.retry <= NSProcessInfo.processInfo.systemUptime + delay.intValue);
        [row tick:row.retry];
        assert(row.connecting && !row.retry && !row.deadline);
    }
    model.message = @"AFTER";
    row.didStart = ^(Session *session) {
        preview(session, model);
    };
    enterStream(row);
    assert([device.writes.lastObject isEqual:BadgeStreamPacket([model frame:@"Live text" time:0])]);
    [row lost:timeout];
    assert(row.connecting && !row.retry);
    [row lost:[NSError errorWithDomain:CBErrorDomain code:CBErrorPeerRemovedPairingInformation userInfo:nil]];
    assert(!row.requested && !row.recoverable && !row.retry);
    [row toggle:nil];
    enterStream(row);
    [row lost:nil];
    [row lost:timeout];
    assert(row.retry);
    int count = central.connects;
    [row stop:nil];
    [row lost:nil];
    [row tick:NSProcessInfo.processInfo.systemUptime + 60];
    assert(!row.requested && !row.retry && central.connects == count);
    puts("Frame timeout, reconnect backoff, pinned source, pairing failure and retry cancellation passed");
}

static void testBluetoothNameFallback(void) {
    Nearby *nearby = [Nearby new];
    [nearby record:@"123456" name:nil fallback:nil signal:-60 now:1];
    [nearby record:@"123456" name:nil fallback:@"Beacon" signal:-40 now:2];
    [nearby rank:2];
    assert([nearby.values[StrongBLE] isEqual:@"Beacon"]);
    assert([nearby.signals[StrongBLE] intValue] == -54);
}

int main(void) {
    @autoreleasepool {
        NSSet *networks = [NSSet setWithArray:@[
            network(nil, -12), network(@"invalid", 0), network(@"weak", -67), network(@"best", -36)
        ]];
        assert([BestNetwork(networks).ssid isEqual:@"best"]);
        assert(!BestNetwork([NSSet setWithObject:network(@"", -42)]));
        Sources *model = [Sources new];
        for (TextLayout layout = TextLayoutStandard; layout <= TextLayoutTwoLines; layout++) {
            model.layoutIndex = layout;
            model.message = @"Café|Hi🙂";
            NSData *mixed = [model frame:@"Live text" time:0];
            model.message = @"CAFE|HI?";
            assert([mixed isEqual:[model frame:@"Live text" time:0]]);
            for (NSString *source in model.names)
                assert(BadgeStreamPacket([model frame:source time:10]).length == 89);
        }
        assert([[model frame:SourceCycle time:5] isEqual:[model frame:SourceLiveText time:5]]);
        model.countdown = 65.5;
        model.stopwatch = 5;
        model.message = @"COUNTDOWN|01:01";
        assert([[model frame:SourceCountdown time:5] isEqual:[model frame:SourceLiveText time:5]]);
        model.message = @"STOPWATCH|01:00";
        assert([[model frame:SourceStopwatch time:65] isEqual:[model frame:SourceLiveText time:65]]);
        testCoordinateDisplay();
        assert([FormatCoordinates(51.5012, -0.1234) isEqual:@"51.5012N|0.1234W"]);
        assert([FormatCoordinates(-36.0001, 151.2153) isEqual:@"36.0001S|151.2153E"]);
        assert(![ClockFrame(@"23:59:58") isEqual:ClockFrame(@"23:59:59")]);
        assert([ClockFrame(@"00:00:00") length] == 88);
        [model.nearby record:@"876543-AB" name:nil fallback:nil signal:-71 now:1];
        [model.nearby record:@"123456-CD" name:nil fallback:nil signal:-50 now:1];
        [model.nearby record:@"BADRSSI" name:nil fallback:nil signal:127 now:2];
        [model.nearby rank:2];
        assert([model.nearby.values[StrongBLE] isEqual:@"NO NAME"]);
        [model.nearby record:@"876543-AB" name:@"Watch" fallback:nil signal:-71 now:3];
        [model.nearby rank:3];
        assert([model.nearby.values[StrongBLE] isEqual:@"NO NAME"]);
        assert([model.nearby.signals[StrongBLE] intValue] == -50);
        model.message = @"NO NAME|-50 DBM";
        assert([[model frame:StrongBLE time:0] isEqual:[model frame:@"Live text" time:0]]);
        model.nearby.namedOnly = YES;
        [model.nearby rank:3];
        assert([model.nearby.values[StrongBLE] isEqual:@"Watch"]);
        assert([model.nearby.signals[StrongBLE] intValue] == -71);
        [model.nearby record:@"123456-CD" name:@"Beacon\0\0" fallback:nil signal:-50 now:3];
        [model.nearby rank:3];
        assert([model.nearby.values[StrongBLE] isEqual:@"Beacon"]);
        assert([model.nearby.details[StrongBLE] containsString:@"Beacon"]);
        model.message = @"Beacon|-50 DBM";
        assert([[model frame:StrongBLE time:0] isEqual:[model frame:@"Live text" time:0]]);
        checkRows(BadgeStreamPacket([model frame:StrongBLE time:0]));
        [model.nearby rank:4];
        assert([model.nearby.values[StrongBLE] isEqual:@"Beacon"]);
        [model.nearby record:@"612E36-AB" name:@"  " fallback:nil signal:-35 now:7];
        [model.nearby rank:9];
        assert([model.nearby.values[StrongBLE] isEqual:@"NO NAME"]);
        assert(!model.nearby.signals[StrongBLE]);
        model.nearby.namedOnly = NO;
        [model.nearby rank:9];
        assert([model.nearby.signals[StrongBLE] intValue] == -35);
        [model.nearby rank:13];
        assert([model.nearby.values[StrongBLE] isEqual:@"NO BLE"]);
        puts("Clock seconds, coordinates, BLE signal selection and expiry passed");
        testBluetoothNameFallback();
        testRadio(model);
        testRecovery(model);
    }
}
