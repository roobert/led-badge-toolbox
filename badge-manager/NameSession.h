#import "core/BadgeBluetooth.h"

typedef NS_ENUM(NSUInteger, RenamePhase) {
    RenameIdle,
    RenameSubscribe,
    RenameSet,
    RenameSave,
    RenameRestart
};

// One connection per session. Restart only after a confirmed save.
@interface NameSession : NSObject <CBPeripheralDelegate>
@property(readonly) CBPeripheral *device;
@property(readonly) NSString *savedName;
@property(readonly) RenamePhase renamePhase;
- (instancetype)initWithDevice:(CBPeripheral *)device
                       changed:(void (^)(NSString *message, BOOL finished))changed;
- (instancetype)init NS_UNAVAILABLE;
- (void)disconnected;
- (void)inspect;
@property(readonly) BadgeSecurity securityMode;
- (BOOL)canRename;
- (NSUInteger)nameLimit;
+ (NSString *)normalizedName:(NSString *)value;
- (NSString *)validatedName:(NSString *)value;
- (void)beginRename:(NSString *)value;
- (void)stop;
@end
