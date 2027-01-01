#import "Import.h"
#import "SimulatorReply.h"
#import "core/BadgeWindow.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSColor *rgb(int c) {
    return [NSColor colorWithSRGBRed:(c >> 16) / 255.0
                               green:((c >> 8) & 255) / 255.0
                                blue:(c & 255) / 255.0
                               alpha:1];
}
static void box(NSRect rect, CGFloat radius, NSColor *color) {
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
}
@interface Panel : NSView
@property(copy) NSString *bits;
@end
@implementation Panel
- (BOOL)isFlipped {
    return YES;
}
- (void)drawRect:(NSRect)dirty {
    box(NSMakeRect(33, 53, 734, 206), 18, rgb(0x393c42));
    box(NSMakeRect(34, 54, 732, 204), 17, rgb(0x0b0c0f));
    NSBezierPath *on = [NSBezierPath bezierPath], *off = [NSBezierPath bezierPath];
    for (int x = 0; x < 44; x++) {
        int col = self.bits ? (int)strtol([[self.bits substringWithRange:NSMakeRange(3 * x, 3)] UTF8String],
                                          NULL, 16)
                            : 0;
        for (int y = 0; y < 11; y++) {
            NSBezierPath *dots = col & (1 << y) ? on : off;
            [dots appendBezierPathWithOvalInRect:NSMakeRect(50 + x * 16, 70 + y * 16, 12, 12)];
        }
    }
    [rgb(0x28272a) setFill];
    [off fill];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *glow = [NSShadow new];
    glow.shadowBlurRadius = 9;
    glow.shadowOffset = NSZeroSize;
    glow.shadowColor = rgb(0xff431d);
    [glow set];
    [rgb(0xff6435) setFill];
    [on fill];
    [NSGraphicsContext restoreGraphicsState];
    box(NSMakeRect(33, 433, 734, 1), 0, NSColor.separatorColor);
}
@end

@interface Key : NSView
@property(copy) NSString *title;
@property(nonatomic) BOOL down;
@property BOOL tapped;
@end
@implementation Key
- (BOOL)isFlipped {
    return YES;
}
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
- (void)setDown:(BOOL)v {
    if (v && !_down)
        _tapped = YES;
    _down = v;
    self.needsDisplay = YES;
}
- (BOOL)accessibilityPerformPress {
    self.tapped = YES;
    return YES;
}
- (void)mouseDown:(NSEvent *)e {
    self.down = YES;
}
- (void)mouseUp:(NSEvent *)e {
    self.down = NO;
}
- (void)drawRect:(NSRect)dirty {
    box(self.bounds, 10, _down ? NSColor.controlAccentColor : NSColor.separatorColor);
    box(NSInsetRect(self.bounds, 1, 1), 9,
        _down ? NSColor.selectedContentBackgroundColor : NSColor.quaternaryLabelColor);
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName : _down ? NSColor.alternateSelectedControlTextColor
                                               : NSColor.labelColor
    };
    NSSize size = [_title sizeWithAttributes:attrs];
    [_title drawAtPoint:NSMakePoint((self.bounds.size.width - size.width) / 2,
                                    (self.bounds.size.height - size.height) / 2)
         withAttributes:attrs];
}
@end

@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate> {
    NSWindow *window;
    Panel *panel;
    NSTextField *status, *feedback, *message, *stats;
    NSPopUpButton *effect;
    NSButton *pause, *sendButton;
    Key *keys[2];
    NSTask *task;
    NSFileHandle *input, *output;
    NSTimer *timer;
    BOOL busy, paused;
    NSString *pending, *pendingTitle;
    double last, feedbackUntil;
    int mask, ticks[2];
}
@end

