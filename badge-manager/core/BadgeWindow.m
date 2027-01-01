#import "BadgeWindow.h"

const NSRect BadgeWindowBounds = {{0, 0}, {1210, 550}};

// Bright system accents need more contrast when used for small text on a light background.
NSColor *BadgeStatusTextColor(NSColor *accent) {
    return
        [NSColor colorWithName:nil
               dynamicProvider:^NSColor *(NSAppearance *appearance) {
                   NSAppearanceName style = [appearance
                       bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
                   if ([style isEqualToString:NSAppearanceNameDarkAqua])
                       return accent;
                   return [accent blendedColorWithFraction:0.4 ofColor:NSColor.blackColor] ?: accent;
               }];
}

static void installMenu(NSString *title) {
    NSMenu *bar = [NSMenu new];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:title];
    [bar addItemWithTitle:title action:nil keyEquivalent:@""].submenu = appMenu;
    [appMenu addItemWithTitle:@"Close" action:@selector(performClose:) keyEquivalent:@"w"];
    [appMenu addItemWithTitle:[@"Quit " stringByAppendingString:title]
                       action:@selector(terminate:)
                keyEquivalent:@"q"];
    NSMenu *edit = [[NSMenu alloc] initWithTitle:@"Edit"];
    [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""].submenu = edit;
    [edit addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    NSApp.mainMenu = bar;
}

NSWindow *BadgeMainWindow(NSString *title, id<NSWindowDelegate> delegate) {
    installMenu(title);
    NSWindow *window =
        [[NSWindow alloc] initWithContentRect:BadgeWindowBounds
                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                              NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
    window.title = title;
    window.releasedWhenClosed = NO;
    NSSize size = BadgeWindowBounds.size;
    window.contentAspectRatio = size;
    window.contentMinSize = NSMakeSize(size.width * .7, size.height * .7);
    NSScreen *screen = NSScreen.mainScreen;
    if (screen) {
        NSSize available = screen.visibleFrame.size;
        CGFloat scale = MIN(1, MIN(available.width / size.width, (available.height - 40) / size.height));
        [window setContentSize:NSMakeSize(size.width * scale, size.height * scale)];
    }
    window.contentView.bounds = BadgeWindowBounds;
    NSBox *sidebar = [[NSBox alloc] initWithFrame:NSMakeRect(800, 0, size.width - 800, size.height)];
    sidebar.boxType = NSBoxCustom;
    sidebar.titlePosition = NSNoTitle;
    sidebar.borderWidth = 0;
    if (@available(macOS 14, *))
        sidebar.fillColor = NSColor.quaternarySystemFillColor;
    else
        sidebar.fillColor = NSColor.quaternaryLabelColor;
    [window.contentView addSubview:sidebar];
    window.delegate = delegate;
    return window;
}
