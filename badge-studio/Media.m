#import "Studio.h"
#import "scenes/badge.h"
#import <ImageIO/ImageIO.h>

BOOL SaveArt(Loop frames, NSURL *url, BOOL gif) {
    if (!frames.count || (!gif && frames.count != 1))
        return NO;
    for (NSData *frame in frames)
        if (!BadgeFrameValid(frame))
            return NO;
    CGImageDestinationRef dest = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)url, gif ? CFSTR("com.compuserve.gif") : CFSTR("public.png"), frames.count, NULL);
    if (!dest)
        return NO;
    if (gif)
        CGImageDestinationSetProperties(
            dest, (__bridge CFDictionaryRef)
                      @{(id)kCGImagePropertyGIFDictionary : @{(id)kCGImagePropertyGIFLoopCount : @0}});
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    for (NSUInteger index = 0; index < frames.count; index++) {
        NSData *f = frames[index];
        const Column *cols = f.bytes;
        uint8_t pixels[WIDTH * HEIGHT];
        for (int i = 0; i < WIDTH * HEIGHT; i++)
            pixels[i] = (cols[i % WIDTH] >> (i / WIDTH) & 1) * 255;
        CGContextRef ctx =
            CGBitmapContextCreate(pixels, WIDTH, HEIGHT, 8, WIDTH, gray, (CGBitmapInfo)kCGImageAlphaNone);
        CGImageRef image = ctx ? CGBitmapContextCreateImage(ctx) : NULL;
        if (!image) {
            if (ctx)
                CGContextRelease(ctx);
            CGColorSpaceRelease(gray);
            CFRelease(dest);
            return NO;
        }
        NSDictionary *options = nil;
        if (gif) {
            // GIF counts hundredths of a second. Alternate 12 and 13 to average 8 fps.
            NSUInteger ticks = (index + 1) * 100 / StudioFPS - index * 100 / StudioFPS;
            options =
                @{(id)kCGImagePropertyGIFDictionary : @{(id)kCGImagePropertyGIFDelayTime : @(ticks / 100.0)}};
        }
        CGImageDestinationAddImage(dest, image, (__bridge CFDictionaryRef)options);
        CGImageRelease(image);
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(gray);
    BOOL ok = CGImageDestinationFinalize(dest);
    CFRelease(dest);
    return ok;
}
