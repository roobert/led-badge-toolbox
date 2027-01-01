#import <Cocoa/Cocoa.h>

@interface BadgeBrowser : NSView
@property(nonatomic, copy) NSData * (^editorSource)(void);
@property(nonatomic, copy) NSString *editorSummary;
@property(nonatomic, readonly) BOOL sending;
- (void)scan;
- (void)stop;
@end
