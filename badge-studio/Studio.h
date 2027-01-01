#import "core/BadgeCore.h"
#import "core/BadgeImages.h"
// B1144C animation mode 0x75 advances one frame every five 25 ms steps.
enum { StudioFPS = 8 };
BOOL SaveArt(Loop frames, NSURL *url, BOOL gif);
@interface Editor : NSView
@property(copy) void (^changed)(NSString *);
- (NSString *)sendSummary;
- (BOOL)toggleUSBReview;
@property(copy) BOOL (^review)(Playlist, NSString *);

- (BOOL)shortcut:(NSString *)key;
- (void)openFile:(id)sender;
- (Playlist)snapshot;
@end
@interface Stock : NSView
@property(nonatomic, readonly) BOOL sending;
- (void)stage:(Playlist)list name:(NSString *)name;
@end
