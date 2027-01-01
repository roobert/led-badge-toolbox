#import "../Studio.h"
#import "../scenes/badge.h"
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>

static void checkSamples(Loop loop, NSString *file) {
    BOOL vertical = NO;
    NSArray *samples = LoadSamples([NSURL fileURLWithPath:file], &vertical);
    assert(samples.count == loop.count && !vertical);
    for (NSUInteger t = 0; t < samples.count; t++) {
        const int16_t *pixel = [samples[t] bytes];
        const Column *frame = loop[t].bytes;
        for (int i = 0; i < 484; i++)
            assert((pixel[i] >= 128) == ((frame[i % 44] >> (i / 44)) & 1));
    }
}
int main(void) {
    @autoreleasepool {
        assert(!SaveArt(@[ [NSData data] ], [NSURL fileURLWithPath:@"build/invalid.png"], NO));
        for (int scene = 0; scene < SCENE_COUNT; scene++)
            for (int orientation = -1; orientation <= 1; orientation++) {
                reset(scene);
                layout(orientation, !!orientation);
                environment(0x5a);
                strcpy(message(), scene == CAT ? "MOIN" : "40C3");
                if (scene == DISSOLVE)
                    press(1, 0);
                NSMutableArray *loop = [NSMutableArray array];
                for (int i = 0; i < period(); i++)
                    [loop addObject:[NSData dataWithBytes:render(i) length:88]];
                assert(loop.count && loop.count <= 42);
                NSMutableData *report = [StockBytes(@[ loop ], NSDate.date) mutableCopy];
                assert(report.length && report.length % 64 == 0);
                assert(PreviewHex(@[ loop ]).length == 132 * MIN(28, loop.count + loop.count % 2));
                if (scene == CAT && orientation == 0)
                    checkSamples(loop, @"tests/fixtures/moin.gif");
                if (scene == DISSOLVE && orientation == -1) {
                    assert([BadgeFile(@[ loop ]) writeToFile:@"build/loop.badge" atomically:YES]);
                    checkSamples(loop, @"tests/fixtures/dissolve.gif");
                    [report resetBytesInRange:NSMakeRange(38, 6)];
                    assert(report.length == 39 * 64);
                    __block NSUInteger writes = 0;
                    BOOL (^failThird)(const uint8_t *, NSUInteger) =
                        ^BOOL(const uint8_t *block, NSUInteger index) {
                            assert(block == (const uint8_t *)report.bytes + index * 64);
                            writes++;
                            return index != 2;
                        };
                    assert(!WriteReports(report, 0, 0, failThird));
                    assert(!WriteReports(report, 1, 2, failThird));
                    assert(!writes);
                    assert(WriteReports(report, 1, 1, failThird) == 2 && writes == 3);
                    // The reference fixture predates maximum-speed USB playback.
                    uint8_t *header = report.mutableBytes;
                    assert(header[8] == 0x75);
                    header[8] = 0x55;
                    uint8_t digest[32];
                    CC_SHA256(report.bytes, (CC_LONG)report.length, digest);
                    NSMutableString *hex = [NSMutableString string];
                    for (int i = 0; i < 32; i++)
                        [hex appendFormat:@"%02x", digest[i]];
                    assert([hex isEqual:@"67f118c8600a22fc7c7ca02028bb703b7bd3262df171852793f7ec858b4d1a83"]);
                    assert(SaveArt(loop, [NSURL fileURLWithPath:@"build/test.gif"], YES));
                    checkSamples(loop, @"build/test.gif");
                    assert(SaveArt(@[ loop[0] ], [NSURL fileURLWithPath:@"build/test.png"], NO));
                    checkSamples(@[ loop[0] ], @"build/test.png");
                }
                if (scene == BATTERY) {
                    Playlist slots = @[ loop, loop, loop ];
                    assert([BadgeFile(slots) writeToFile:@"build/social.badge" atomically:YES]);
                    assert(PreviewHex(slots).length == 24 * 132);
                    const uint8_t *bytes = StockBytes(slots, NSDate.date).bytes;
                    assert(bytes[17] == 48 && bytes[19] == 48 && bytes[21] == 48);
                }
            }
        puts("48 scene/orientation cases, GIF and PNG round trips, USB golden reports and Social Battery "
             "passed");
    }
}
