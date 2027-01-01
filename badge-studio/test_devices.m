#import "BluetoothInternal.h"
#import "Studio.h"
#include <assert.h>

// Decode the captured legacy packet fixtures independently of the production encoder.
static NSData *BadgePackets(NSString *hex) {
    const char *s = hex.UTF8String;
    if (!s || hex.length < 160 || hex.length > 3648 || hex.length % 32 ||
        strspn(s, "0123456789abcdef") != hex.length || ![hex hasPrefix:@"77616e670000"])
        return nil;
    NSMutableData *data = [NSMutableData dataWithLength:hex.length / 2];
    uint8_t *bytes = data.mutableBytes;
    for (NSUInteger i = 0; i < data.length; i++) {
        unsigned byte;
        if (sscanf(s + 2 * i, "%2x", &byte) != 1)
            return nil;
        bytes[i] = byte;
    }
    NSUInteger chunks = 0;
    for (int i = 16; i < 32; i += 2)
        chunks += bytes[i] * 256 + bytes[i + 1];
    if (!chunks || chunks > 160 || ((64 + 11 * chunks + 15) / 16) * 16 != data.length)
        return nil;
    return data;
}

@interface FakeRadio : NSObject
@property(nonatomic, strong) NSMutableData *received;
@property NSArray *services;
@property NSMutableArray *requests;
@property(weak) id delegate;
@property BOOL dropped;
@end
@implementation FakeRadio
- (CBPeripheralState)state {
    return _dropped ? CBPeripheralStateDisconnected : CBPeripheralStateConnected;
}
- (void)discoverCharacteristics:(NSArray *)chars forService:(CBService *)service {
    [_requests addObject:service.UUID];
}
- (void)readValueForCharacteristic:(CBCharacteristic *)c {
    [_requests addObject:c.UUID];
}
- (void)writeValue:(NSData *)data
    forCharacteristic:(CBCharacteristic *)c
                 type:(CBCharacteristicWriteType)type {
    assert(data.length == 16 && type == CBCharacteristicWriteWithResponse);
    [_received appendData:data];
}
@end

static void testAccess(void) {
    for (int drop = 0; drop <= 7; ++drop) {
        FakeRadio *radio = [FakeRadio new];
        radio.requests = [NSMutableArray array];
        CBMutableService *access = [[CBMutableService alloc] initWithType:BadgeUUID(@"F055") primary:YES];
        CBMutableCharacteristic *status =
            [[CBMutableCharacteristic alloc] initWithType:BadgeUUID(@"F058")
                                               properties:CBCharacteristicPropertyRead
                                                    value:[NSData dataWithBytes:"\x11" length:1]
                                              permissions:CBAttributePermissionsReadable];
        access.characteristics = @[ status ];
        radio.services = @[
            [[CBMutableService alloc] initWithType:BadgeUUID(@"180A") primary:YES], access,
            [[CBMutableService alloc] initWithType:BadgeUUID(@"FEE0") primary:YES]
        ];
        BadgeRow *r = [[BadgeRow alloc] initWithFrame:NSMakeRect(0, 0, 360, 144)];
        r.device = (id)radio;
        [r peripheral:r.device didDiscoverServices:nil];
        [r peripheral:r.device didDiscoverCharacteristicsForService:access error:nil];
        assert(([radio.requests isEqual:@[ BadgeUUID(@"F055"), BadgeUUID(@"F058") ]]));
        assert(r.accessStarted && !r.accessReady);
        if (drop >= 2) {
            NSString *domain = drop == 3 ? CBErrorDomain : CBATTErrorDomain;
            NSTimer *deadline = r.timeout;
            if (drop == 5 || drop == 7)
                r.accessStarted -= 60;
            NSInteger code = drop >= 6 ? CBATTErrorInsufficientAuthentication : 15;
            NSError *failure = [NSError errorWithDomain:domain code:code userInfo:nil];
            [r peripheral:r.device didUpdateValueForCharacteristic:status error:failure];
            assert([r.status.stringValue containsString:(drop == 3   ? @"CB 15"
                                                         : drop >= 6 ? @"ATT 5"
                                                                     : @"ATT 15")]);
            assert(!r.accessReady && !r.sendButton.enabled && radio.requests.count == 2);
            if (drop == 2 || drop == 6) {
                assert(r.accessRetry && r.timeout == deadline);
                [r.accessRetry fire];
                assert(radio.requests.count == 3 && [radio.requests.lastObject isEqual:BadgeUUID(@"F058")]);
                assert(!r.accessRetry && r.timeout == deadline);
                if (drop == 2) {
                    NSError *auth = [NSError errorWithDomain:CBATTErrorDomain
                                                        code:CBATTErrorInsufficientAuthentication
                                                    userInfo:nil];
                    [r peripheral:r.device didUpdateValueForCharacteristic:status error:auth];
                    assert(!r.accessReady && !r.sendButton.enabled && r.timeout == deadline);
                    [r.accessRetry fire];
                    assert([radio.requests.lastObject isEqual:BadgeUUID(@"F058")]);
                }
                [r peripheral:r.device didUpdateValueForCharacteristic:status error:nil];
                assert(r.accessReady && radio.requests.count == (drop == 2 ? 6 : 5));
                [r.timeout invalidate];
            } else if (drop == 4) {
                NSTimer *retry = r.accessRetry;
                [r disconnected:@"Link timeout"];
                assert(!retry.valid && !r.accessRetry);
            } else {
                assert(!r.accessRetry && !r.accessStarted && !r.timeout.valid);
            }
            continue;
        }
        if (drop) {
            radio.dropped = YES;
            [r disconnected:@"Link timeout"];
            assert([r.status.stringValue containsString:@"Access check lost"]);
        }
        [r peripheral:r.device didUpdateValueForCharacteristic:status error:nil];
        assert(!r.accessStarted && r.accessReady == !drop);
        assert(radio.requests.count == (drop ? 2 : 4));
        [r.timeout invalidate];
    }
    puts("ATT 15 and ATT 5 retries, deadlines, successful access and link loss passed");
}

