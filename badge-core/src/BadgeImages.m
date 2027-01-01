#import "BadgeImages.h"
#import <ImageIO/ImageIO.h>

NSArray<NSData *> *LoadSamples(NSURL *url, BOOL *portrait) {
    NSNumber *size = nil;
    if (![url getResourceValue:&size forKey:NSURLFileSizeKey error:nil] ||
        size.longLongValue > 16 * 1024 * 1024)
        return nil;
    CGImageSourceRef src = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
    if (!src)
        return nil;
    NSUInteger n = CGImageSourceGetCount(src), count = MIN(n, 42);
    NSMutableArray *frames = [NSMutableArray array];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    for (NSUInteger i = 0; i < count; i++) {
        CGImageRef image = CGImageSourceCreateThumbnailAtIndex(
            src, llround(i * (double)n / count), (__bridge CFDictionaryRef) @{
                (id)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
                (id)kCGImageSourceCreateThumbnailWithTransform : @YES,
                (id)kCGImageSourceThumbnailMaxPixelSize : @512
            });
        if (!image)
            break;
        double w = CGImageGetWidth(image), h = CGImageGetHeight(image);
        if (!i)
            *portrait = h > w;
        int width = *portrait ? 11 : 44, height = 484 / width;
        double scale = MIN(1, MIN(width / w, height / h));
        int a = MAX(1, round(w * scale)), b = MAX(1, round(h * scale));
        uint8_t rgba[484][4] = {0};
        CGContextRef ctx = CGBitmapContextCreate(rgba, width, height, 8, width * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedLast |
                                                     kCGBitmapByteOrder32Big);
        if (!ctx) {
            CGImageRelease(image);
            break;
        }
        CGContextDrawImage(ctx, CGRectMake((width - a) / 2, height - b - (height - b) / 2, a, b), image);
        CGContextRelease(ctx);
        CGImageRelease(image);
        int16_t samples[484];
        for (int j = 0; j < 484; j++) {
            uint8_t *p = rgba[j];
            samples[j] = p[3] ? MAX(p[0], MAX(p[1], p[2])) : -1;
        }
        [frames addObject:[NSData dataWithBytes:samples length:sizeof samples]];
    }
    CGColorSpaceRelease(space);
    CFRelease(src);
    return count && frames.count == count ? frames : nil;
}
