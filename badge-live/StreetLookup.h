#import <CoreLocation/CoreLocation.h>

// Main-thread lookup for the Coordinates source. Pass nil to discard an inactive or stale fix.
@interface StreetLookup : NSObject
- (NSString *)streetAt:(CLLocation *)position now:(double)now;
@end
