#import "src/BadgeCore.h"
#import "src/BadgeWindow.h"
#import "src/Stream.h"
#include <assert.h>
int rotation;
static void testWindowAppearance(void) {
    [NSApplication sharedApplication];
    NSWindow *window = BadgeMainWindow(@"Test", nil);
    assert(!window.appearance);
    NSColor *warning = BadgeStatusTextColor(NSColor.systemOrangeColor);
    for (NSString *name in @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]) {
        NSAppearance *appearance = [NSAppearance appearanceNamed:name];
        [appearance performAsCurrentDrawingAppearance:^{
            NSColor *text = [warning colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
            NSColor *background =
                [NSColor.windowBackgroundColor colorUsingColorSpace:NSColorSpace.genericGrayColorSpace];
            assert(text && background);
            assert([name isEqual:NSAppearanceNameAqua] ? text.whiteComponent < background.whiteComponent
                                                       : text.whiteComponent > background.whiteComponent);
        }];
    }
    [window close];
    puts("System window appearance and light and dark status colors passed");
}
static void testArtwork(void) {
    uint16_t cols[44] = {0x7ff};
    NSData *lit = [NSData dataWithBytes:cols length:sizeof cols];
    NSData *dark = [NSMutableData dataWithLength:88];
    Loop odd = @[ lit, dark, lit ];
    NSUInteger slots = 0;
    for (Playlist list in @[ @[ @[ lit ] ], @[ odd ], @[ odd, odd, odd ] ]) {
        NSData *file = BadgeFile(list);
        assert([BadgeFileColumns(file, &slots) isEqual:PreviewHex(list)]);
        assert(slots == list.count && BluetoothBytes(list));
        NSData *report = StockBytes(list, NSDate.date);
        const uint8_t *header = report.bytes;
        for (NSUInteger i = 0; i < 8; i++)
            assert(header[8 + i] == (i < list.count && list.firstObject.count > 1 ? 0x75 : 0x55));
    }
    assert(BadgeTransferCount(3) == 4 && BadgeTransferCount(42) == 28);
    assert([BadgeTransferFrames(@[ odd ]) isEqual:BadgeTransferFrames(@[ @[ lit, dark, dark, lit ] ])]);
    assert(!BadgeTransferFrames(@[ odd, odd ]));
    assert(!BadgeTransferFrames(@[ odd, odd, @[ lit ] ]));
    cols[0] = 0x800;
    Playlist invalid = @[ @[ [NSData dataWithBytes:cols length:sizeof cols] ] ];
    assert(!BluetoothBytes(invalid) && !StockBytes(invalid, NSDate.date) && !BadgeFile(invalid));
    NSDictionary *bad = @{@"format" : @"badge44-v1", @"slots" : @YES, @"columns" : PreviewHex(@[ @[ lit ] ])};
    assert(!BadgeFileColumns([NSJSONSerialization dataWithJSONObject:bad options:0 error:nil], NULL));
    puts("Artwork round trips, frame sampling and invalid data checks passed");
}
int main(void) {
    @autoreleasepool {
        assert(BadgeReadSecurity(nil) == BadgeSecurityUnknown);
        for (int i = 0; i < 256; i++) {
            uint8_t byte = i;
            BadgeSecurity mode = BadgeReadSecurity([NSData dataWithBytes:&byte length:1]);
            assert(mode == (i == 16   ? BadgeSecurityDisabled
                            : i == 17 ? BadgeSecurityPaired
                                      : BadgeSecurityUnknown));
        }
        assert([BadgeName(nil, @{CBAdvertisementDataLocalNameKey : @" New\0\0"}, @"Old") isEqual:@"New"]);
        assert([BadgeName(nil, @{}, @"Previous") isEqual:@"Previous"]);
        assert(!CleanBluetoothName(@" \0"));
        testWindowAppearance();
        testArtwork();
        NSMutableArray *out = [NSMutableArray array];
        BadgeStream *q = [BadgeStream new];
        q.write = ^(NSData *packet) {
            [out addObject:packet];
        };
        __block int ended = 0;
        q.finished = ^(NSString *error) {
            ended++;
        };
        uint16_t cols[44] = {0x555};
        NSData *f = [NSData dataWithBytes:cols length:88];
        assert(!BadgeStreamPacket([NSData data]));
        cols[10] = 2048;
        assert(!BadgeStreamPacket([NSData dataWithBytes:cols length:88]));
        [q start];
        [q offer:f];
        [q result:0];
        assert(out.count == 1);
        [q ack];
        assert(out.count == 2 && [out[1] length] == 89 && !memcmp([out[1] bytes], "\x03\x55\x05", 3));
        [q offer:[NSMutableData dataWithLength:88]];
        [q offer:f];
        [q ack];
        [q result:0];
        assert(out.count == 2 && q.delivered == 1);
        [q offer:[NSMutableData dataWithLength:88]];
        [q stop];
        assert(out.count == 3);
        [q ack];
        [q result:0];
        assert(out.count == 4 && !memcmp([out[3] bytes], "\x02\x01", 2));
        [q result:0];
        [q ack];
        assert(ended == 1 && !q.busy);
        [q start];
        [q ack];
        [q result:255];
        assert(!q.busy && ended == 2);
        puts("Frame encoding, backpressure, duplicate suppression, stop and rejection passed");
    }
}
