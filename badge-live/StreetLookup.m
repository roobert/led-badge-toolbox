#import "StreetLookup.h"
#import <MapKit/MapKit.h>

@implementation StreetLookup {
    CLLocation *origin;
    NSString *street;
    double nextRequest;
    NSUInteger generation;
    dispatch_block_t cancel;
}

- (dispatch_block_t)request:(CLLocation *)position completion:(void (^)(NSString *))complete {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26, *)) {
        MKReverseGeocodingRequest *request = [[MKReverseGeocodingRequest alloc] initWithLocation:position];
        if (!request)
            return nil;
        [request getMapItemsWithCompletionHandler:^(NSArray<MKMapItem *> *items, NSError *error) {
            MKMapItem *item = items.firstObject;
            NSString *line = item.address.shortAddress;
            MKAddressRepresentations *parts = item.addressRepresentations;
            for (NSString *city in @[ parts.cityWithContext ?: @"", parts.cityName ?: @"" ]) {
                if (!city.length)
                    continue;
                if ([line isEqual:city])
                    line = nil;
                NSString *suffix = [@", " stringByAppendingString:city];
                if ([line hasSuffix:suffix])
                    line = [line substringToIndex:line.length - suffix.length];
            }
            complete(line);
        }];
        return ^{
            [request cancel];
        };
    }
#endif
#if __MAC_OS_X_VERSION_MIN_REQUIRED < 260000
    CLGeocoder *geocoder = [CLGeocoder new];
    [geocoder reverseGeocodeLocation:position
                   completionHandler:^(NSArray<CLPlacemark *> *places, NSError *error) {
                       CLPlacemark *place = places.firstObject;
                       NSString *line = place.thoroughfare;
                       if (line.length && place.subThoroughfare.length)
                           line = [NSString stringWithFormat:@"%@ %@", place.subThoroughfare, line];
                       complete(line);
                   }];
    return ^{
        [geocoder cancelGeocode];
    };
#else
    return nil;
#endif
}

- (NSString *)streetAt:(CLLocation *)position now:(double)now {
    BOOL valid = position && position.horizontalAccuracy >= 0 && position.horizontalAccuracy <= 100;
    double distance = valid && origin ? [position distanceFromLocation:origin] : 0;
    if (origin && (!valid || distance >= 80)) {
        generation++;
        if (cancel)
            cancel();
        cancel = nil;
        origin = nil;
        street = nil;
    }
    if (!valid || cancel || now < nextRequest || (street && distance < 35))
        return street;

    street = nil;
    nextRequest = now + 60;
    origin = position;
    NSUInteger token = ++generation;
    __weak StreetLookup *weakSelf = self;
    cancel =
        [self request:position
            completion:^(NSString *line) {
                StreetLookup *owner = weakSelf;
                if (!owner || owner->generation != token)
                    return;
                owner->cancel = nil;
                NSString *clean =
                    [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                owner->street =
                    clean.length ? [clean stringByReplacingOccurrencesOfString:@"|" withString:@" "] : nil;
            }];
    return street;
}
@end
