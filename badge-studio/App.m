#import "Bluetooth.h"
#import "Studio.h"
#import "core/BadgeWindow.h"
@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate> {
    NSWindow *window;
    Editor *editor;
    Stock *stock;
    BadgeBrowser *browser;
}
@end

@implementation App
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    window = BadgeMainWindow(@"Badge Studio", self);
    NSView *root = window.contentView;
    editor = [[Editor alloc] initWithFrame:NSMakeRect(0, 0, 800, 550)];
    [root addSubview:editor];
    browser = [[BadgeBrowser alloc] initWithFrame:NSMakeRect(800, 0, 410, 550)];
    [root addSubview:browser];
    stock = [[Stock alloc] initWithFrame:NSMakeRect(800, 0, 410, 550)];
    stock.hidden = YES;
    [root addSubview:stock];
    NSButton *transport = [NSButton buttonWithTitle:@"Stock USB…" target:self action:@selector(toggleUSB:)];
    transport.frame = NSMakeRect(818, 15, 148, 36);
    transport.toolTip = @"Review the original loop for a stock CH583 badge.";
    [root addSubview:transport];
    __weak App *weakApp = self;
    editor.review = ^BOOL(Playlist list, NSString *name) {
        App *owner = weakApp;
        if (!owner || owner->stock.sending || (list && owner->browser.sending))
            return NO;
        [owner->stock stage:list name:name];
        owner->stock.hidden = !list;
        owner->browser.hidden = list != nil;
        return YES;
    };
    editor.changed = ^(NSString *summary) {
        App *owner = weakApp;
        if (owner)
            owner->browser.editorSummary = summary;
    };

    __weak Editor *source = editor;
    browser.editorSource = ^NSData * {
        return BluetoothBytes(source.snapshot);
    };
    browser.editorSummary = editor.sendSummary;
    [window center];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:nil];
    [NSApp activateIgnoringOtherApps:YES];
    [NSEvent
        addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskKeyUp
                                     handler:^NSEvent *(NSEvent *e) {
                                         if ([self->window.firstResponder isKindOfClass:NSTextView.class] ||
                                             self->window.attachedSheet)
                                             return e;
                                         if (e.type != NSEventTypeKeyDown)
                                             return e;
                                         NSString *key = e.keyCode == 123 ? @"←"
                                                         : e.keyCode == 124
                                                             ? @"→"
                                                             : e.charactersIgnoringModifiers.lowercaseString;
                                         if (e.modifierFlags & NSEventModifierFlagCommand) {
                                             if (![key isEqual:@"z"])
                                                 return e;
                                             key = @"undo";
                                         }
                                         return [self->editor shortcut:key] ? nil : e;
                                     }];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--scan"])
        [browser scan];
}
- (void)toggleUSB:(NSButton *)sender {
    if (![editor toggleUSBReview]) {
        NSBeep();
        return;
    }
    sender.title = stock.hidden ? @"Stock USB…" : @"Back to editor";
    sender.toolTip = stock.hidden ? @"Review the original loop for a stock CH583 badge."
                                  : @"Return to Bluetooth and resume editing.";
}
- (void)windowDidResize:(NSNotification *)n {
    window.contentView.bounds = BadgeWindowBounds;
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    return !browser.sending && !stock.sending;
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    return browser.sending || stock.sending ? NSTerminateCancel : NSTerminateNow;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    return YES;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    [browser stop];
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
