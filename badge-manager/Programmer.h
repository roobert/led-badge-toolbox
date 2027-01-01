#import <Foundation/Foundation.h>

// Synchronous wchisp operations. Call from a worker queue with the reviewed image and UID.
@interface Programmer : NSObject
@property(readonly) BOOL resetConfirmed;
// Complete lines of programmer output, delivered on the calling worker queue.
@property(nonatomic, copy) void (^outputHandler)(NSString *line);
+ (instancetype)installedProgrammer;
- (NSString *)inspect:(BOOL)wait;
- (BOOL)installImage:(NSData *)image
             chipUID:(NSString *)uid
         willProgram:(void (^)(void))willProgram
               error:(NSString **)failure;
@end
