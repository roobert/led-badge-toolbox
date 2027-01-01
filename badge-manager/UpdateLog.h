#import <Cocoa/Cocoa.h>

// One in-memory transcript per detection and update. All calls are on the main thread.
@interface UpdateLog : NSObject
@property(nonatomic, readonly) NSString *text;
@property(nonatomic, readonly) NSPanel *window;
- (void)showWindow:(id)sender;
- (void)clear;
- (void)appendLine:(NSString *)line;
- (void)setStatus:(NSString *)title detail:(NSString *)detail working:(BOOL)working;
@end
