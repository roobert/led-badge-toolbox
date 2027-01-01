#import "Import.h"
#import "core/BadgeFrames.h"
#import "core/BadgeImages.h"

NSString *ImportBadge(NSURL *url, NSInteger *mode) {
    if ([url.pathExtension.lowercaseString isEqual:@"badge"]) {
        NSNumber *size = nil;
        if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] ||
            size.unsignedLongLongValue > 3800)
            return nil;
        NSUInteger slots = 0;
        NSString *hex = BadgeFileColumns([NSData dataWithContentsOfURL:url], &slots);
        if (hex)
            *mode = slots == 3 ? 10 : 9;
        return hex;
    }
    BOOL portrait = NO;
    NSArray *samples = LoadSamples(url, &portrait);
    if (!samples.count)
        return nil;
    NSMutableArray *loop = [NSMutableArray array];
    for (NSData *sample in samples) {
        uint16_t cols[44] = {0};
        const int16_t *pixels = sample.bytes;
        for (int i = 0; i < 484; i++)
            if (pixels[i] >= 128) {
                int x = portrait ? 43 - i / 11 : i % 44, y = portrait ? i % 11 : i / 44;
                cols[x] |= 1 << y;
            }
        [loop addObject:[NSData dataWithBytes:cols length:sizeof cols]];
    }
    *mode = 9;
    return PreviewHex(@[ loop ]);
}
