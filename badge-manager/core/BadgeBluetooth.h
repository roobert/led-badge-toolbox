#import <CoreBluetooth/CoreBluetooth.h>
CBUUID *BadgeUUID(NSString *value);
NSArray<CBUUID *> *BadgeScanServices(void);
BOOL BadgeModelSupported(NSString *model);
NSString *BadgeName(CBPeripheral *device, NSDictionary *advertisement, NSString *previous);
NSString *CleanBluetoothName(NSString *raw);

typedef NS_ENUM(NSInteger, BadgeSecurity) {
    BadgeSecurityUnknown = -1,
    BadgeSecurityDisabled,
    BadgeSecurityPaired
};
BadgeSecurity BadgeReadSecurity(NSData *value);
BOOL BadgeSecurityCharacteristic(CBCharacteristic *characteristic);
