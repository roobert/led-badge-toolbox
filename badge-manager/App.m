#import "Devices.h"
#import "USB.h"
#import "core/BadgeWindow.h"
@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate> {
    NSWindow *window;
    USBUpdater *usb;
    Devices *devices;
    NSSegmentedControl *mode;
}
@end

@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    window = BadgeMainWindow(@"Badge Manager", self);
    NSView *root = window.contentView;
    usb = [[USBUpdater alloc] initWithFrame:BadgeWindowBounds];
    [root addSubview:usb];
    devices = [[Devices alloc] initWithFrame:BadgeWindowBounds];
    [root addSubview:devices];
    mode = [NSSegmentedControl segmentedControlWithLabels:@[ @"Firmware update", @"Badge settings" ]
                                             trackingMode:NSSegmentSwitchTrackingSelectOne
                                                   target:self
                                                   action:@selector(changeMode:)];
    mode.frame = NSMakeRect(33, 495, 360, 36);
    mode.selectedSegment = 0;
    [root addSubview:mode];
    [self changeMode:nil];
    [window center];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
- (void)changeMode:(id)sender {
    if (devices.writing || usb.working) {
        mode.selectedSegment = devices.hidden ? 0 : 1;
        NSBeep();
        return;
    }
    BOOL firmware = mode.selectedSegment == 0;
    if (firmware && sender)
        [devices stop];
    devices.hidden = firmware;
    usb.hidden = !firmware;
}
- (void)windowDidResize:(NSNotification *)n {
    window.contentView.bounds = BadgeWindowBounds;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    return !usb.writing && !devices.writing;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    return usb.writing || devices.writing ? NSTerminateCancel : NSTerminateNow;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        App *delegate = [App new];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}
