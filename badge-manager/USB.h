#import <Cocoa/Cocoa.h>

@interface USBUpdater : NSView
@property(nonatomic, readonly) BOOL writing;
@property(nonatomic, readonly) BOOL working;
@end