static void testBLE(NSData *preview) {
    BadgeBrowser *b = [[BadgeBrowser alloc] initWithFrame:NSMakeRect(0, 0, 410, 550)];
    b.editorSource = ^NSData * {
        return preview;
    };
    b.editorSummary = @"Editor";
    BadgeRow *r = [[BadgeRow alloc] initWithFrame:NSMakeRect(0, 0, 360, 144)];
    FakeRadio *radio = [FakeRadio new];
    radio.received = [NSMutableData data];
    r.browser = b;
    r.device = (id)radio;
    r.writer = (id)[NSObject new];
    [r refresh];
    assert(!r.sendButton.enabled);
    r.model = @"BM1144-C";
    [r refresh];
    assert(!r.sendButton.enabled);
    r.accessReady = YES;
    [r refresh];
    assert(r.sendButton.enabled);

    [r sendPreview:nil];

    assert(radio.received.length == 16);
    assert(!memcmp(radio.received.bytes, preview.bytes, 16));
    for (NSUInteger i = 16; i < preview.length; i += 16) {
        [r peripheral:r.device didWriteValueForCharacteristic:r.writer error:nil];
        assert(radio.received.length == i + 16);
    }
    assert(r.job);
    [r peripheral:r.device didWriteValueForCharacteristic:r.writer error:nil];
    assert(!r.job);
    assert(!memcmp((const uint8_t *)radio.received.bytes + 44, (const uint8_t *)preview.bytes + 44,
                   preview.length - 44));
    [r sendPreview:nil];
    [r peripheral:r.device
        didWriteValueForCharacteristic:r.writer
                                 error:[NSError errorWithDomain:@"test" code:1 userInfo:nil]];
    assert(!r.job && radio.received.length == preview.length + 16);
    assert([r.status.stringValue containsString:@"acknowledged. FEE1"]);
    NSData *longUpload = [NSMutableData dataWithLength:1600];
    b.editorSource = ^NSData * {
        return longUpload;
    };
    [r sendPreview:nil];
    for (int i = 0; i < 62; i++)
        [r peripheral:r.device didWriteValueForCharacteristic:r.writer error:nil];
    assert(r.job && r.position == 62 * 16);
    radio.dropped = YES;
    [r disconnected:@"Link [CB 6] Connection timed out."];
    assert(!r.job && !r.timeout.valid && !r.sendButton.enabled);
    assert([r.status.stringValue containsString:@"62/100 acknowledged. Link [CB 6]"]);
    puts("Interrupted packet 63 retains acknowledged count and link error");
}

