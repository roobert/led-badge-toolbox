#import <arpa/inet.h>
// From badge-core, run clang -fobjc-arc -framework Cocoa tools/icons.m -o build/icons && build/icons
// Generates the five standalone Icon.icns resources in the sibling repositories.
#import <Cocoa/Cocoa.h>

static NSColor *color(int rgb) {
    return [NSColor colorWithSRGBRed:(rgb >> 16) / 255.
                               green:((rgb >> 8) & 255) / 255.
                                blue:(rgb & 255) / 255.
                               alpha:1];
}
static void tile(int inset, int radius, NSColor *top, NSColor *bottom) {
    NSBezierPath *path =
        [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(NSMakeRect(0, 0, 1024, 1024), inset, inset)
                                        xRadius:radius
                                        yRadius:radius];
    [[[NSGradient alloc] initWithStartingColor:bottom endingColor:top] drawInBezierPath:path angle:90];
}
// All apps share the same matrix and LED spacing, including the iOS icons.
enum { Columns = 11, Rows = 10, Pitch = 52 };
typedef struct {
    int rows[Rows];
} Glyph;

static NSData *render(int size, int tint, int highlight, const Glyph *glyph, BOOL ios) {
    // AppKit needs a 32-bit drawing surface. Pad the opaque iOS RGB pixels
    // to four bytes in memory while keeping alpha out of the exported PNG.
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                       pixelsWide:size
                                                                       pixelsHigh:size
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:ios ? 3 : 4
                                                                         hasAlpha:!ios
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:32];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    if (!context)
        return nil;
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = context;
    CGContextScaleCTM(context.CGContext, size / 1024., size / 1024.);
    NSColor *base = color(tint), *light = color(highlight);
    if (ios) {
        tile(0, 0, color(0x1C1F2D), color(0x090A10));
    } else {
        tile(96, 186, light, base);
        tile(124, 160, color(0x303342), color(0x0B0B14));
        tile(140, 148, color(0x1C1F2D), color(0x090A10));
    }
    for (int y = 0; y < Rows; y++) {
        for (int x = 0; x < Columns; x++) {
            BOOL on = (glyph->rows[y] & (1 << (Columns - 1 - x))) != 0;
            if (!on && size < 48)
                continue;
            CGFloat r = on ? (size <= 32 ? Pitch / 2 : Pitch * 0.46) : Pitch * 22. / 76;
            CGFloat cx = 512 + (x - (Columns - 1) / 2.) * Pitch;
            CGFloat cy = 512 + ((Rows - 1) / 2. - y) * Pitch;
            NSRect rect = NSMakeRect(cx - r, cy - r, 2 * r, 2 * r);
            [NSGraphicsContext saveGraphicsState];
            if (on && size >= 48) {
                NSShadow *shadow = [NSShadow new];
                shadow.shadowOffset = NSZeroSize;
                shadow.shadowBlurRadius = 36 * size / 1024.;
                shadow.shadowColor = [base colorWithAlphaComponent:.65];
                [shadow set];
            }
            CGFloat blend = (CGFloat)y / (Rows - 1);
            [(on ? [light blendedColorWithFraction:blend ofColor:base] : color(0x30303C)) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:rect] fill];
            [NSGraphicsContext restoreGraphicsState];
        }
    }
    [NSGraphicsContext restoreGraphicsState];
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}
int main(int argc, const char *argv[]) {
    BOOL ios = argc == 2 && !strcmp(argv[1], "--ios");
    if (argc != 1 && !ios)
        return 2;
    @autoreleasepool {
        NSArray *apps = @[ @"studio", @"live", @"simulator", @"manager", @"link-test" ];
        const int colors[][2] = {
            {0xFF6122, 0xFFDC76}, {0x00B78C, 0x98FFDA}, {0x8841FF, 0xE2B6FF}, {0x1473FF, 0x89EFFF},
            {0xFB396D, 0xFFB988}};
        // Heart, pulse, play, upload, radio.
        const Glyph glyphs[] = {
            {{0x18C, 0x252, 0x421, 0x401, 0x401, 0x202, 0x104, 0x088, 0x050, 0x020}},
            {{0x000, 0x040, 0x040, 0x0A0, 0x0A4, 0x72B, 0x010, 0x010, 0x010, 0x000}},
            {{0x200, 0x380, 0x3E0, 0x3F8, 0x3FE, 0x3FE, 0x3F8, 0x3E0, 0x380, 0x200}},
            {{0x020, 0x070, 0x0A8, 0x124, 0x222, 0x020, 0x020, 0x020, 0x000, 0x7FF}},
            {{0x104, 0x202, 0x252, 0x489, 0x525, 0x525, 0x489, 0x252, 0x202, 0x104}},
        };
        for (NSUInteger i = 0; i < apps.count; i++) {
            if (ios) {
                if (i >= 2)
                    break;
                NSString *path = [NSString stringWithFormat:
                    @"../badge-%@/ios/Assets.xcassets/AppIcon.appiconset/AppIcon.png", apps[i]];
                NSData *image = render(1024, colors[i][0], colors[i][1], &glyphs[i], YES);
                if (![image writeToFile:path atomically:YES])
                    return 1;
                continue;
            }
            // Standard PNG-backed ICNS entries, each prefixed by type and big-endian size.
            const char *types[] = {"icp4", "ic11", "icp5", "ic12", "ic07",
                                   "ic13", "ic08", "ic14", "ic09", "ic10"};
            int sizes[] = {16, 32, 32, 64, 128, 256, 256, 512, 512, 1024};
            NSMutableData *icon = [NSMutableData dataWithBytes:"icns\0\0\0\0" length:8];
            for (int j = 0; j < 10; j++) {
                NSData *png = render(sizes[j], colors[i][0], colors[i][1], &glyphs[i], NO);
                if (!png)
                    return 1;
                uint32_t length = htonl(8 + png.length);
                [icon appendBytes:types[j] length:4];
                [icon appendBytes:&length length:4];
                [icon appendData:png];
            }
            uint32_t total = htonl(icon.length);
            [icon replaceBytesInRange:NSMakeRange(4, 4) withBytes:&total];
            NSString *file = [NSString stringWithFormat:@"../badge-%@/Icon.icns", apps[i]];
            if (![icon writeToFile:file atomically:YES] || ![[NSImage alloc] initWithData:icon])
                return 1;
        }
    }
}
