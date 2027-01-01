#import <Foundation/Foundation.h>

// Values are transmitted by the firmware worker in this order.
typedef NS_ENUM(NSInteger, SimulatorMode) {
    SimulatorMenu, SimulatorDisplay, SimulatorPairing, SimulatorClock, SimulatorGame,
    SimulatorShuttingDown, SimulatorOff, SimulatorBootloader, SimulatorRestarting
};

// Validated fields from a single line of the firmware worker's live protocol.
@interface SimulatorReply : NSObject
@property(nonatomic, readonly) SimulatorMode mode;
@property(nonatomic, readonly) NSInteger result;
@property(nonatomic, readonly) BOOL requiresPairing;
@property(nonatomic, readonly, copy) NSString *modeName, *columns, *stats;
- (instancetype)initWithLine:(NSString *)line;
@end
