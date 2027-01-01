#import "BadgeFrames.h"
#import <TargetConditionals.h>
#if TARGET_OS_OSX
#import <Cocoa/Cocoa.h>
#endif
NSUInteger WriteReports(NSData *bytes, uint64_t expected, uint64_t connected,
                        BOOL (^writeReport)(const uint8_t *, NSUInteger));
NSData *StockBytes(Playlist list, NSDate *date);
NSData *BluetoothBytes(Playlist list);

#import "BadgeBluetooth.h"
#if TARGET_OS_OSX
void BadgeDraw(NSRect rect, NSData *frame, int turn, NSColor *light);
#endif
int BadgeIndex(int x, int y, int turn);
NSData *BadgeStreamPacket(NSData *frame);
