#import "Nearby.h"
#import "core/BadgeCore.h"

extern NSString *const SourceClock;
extern NSString *const SourceCountdown;
extern NSString *const SourceStopwatch;
extern NSString *const SourceLiveText;
extern NSString *const SourceCPU;
extern NSString *const SourceMemory;
extern NSString *const SourceNetwork;
extern NSString *const SourceCycle;

typedef NS_ENUM(NSInteger, TextLayout) {
    TextLayoutStandard,
    TextLayoutCompact,
    TextLayoutTwoLines,
};

NSData *ClockFrame(NSString *value);
@interface Sources : NSObject
@property(nonatomic, readonly) Nearby *nearby;
@property(nonatomic, copy) NSString *message;
@property(nonatomic, copy) NSString *current;
@property(nonatomic) TextLayout layoutIndex;
@property(nonatomic) double countdown, stopwatch;
@property(nonatomic, readonly) NSArray<NSString *> *names;
- (void)measure;
- (NSData *)frame:(NSString *)source time:(double)t;
@end
