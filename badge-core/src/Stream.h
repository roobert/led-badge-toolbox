#import <Foundation/Foundation.h>

// Main queue only. Each command requires both an ATT acknowledgement and
// the firmware result. F056 carries no command ID, so never pipeline writes.
@interface BadgeStream : NSObject
@property(copy) void (^write)(NSData *);
@property(copy) void (^finished)(NSString *error);
@property(readonly) BOOL busy, active, awaiting;
@property(readonly) NSUInteger delivered;
- (void)start;
- (void)offer:(NSData *)frame;
- (void)ack;
- (void)result:(uint8_t)status;
- (void)stop;
@end
