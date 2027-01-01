#import "BadgeBluetooth.h"
CBUUID *BadgeUUID(NSString *value) { return [CBUUID UUIDWithString:value]; }
NSArray<CBUUID *> *BadgeScanServices(void) { return @[ BadgeUUID(@"FEE0") ]; }
BOOL BadgeModelSupported(NSString *model) { return [model isEqual:@"BM1144"] || [model isEqual:@"BM1144-C"]; }
NSString *CleanBluetoothName(NSString *raw) {
    NSMutableCharacterSet *padding = NSCharacterSet.controlCharacterSet.mutableCopy;
    [padding formUnionWithCharacterSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *name = [raw stringByTrimmingCharactersInSet:padding];
    return name.length ? name : nil;
}
NSString *BadgeName(CBPeripheral *device, NSDictionary *ad, NSString *previous) {
    return CleanBluetoothName(ad[CBAdvertisementDataLocalNameKey]) ?: previous ?: CleanBluetoothName(device.name) ?: @"Badge";
}

// F058 is read-only. Distinguish the native pairing protocol from older firmware.
BadgeSecurity BadgeReadSecurity(NSData *value) {
    if (value.length != 1)
        return BadgeSecurityUnknown;
    switch (*(const uint8_t *)value.bytes) {
    case 0x10:
        return BadgeSecurityDisabled;
    case 0x11:
        return BadgeSecurityPaired;
    default:
        return BadgeSecurityUnknown;
    }
}
BOOL BadgeSecurityCharacteristic(CBCharacteristic *c) {
    return [c.UUID isEqual:BadgeUUID(@"F058")] && (c.properties & CBCharacteristicPropertyRead) &&
           !(c.properties & (CBCharacteristicPropertyWrite | CBCharacteristicPropertyWriteWithoutResponse));
}
