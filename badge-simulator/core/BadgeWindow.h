#import <Cocoa/Cocoa.h>

extern const NSRect BadgeWindowBounds;
NSWindow *BadgeMainWindow(NSString *title, id<NSWindowDelegate> delegate);
NSColor *BadgeStatusTextColor(NSColor *accent);
