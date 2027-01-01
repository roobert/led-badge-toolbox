#import "Firmware.h"
#import <CommonCrypto/CommonDigest.h>

NSString *FirmwareDigest(NSData *data) {
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof hash; i++)
        [s appendFormat:@"%02x", hash[i]];
    return s;
}

typedef enum { SeedAbsent, SeedInvalid, SeedReady } SeedState;

// Only the reserved zero-filled field in an SC template can be personalized.
static SeedState InspectSeed(NSData *image, NSRange *field) {
    static const unsigned char emptySeed[32] = {0};
    NSData *tag = [@"BM-SC-SEED-V1!!!" dataUsingEncoding:NSASCIIStringEncoding];
    if (image.length < tag.length)
        return SeedAbsent;
    NSRange match = [image rangeOfData:tag options:0 range:NSMakeRange(0, image.length)];
    if (match.location == NSNotFound)
        return SeedAbsent;
    NSUInteger start = NSMaxRange(match);
    NSRange tail = NSMakeRange(start, image.length - start);
    if (tail.length < sizeof emptySeed ||
        [image rangeOfData:tag options:0 range:tail].location != NSNotFound ||
        memcmp((const uint8_t *)image.bytes + start, emptySeed, sizeof emptySeed))
        return SeedInvalid;
    if (field)
        *field = NSMakeRange(start, sizeof emptySeed);
    return SeedReady;
}

BOOL NeedsProvisioning(NSData *image) { return InspectSeed(image, NULL) == SeedReady; }

NSData *StagedImage(NSData *image) {
    NSRange field;
    SeedState state = InspectSeed(image, &field);
    if (state != SeedReady)
        return state == SeedAbsent ? image : nil;
    NSMutableData *copy = image.mutableCopy;
    arc4random_buf((uint8_t *)copy.mutableBytes + field.location, field.length);
    return copy;
}

NSString *KnownFirmware(NSData *data, NSURL *url) {
    if (!data.length || data.length > FirmwareMaxBytes)
        return nil;
    NSString *sum = FirmwareDigest(data);
    if ([sum isEqual:@"a64672714af37e34473e476ea930760d58e49c484388fdde3a9cf3952291e400"])
        return @"Integrated · 9345582";
    if ([sum isEqual:@"efaf6dec2fea08b4ca1e79116620e28aa80288a6353073f5b4bb5d8707a695df"])
        return @"Original fork · fabi5";
    // Locally generated receipt. Detects wrong builds and corruption, not provenance.
    NSString *receipt = [NSString stringWithContentsOfURL:[url URLByAppendingPathExtension:@"b1144c"]
                                                 encoding:NSUTF8StringEncoding
                                                    error:nil];
    SeedState state = InspectSeed(data, NULL);
    if ([receipt isEqual:[NSString stringWithFormat:@"B1144C single 2 PB6 SC1 %@\n", sum]] &&
        state == SeedReady)
        return @"B1144C · Secure Connections";
    if (state != SeedAbsent)
        return nil;
    if ([receipt isEqual:[NSString stringWithFormat:@"B1144C single 2 PB6 %@\n", sum]])
        return @"Local B1144C build";
    return nil;
}

BOOL SingleUSBDevice(NSString *probe) {
    BOOL found = NO;
    for (NSString *line in [probe componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        if (![line containsString:@"Found "] || ![line containsString:@"USB device"])
            continue;
        if (found || ![line hasSuffix:@"Found 1 USB device"])
            return NO;
        found = YES;
    }
    return found;
}

NSString *VerifiedChipID(NSString *info) {
    // wchisp prefixes each line with a timestamp and log level. Require a
    // single complete record so a second chip cannot supply a missing field.
    NSString *uid = nil;
    BOOL model = NO, version = NO;
    for (NSString *line in [info componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *entry = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([entry containsString:@"Chip: "]) {
            if (model || ![entry hasSuffix:@"Chip: CH582[0x8216] (Code Flash: 448KiB, Data EEPROM: 32KiB)"])
                return nil;
            model = YES;
        } else if ([entry containsString:@"BTVER(bootloader ver): "]) {
            if (version || ![entry hasSuffix:@"BTVER(bootloader ver): 02.40"])
                return nil;
            version = YES;
        } else if ([entry containsString:@"Chip UID: "]) {
            if (uid)
                return nil;
            NSRange match = [entry rangeOfString:@"Chip UID: [0-9A-F]{2}(?:-[0-9A-F]{2}){7}$"
                                         options:NSRegularExpressionSearch | NSCaseInsensitiveSearch];
            if (match.location == NSNotFound)
                return nil;
            uid = [entry substringFromIndex:match.location + @"Chip UID: ".length].uppercaseString;
        }
    }
    return model && version ? uid : nil;
}