@implementation App
- (NSTextField *)label:(NSString *)s rect:(NSRect)r size:(int)size color:(NSColor *)color {
    NSTextField *l = [NSTextField labelWithString:s];
    l.frame = r;
    l.textColor = color;
    l.font = [NSFont systemFontOfSize:size weight:size >= 18 ? NSFontWeightBold : NSFontWeightMedium];
    [panel addSubview:l];
    return l;
}
- (NSButton *)button:(NSString *)s rect:(NSRect)r action:(SEL)a {
    NSButton *b = [NSButton buttonWithTitle:s target:self action:a];
    b.frame = r;
    [panel addSubview:b];
    return b;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    window = BadgeMainWindow(@"Badge Simulator", self);
    NSView *root = window.contentView;
    panel = [[Panel alloc] initWithFrame:BadgeWindowBounds];
    [root addSubview:panel];
    [self label:@"Firmware simulator" rect:NSMakeRect(33, 17, 245, 32) size:21 color:NSColor.labelColor];
    [self label:@"B1144C   /   44 × 11"
           rect:NSMakeRect(281, 23, 163, 22)
           size:13
          color:NSColor.secondaryLabelColor];
    status = [self label:@"Starting…"
                    rect:NSMakeRect(451, 22, 316, 24)
                    size:14
                   color:BadgeStatusTextColor(NSColor.systemGreenColor)];
    status.alignment = NSTextAlignmentRight;
    for (int i = 0; i < 2; i++) {
        keys[i] = [[Key alloc] initWithFrame:NSMakeRect(33 + i * 158, 277, 150, 56)];
        keys[i].title = i ? @"↓   KEY2" : @"↑   KEY1";
        [keys[i] setAccessibilityElement:YES];
        [keys[i] setAccessibilityRole:NSAccessibilityButtonRole];
        [keys[i] setAccessibilityLabel:i ? @"KEY2, down arrow" : @"KEY1, up arrow"];
        [panel addSubview:keys[i]];
    }
    [self label:@"Hold KEY2 for the menu. Tap ↑ or ↓ to navigate."
           rect:NSMakeRect(358, 280, 409, 22)
           size:14
          color:NSColor.labelColor];
    [self label:@"Hold either key to select. Hold KEY2 for 3 s to enter ISP."
           rect:NSMakeRect(358, 306, 409, 22)
           size:13
          color:NSColor.secondaryLabelColor];
    feedback = [self label:@""
                      rect:NSMakeRect(33, 365, 734, 52)
                      size:14
                     color:BadgeStatusTextColor(NSColor.systemOrangeColor)];
    feedback.maximumNumberOfLines = 2;
    feedback.lineBreakMode = NSLineBreakByWordWrapping;
    pause = [self button:@"Pause" rect:NSMakeRect(33, 455, 150, 34) action:@selector(toggle:)];
    [self button:@"Restart" rect:NSMakeRect(191, 455, 150, 34) action:@selector(restart:)].toolTip =
        @"Restart while keeping simulated settings and messages.";
    NSButton *fresh = [self button:@"Clear simulation"
                              rect:NSMakeRect(597, 455, 170, 34)
                            action:@selector(clear:)];
    fresh.toolTip = @"Erase simulated settings and restore HELLO";
    stats = [self label:@"" rect:NSMakeRect(33, 505, 734, 24) size:13 color:NSColor.secondaryLabelColor];
    [self label:@"Simulated messages" rect:NSMakeRect(818, 17, 374, 32) size:21 color:NSColor.labelColor];
    [self label:@"Text" rect:NSMakeRect(818, 72, 374, 23) size:15 color:NSColor.labelColor];
    message = [[NSTextField alloc] initWithFrame:NSMakeRect(818, 99, 374, 30)];
    message.font = [NSFont systemFontOfSize:16];
    message.stringValue = @"HELLO";
    message.placeholderString = @"Type a message";
    [message setAccessibilityLabel:@"Simulated message"];
    message.target = self;
    message.action = @selector(upload:);
    [panel addSubview:message];
    effect = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(818, 139, 209, 34) pullsDown:NO];
    [effect addItemsWithTitles:@[
        @"Scroll left", @"Scroll right", @"Scroll up", @"Scroll down", @"Fixed", @"Animation", @"Snowflake",
        @"Picture", @"Laser"
    ]];
    [effect selectItemAtIndex:4];
    [effect setAccessibilityLabel:@"Text effect"];
    [panel addSubview:effect];
    sendButton = [self button:@"Load text" rect:NSMakeRect(1035, 139, 157, 34) action:@selector(upload:)];
    [self label:@"Artwork" rect:NSMakeRect(818, 214, 374, 23) size:15 color:NSColor.labelColor];
    [self label:@"Choose a Studio .badge file, an image or a GIF."
           rect:NSMakeRect(818, 243, 374, 23)
           size:13
          color:NSColor.secondaryLabelColor];
    [self button:@"Load artwork…" rect:NSMakeRect(818, 274, 374, 34) action:@selector(importImage:)];
    NSTextField *hint =
        [self label:@"Only the simulated badge changes. Quitting discards its messages and settings."
               rect:NSMakeRect(818, 463, 374, 68)
               size:13
              color:NSColor.secondaryLabelColor];
    hint.maximumNumberOfLines = 3;
    hint.lineBreakMode = NSLineBreakByWordWrapping;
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
                                         if (self->panel.hidden || (e.keyCode != 125 && e.keyCode != 126))
                                             return e;
                                         int i = e.keyCode == 125;
                                         self->keys[i].down = e.type == NSEventTypeKeyDown;
                                         return nil;
                                     }];
    [self launch];
}
- (void)windowDidResize:(NSNotification *)n {
    window.contentView.bounds = BadgeWindowBounds;
}
- (void)launch {
    task = [NSTask new];
    task.executableURL = [[NSBundle mainBundle] URLForResource:@"sim" withExtension:nil];
    task.arguments = @[ @"live" ];
    NSPipe *in = [NSPipe pipe], *out = [NSPipe pipe];
    task.standardInput = in;
    task.standardOutput = out;
    input = in.fileHandleForWriting;
    output = out.fileHandleForReading;
    NSError *err = nil;
    if (!task.executableURL || ![task launchAndReturnError:&err]) {
        status.stringValue = @"Stopped";
        feedback.stringValue = err.localizedDescription ?: @"Simulator worker is missing. Rebuild the app.";
        return;
    }
    last = NSProcessInfo.processInfo.systemUptime;
    timer = [NSTimer timerWithTimeInterval:0.02
                                    target:self
                                  selector:@selector(tick:)
                                  userInfo:nil
                                   repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}
- (void)windowDidResignKey:(NSNotification *)n {
    keys[0].down = keys[1].down = NO;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)app {
    return YES;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    [timer invalidate];
    [input closeFile];
}
- (void)toggle:(id)sender {
    paused = !paused;
    pause.title = paused ? @"Resume" : @"Pause";
}
- (void)restart:(id)sender {
    if (paused)
        [self toggle:nil];
    pendingTitle = nil;
    if (!task.running || !timer.valid) {
        pending = nil;
        [input closeFile];
        [timer invalidate];
        busy = NO;
        [self launch];
        return;
    }
    pending = @"reset";
}
- (void)clear:(id)sender {
    [self restart:nil];
    pending = @"clear";
    message.stringValue = @"HELLO";
    [effect selectItemAtIndex:4];
}
- (void)notice:(NSString *)s {
    feedback.stringValue = s;
    feedbackUntil = NSProcessInfo.processInfo.systemUptime + 4;
}
- (void)upload:(id)sender {
    NSString *s = message.stringValue;
    if (!s.length || s.length > 213 ||
        [s rangeOfString:@"[^ -~]" options:NSRegularExpressionSearch].location != NSNotFound) {
        [self notice:@"Use 1–213 printable ASCII characters."];
        return;
    }
    [self queue:s
           mode:effect.indexOfSelectedItem
          title:[NSString stringWithFormat:@"%@ · %@", effect.titleOfSelectedItem, s]];
}
- (void)importImage:(id)sender {

    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.allowedContentTypes = @[
        UTTypeGIF, UTTypePNG, UTTypeJPEG, UTTypeTIFF, UTTypeWebP, UTTypeBMP,
        [UTType typeWithFilenameExtension:@"badge"] ?: UTTypeData
    ];
    [picker beginSheetModalForWindow:window
                   completionHandler:^(NSModalResponse result) {
                       if (result != NSModalResponseOK)
                           return;
                       NSInteger mode = 9;
                       NSString *hex = ImportBadge(picker.URL, &mode);
                       if (!hex) {
                           [self notice:@"Invalid artwork. Choose a Badge Studio export, GIF or image."];
                           return;
                       }
                       [self queue:hex mode:mode title:picker.URL.lastPathComponent];
                   }];
}
- (void)queue:(NSString *)payload mode:(NSInteger)animation title:(NSString *)title {
    if (paused)
        [self toggle:nil];
    pending = [NSString stringWithFormat:@"%ld -1 %@", (long)animation, payload];
    pendingTitle = title;
    [window makeFirstResponder:nil];
}
- (void)tick:(NSTimer *)timer {
    double t = NSProcessInfo.processInfo.systemUptime;
    if (busy)
        return;
    int ms = MIN(100, MAX(1, round((t - last) * 1000)));
    last = t;
    if (paused) {
        status.stringValue = @"Paused";
        return;
    }
    mask = 0;
    for (int i = 0; i < 2; i++) {
        if (keys[i].tapped) {
            ticks[i] = 120;
            keys[i].tapped = NO;
        }
        if (keys[i].down || ticks[i] > 0)
            mask |= 1 << i;
        ticks[i] = MAX(0, ticks[i] - ms);
    }
    BOOL control = [pending isEqual:@"clear"] || [pending isEqual:@"reset"];
    BOOL sent = pending && !control;
    NSString *title = sent ? pendingTitle : nil;
    NSString *line =
        control ? pending : [NSString stringWithFormat:@"%d %d %@", ms, mask, pending ?: @"-1 -1"];
    pending = nil;
    pendingTitle = nil;
    // Keep an old worker's final reply from altering a freshly restarted session.
    NSTask *worker = task;
    NSFileHandle *writer = input, *reader = output;
    busy = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        NSString *response = nil;
        @try {
            [writer writeData:[[line stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]];
            NSMutableData *data = [NSMutableData data];
            while (data.length < 4096) {
                NSData *chunk = reader.availableData;
                if (!chunk.length)
                    break;
                [data appendData:chunk];
                if (((const char *)data.bytes)[data.length - 1] == '\n')
                    break;
            }
            response = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        } @catch (NSException *exception) {
            NSLog(@"%@", exception);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (worker != self->task)
                return;
            [self displayFrame:response title:title];
            self->busy = NO;
        });
    });
}
- (void)displayFrame:(NSString *)response title:(NSString *)title {
    SimulatorReply *reply = [[SimulatorReply alloc] initWithLine:response];
    if (!reply) {
        [timer invalidate];
        [input closeFile];
        status.stringValue = @"Stopped";
        feedback.stringValue = @"Simulator stopped. Click Restart to run again.";
        return;
    }
    if (![panel.bits isEqual:reply.columns]) {
        panel.bits = reply.columns;
        panel.needsDisplay = YES;
    }
    status.stringValue = paused ? @"Paused" : reply.modeName;
    stats.stringValue = reply.stats;
    if (title && !pending) {
        switch (reply.result) {
        case 0:
            [self notice:[@"Loaded · " stringByAppendingString:title]];
            break;
        case -4:
            [self notice:@"In BLUETOOTH, hold SECURITY and confirm ALLOW ALL to simulate uploads."];
            break;
        default:
            [self notice:@"Message rejected. Check the badge state."];
            break;
        }
    }
    if (reply.mode == SimulatorOff)
        feedback.stringValue = @"Hold KEY1 for one second to wake the badge.";
    else if (reply.mode == SimulatorBootloader)
        feedback.stringValue = @"Simulated bootloader. Click Restart to return to the display.";
    else if (NSProcessInfo.processInfo.systemUptime > feedbackUntil)
        feedback.stringValue = reply.requiresPairing
                                   ? @"Bluetooth pairing requires a real badge. For simulated uploads, hold "
                                     @"SECURITY and confirm ALLOW ALL."
                                   : @"Fixed fits 7 characters per page. Choose Scroll left for longer text.";
    if (reply.mode >= SimulatorOff)
        feedbackUntil = 0;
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
