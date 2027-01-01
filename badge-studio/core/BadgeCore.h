#import "BadgeFrames.h"
#import <Cocoa/Cocoa.h>
NSUInteger WriteReports(NSData *bytes, uint64_t expected, uint64_t connected,
                        BOOL (^writeReport)(const uint8_t *, NSUInteger));
NSData *StockBytes(Playlist list, NSDate *date);
NSData *BluetoothBytes(Playlist list);

#import "BadgeBluetooth.h"
void BadgeDraw(NSRect rect, NSData *frame, int turn, NSColor *light);
int BadgeIndex(int x, int y, int turn);
NSData *BadgeStreamPacket(NSData *frame);