static void testGroup(NSData *payload) {
    BadgeBrowser *b = [[BadgeBrowser alloc] initWithFrame:NSMakeRect(0, 0, 410, 550)];
    __block int snapshots = 0;
    b.editorSource = ^NSData * {
        snapshots++;
        return payload;
    };
    BadgeRow *row[3];
    FakeRadio *radio[3];
    for (int i = 0; i < 3; i++) {
        row[i] = [[BadgeRow alloc] initWithFrame:NSMakeRect(0, 0, 360, 144)];
        radio[i] = [FakeRadio new];
        radio[i].received = [NSMutableData data];
        row[i].device = (id)radio[i];
        row[i].accessReady = YES;
        row[i].model = @"BM1144";
        row[i].writer = (id)[NSObject new];
        row[i].browser = b;
        b.rows[NSUUID.UUID] = row[i];
        [row[i] refresh];
    }
    assert(!b.groupButton.enabled);
    row[0].selection.state = row[2].selection.state = NSControlStateValueOn;
    [b selectionChanged:nil];
    assert(b.groupButton.enabled);

    [b sendSelected:nil];
    assert(snapshots == 1 && b.sending && !b.groupButton.enabled);
    assert(!memcmp(radio[2].received.bytes, payload.bytes, 16));
    assert(row[2].job.length == payload.length);
    assert(!memcmp((const uint8_t *)row[2].job.bytes + 44, (const uint8_t *)row[0].job.bytes + 44,
                   payload.length - 44));
    [b sendSelected:nil];
    assert(snapshots == 1 && radio[0].received.length == 16);
    [row[2] peripheral:row[2].device
        didWriteValueForCharacteristic:row[2].writer
                                 error:[NSError errorWithDomain:@"test" code:1 userInfo:nil]];
    assert(!row[2].job && row[0].job && !b.groupButton.enabled);
    for (NSUInteger i = 0; i < payload.length; i += 16)
        [row[0] peripheral:row[0].device didWriteValueForCharacteristic:row[0].writer error:nil];
    assert(!b.sending && b.groupButton.enabled && !radio[1].received.length &&
           radio[0].received.length == payload.length);
    puts("Group selection, access checks, single snapshot and independent failure passed");
}

static void compareEncoding(int count, int slots) {
    NSMutableArray *list = [NSMutableArray array];
    for (int s = 0; s < slots; s++) {
        NSMutableArray *loop = [NSMutableArray array];
        for (int i = 0; i < count; i++) {
            uint16_t cols[44];
            for (int x = 0; x < 44; x++)
                cols[x] = (x * 71 + i * 37 + s * 11) & 2047;
            [loop addObject:[NSData dataWithBytes:cols length:88]];
        }
        [list addObject:loop];
    }

    NSString *path = [NSString stringWithFormat:@"tests/fixtures/ble-%d-%d.hex", count, slots];
    NSString *hex = [NSString stringWithContentsOfFile:path encoding:NSASCIIStringEncoding error:nil];
    NSMutableData *expected = [BadgePackets(hex) mutableCopy];
    [expected resetBytesInRange:NSMakeRange(41, 3)];
    assert([BluetoothBytes(list) isEqual:expected]);
}
int main(void) {
    @autoreleasepool {
        BOOL vertical = NO;
        NSArray *samples = LoadSamples([NSURL fileURLWithPath:@"tests/fixtures/dissolve.gif"], &vertical);
        assert(samples.count == 36 && !vertical);
        NSString *summary = @"GIF import";

        NSData *preview = BadgePackets([NSString stringWithContentsOfFile:@"tests/fixtures/ble-5-1.hex"
                                                                 encoding:NSASCIIStringEncoding
                                                                    error:nil]);

        assert(preview && !BadgePackets(@"1234"));
        compareEncoding(1, 1);
        compareEncoding(5, 1);
        compareEncoding(42, 1);
        compareEncoding(8, 3);
        puts("Direct send matches simulator packets for stills, odd and long loops, and three slots");

        testAccess();
        testBLE(preview);
        testGroup(preview);
        printf("BLE acknowledgements, pairing gate, and %s passed.\n", summary.UTF8String);
    }
}
