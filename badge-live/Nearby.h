#import <Foundation/Foundation.h>

@class CWNetwork;
CWNetwork *BestNetwork(NSSet *results);

extern NSString *const Coordinates;
extern NSString *const StrongWiFi;
extern NSString *const StrongBLE;
BOOL IsNearby(NSString *source);
NSString *FormatCoordinates(double lat, double lon);

@interface Nearby : NSObject
@property BOOL namedOnly;
@property BOOL splitCoordinates;
@property(nonatomic, readonly) NSMutableDictionary<NSString *, NSString *> *values, *details;
@property(nonatomic, readonly) NSMutableDictionary<NSString *, NSNumber *> *signals;
- (void)update:(NSSet *)selected now:(double)now;
- (void)record:(NSString *)identifier
          name:(NSString *)name
      fallback:(NSString *)fallback
        signal:(int)signal
           now:(double)t;
- (void)rank:(double)now;
@end
