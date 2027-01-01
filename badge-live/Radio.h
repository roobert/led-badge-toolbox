#import "Sources.h"
@interface Radio : NSView
- (instancetype)initWithFrame:(NSRect)frame sources:(Sources *)sources;
- (void)tick:(double)now;
- (void)publish:(NSDictionary<NSString *, NSData *> *)frames;
- (NSString *)summary;
- (void)stopAll:(id)sender;
- (NSSet *)activeSources;
- (BOOL)running;
@end
