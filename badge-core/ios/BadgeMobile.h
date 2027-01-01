#import "../src/BadgeCore.h"
#import "../src/Stream.h"
#import "../src/badge.h"

#ifdef BADGE_STUDIO
#import "../src/BadgeImages.h"
// Avoid platform-dependent Swift mappings of BOOL * and NSUInteger *.
static inline NSArray<NSData *> *BMImageSamples(NSURL *url, int *portrait) {
    BOOL rotated = NO;
    NSArray<NSData *> *samples = LoadSamples(url, &rotated);
    *portrait = rotated ? 1 : 0;
    return samples;
}
static inline NSString *BMColumns(NSData *file, int *slots) {
    NSUInteger count = 0;
    NSString *columns = BadgeFileColumns(file, &count);
    *slots = (int)count;
    return columns;
}
#endif
