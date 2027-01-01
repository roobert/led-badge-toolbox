#import "Nearby.h"
#import "StreetLookup.h"
#import "core/BadgeBluetooth.h"
#import <CoreLocation/CoreLocation.h>
#import <CoreWLAN/CoreWLAN.h>

NSString *const Coordinates = @"Coordinates";
NSString *const StrongWiFi = @"Strongest Wi-Fi";
NSString *const StrongBLE = @"Strongest Bluetooth";
BOOL IsNearby(NSString *s) {
    return [s isEqual:Coordinates] || [s isEqual:StrongWiFi] || [s isEqual:StrongBLE];
}
NSString *FormatCoordinates(double lat, double lon) {
    return [NSString stringWithFormat:@"%.4f%@|%.4f%@", fabs(lat), lat < 0 ? @"S" : @"N", fabs(lon),
                                      lon < 0 ? @"W" : @"E"];
}

CWNetwork *BestNetwork(NSSet *results) {
    CWNetwork *best = nil;
    for (CWNetwork *item in results) {
        if (!item.ssid.length || item.rssiValue >= 0 || item.rssiValue <= -127)
            continue;
        if (!best || item.rssiValue > best.rssiValue)
            best = item;
    }
    return best;
}

static const double SampleLifetime = 5;

@interface BluetoothSample : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic) double score, seen;
@end
@implementation BluetoothSample
@end

