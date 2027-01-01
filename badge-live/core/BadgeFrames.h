#import <Foundation/Foundation.h>

// A frame is 44 little-endian 16-bit columns. Bit zero is the top LED.
typedef NSArray<NSData *> *Loop;
typedef NSArray<Loop> *Playlist;
enum {
    BadgeColumns = 44,
    BadgeRows = 11,
    BadgeFrameBytes = 88,
    BadgeFrameHexLength = 132,
    BadgeMaxTransferFrames = 28
};

BOOL BadgeFrameValid(NSData *frame);
NSUInteger BadgeTransferCount(NSUInteger count);
// Continuous columns in slot order, shared by .badge files and legacy Bluetooth.
NSData *BadgeTransferFrames(Playlist list);
NSString *PreviewHex(Playlist list);
NSData *BadgeFile(Playlist list);
NSString *BadgeFileColumns(NSData *data, NSUInteger *slots);
