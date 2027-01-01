#import "Sources.h"
#import "core/Stream.h"

@interface Session : NSView <CBPeripheralDelegate>
@property(nonatomic, strong) CBPeripheral *device;
@property(nonatomic, weak) CBCentralManager *central;
@property(nonatomic, strong) CBCharacteristic *writer, *reply, *security, *model;
@property(nonatomic) BOOL accessReady;
@property(nonatomic, strong) BadgeStream *stream;
@property(nonatomic, copy) void (^didStart)(Session *row);
@property(nonatomic, strong) NSTextField *identity, *status;
@property(nonatomic, strong) NSPopUpButton *source;
@property(nonatomic, strong) NSButton *start;
@property(nonatomic) BOOL recoverable, requested, verified, connecting, closing;
@property(nonatomic) double deadline, retry, accessRetry;
@property(nonatomic) int attempts;
@property(nonatomic, copy) NSString *reason, *advertised;
- (instancetype)initWithDevice:(CBPeripheral *)device
                       central:(CBCentralManager *)central
                         names:(NSArray *)names;
- (void)toggle:(id)sender;
- (void)beginIfReady;
- (void)connect;
- (void)connected;
- (void)stop:(id)sender;
- (void)lost:(NSError *)error;
- (BOOL)running;
- (BOOL)live;
- (NSString *)sourceName:(Sources *)sources;
- (void)offer:(NSData *)frame name:(NSString *)name;
- (void)fail:(NSString *)reason;
- (void)tick:(double)now;
@end