@interface Nearby () <CLLocationManagerDelegate, CBCentralManagerDelegate>
@end
@implementation Nearby {
    CLLocationManager *locator;
    CLLocation *position;
    StreetLookup *streets;
    CBCentralManager *scanner;
    NSMutableDictionary<NSString *, BluetoothSample *> *observations;
    BOOL wantsPosition, wantsWiFi, wantsBluetooth, scanningWiFi;
    double nextScan, lastFix;
    NSUInteger generation;
}
- (instancetype)init {
    if (!(self = [super init]))
        return nil;
    _splitCoordinates = YES;
    streets = [StreetLookup new];
    _values = [NSMutableDictionary dictionary];
    _details = [NSMutableDictionary dictionary];
    _signals = [NSMutableDictionary dictionary];
    observations = [NSMutableDictionary dictionary];
    return self;
}
- (void)update:(NSSet *)selected now:(double)now {
    BOOL wasWiFi = wantsWiFi, wasPosition = wantsPosition;
    wantsWiFi = [selected containsObject:StrongWiFi];
    wantsPosition = [selected containsObject:Coordinates];
    wantsBluetooth = [selected containsObject:StrongBLE];
    for (NSString *key in @[ StrongWiFi, Coordinates, StrongBLE ])
        if (![selected containsObject:key]) {
            [_values removeObjectForKey:key];
            [_details removeObjectForKey:key];
            [_signals removeObjectForKey:key];
        }
    if (!wantsWiFi && wasWiFi) {
        generation++;
        nextScan = 0;
    }
    if (wasPosition && !wantsPosition) {
        [locator stopUpdatingLocation];
        lastFix = 0;
    }
    if (wantsWiFi || wantsPosition) {
        if (!locator) {
            locator = [CLLocationManager new];
            locator.delegate = self;
            locator.desiredAccuracy = kCLLocationAccuracyBest;
            if (locator.authorizationStatus == kCLAuthorizationStatusNotDetermined)
                [locator requestWhenInUseAuthorization];
        }
        CLAuthorizationStatus auth = locator.authorizationStatus;
        if (auth == kCLAuthorizationStatusAuthorizedAlways) {
            if (wantsPosition && (!wasPosition || !lastFix)) {
                [locator startUpdatingLocation];
                lastFix = now;
            }
            if (wantsPosition && now - lastFix > 90) {
                _values[Coordinates] = @"NO FIX";
                _details[Coordinates] = @"Waiting for a recent location fix.";
            }
            if (wantsWiFi && now >= nextScan && !scanningWiFi) {
                nextScan = now + 15;
                [self searchWiFi];
            }
        } else {
            if (lastFix)
                [locator stopUpdatingLocation];
            lastFix = 0;
            if (scanningWiFi)
                generation++;
            for (NSString *name in @[ StrongWiFi, Coordinates ])
                if ([selected containsObject:name]) {
                    [_signals removeObjectForKey:name];
                    _values[name] = @"NO LOC";
                    _details[name] =
                        @"Allow Badge Live in System Settings → Privacy & Security → Location Services.";
                }
        }
    }
    if (!wantsPosition || !lastFix || now - lastFix > 90)
        position = nil;
    [self updateCoordinates:now];
    if (wantsBluetooth) {
        if (!scanner)
            scanner = [[CBCentralManager alloc] initWithDelegate:self queue:nil];
        if (scanner.state == CBManagerStatePoweredOn) {
            if (!scanner.isScanning)
                [scanner
                    scanForPeripheralsWithServices:nil
                                           options:@{CBCentralManagerScanOptionAllowDuplicatesKey : @YES}];
            [self rank:now];
        } else {
            _signals[StrongBLE] = nil;
            _values[StrongBLE] = @"NO BLE";
            _details[StrongBLE] = @"Check Bluetooth power and app permission.";
        }
    } else {
        if (scanner.isScanning)
            [scanner stopScan];
        [observations removeAllObjects];
    }
}
- (void)updateCoordinates:(double)now {
    NSString *street = [streets streetAt:_splitCoordinates ? position : nil now:now];
    if (position) {
        NSString *pair = FormatCoordinates(position.coordinate.latitude, position.coordinate.longitude);
        _values[Coordinates] =
            street
                ? [NSString stringWithFormat:@"%@|%@",
                                             [pair stringByReplacingOccurrencesOfString:@"|" withString:@" "],
                                             street]
                : pair;
        NSString *layout = !_splitCoordinates ? @"Latitude above longitude"
                           : street           ? @"Coordinates above street · Address visible on badge"
                                              : @"Showing coordinates until a street is available";
        _details[Coordinates] =
            [NSString stringWithFormat:@"Mac location   ·   Estimated accuracy ±%.0f m   ·   %@",
                                       position.horizontalAccuracy, layout];
    }
}
- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *p = locations.lastObject;
    if (!wantsPosition || !p || p.horizontalAccuracy < 0 || fabs(p.timestamp.timeIntervalSinceNow) > 90 ||
        !CLLocationCoordinate2DIsValid(p.coordinate))
        return;
    position = p;
    lastFix = NSProcessInfo.processInfo.systemUptime;
}
- (void)locationManager:(CLLocationManager *)manager didFailWithError:(NSError *)error {
    if (wantsPosition) {
        position = nil;
        _values[Coordinates] = @"NO FIX";
        _details[Coordinates] = error.localizedDescription;
    }
}
- (void)searchWiFi {
    scanningWiFi = YES;
    NSUInteger current = generation;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        CWInterface *wifi = CWWiFiClient.sharedWiFiClient.interface;
        NSError *error = nil;
        NSSet *results = [wifi scanForNetworksWithSSID:nil error:&error];
        CWNetwork *best = BestNetwork(results);
        NSString *name = best.ssid;
        NSNumber *signal = best ? @(best.rssiValue) : nil;
        NSString *info = best ? [NSString stringWithFormat:@"%@   ·   %ld dBm   ·   Refreshes every 15 s",
                                                           name, (long)best.rssiValue]
                              : (error.localizedDescription
                                     ?: @"No visible Wi-Fi names. Check Wi-Fi and Location Services.");
        dispatch_async(dispatch_get_main_queue(), ^{
            self->scanningWiFi = NO;
            if (current != self->generation || !self->wantsWiFi)
                return;
            self->_signals[StrongWiFi] = signal;
            self->_values[StrongWiFi] = name ?: @"NO WIFI";
            self->_details[StrongWiFi] = info;
        });
    });
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)central {
    if (central.state != CBManagerStatePoweredOn) {
        [observations removeAllObjects];
    }
}
- (void)centralManager:(CBCentralManager *)c
    didDiscoverPeripheral:(CBPeripheral *)p
        advertisementData:(NSDictionary *)ad
                     RSSI:(NSNumber *)rssi {
    if (wantsBluetooth)
        [self record:p.identifier.UUIDString
                name:ad[CBAdvertisementDataLocalNameKey]
            fallback:p.name
              signal:rssi.intValue
                 now:NSProcessInfo.processInfo.systemUptime];
}
- (void)record:(NSString *)identifier
          name:(NSString *)name
      fallback:(NSString *)fallback
        signal:(int)signal
           now:(double)t {
    if (signal >= 0 || signal <= -127 || identifier.length < 6)
        return;
    BluetoothSample *sample = observations[identifier];
    if (!sample) {
        sample = [BluetoothSample new];
        observations[identifier] = sample;
        sample.score = signal;
    } else if (t - sample.seen < SampleLifetime) {
        sample.score = .7 * sample.score + .3 * signal;
    } else {
        sample.score = signal;
    }
    sample.seen = t;
    sample.name = CleanBluetoothName(name) ?: sample.name ?: CleanBluetoothName(fallback);
}
- (void)rank:(double)now {
    BluetoothSample *best = nil;
    for (NSString *key in observations.allKeys) {
        BluetoothSample *sample = observations[key];
        if (now - sample.seen > SampleLifetime) {
            [observations removeObjectForKey:key];
            continue;
        }
        if (_namedOnly && !sample.name)
            continue;
        if (!best || sample.score > best.score)
            best = sample;
    }
    _signals[StrongBLE] = best ? @(round(best.score)) : nil;
    if (best) {
        NSString *name = best.name ?: @"NO NAME";
        _values[StrongBLE] = name;
        _details[StrongBLE] =
            [NSString stringWithFormat:@"%@   ·   %.0f dBm   ·   %@", name, best.score,
                                       _namedOnly ? @"Strongest named device" : @"Strongest device"];
    } else {
        _values[StrongBLE] = observations.count ? @"NO NAME" : @"NO BLE";
        _details[StrongBLE] = observations.count ? @"Nearby devices have no Bluetooth name. Still scanning…"
                                                 : @"Looking for nearby BLE advertisers…";
    }
}
@end
