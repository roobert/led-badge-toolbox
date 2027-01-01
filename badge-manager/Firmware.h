#import <Foundation/Foundation.h>

enum { FirmwareMaxBytes = 448 * 1024 };

BOOL NeedsProvisioning(NSData *image);
NSData *StagedImage(NSData *image);
NSString *FirmwareDigest(NSData *data);
NSString *KnownFirmware(NSData *data, NSURL *url);
NSString *VerifiedChipID(NSString *info);
BOOL SingleUSBDevice(NSString *probe);
