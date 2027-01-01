#import "Radio.h"
#import "core/BadgeWindow.h"

@interface Canvas : NSView
@property(copy) NSData *frameData;
@end
@implementation Canvas
- (BOOL)isFlipped {
    return YES;
}
- (void)drawRect:(NSRect)rect {
    [[NSColor colorWithWhite:.043 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:15 yRadius:15] fill];
    BadgeDraw(NSInsetRect(self.bounds, 15, 15), self.frameData, 0,
              [NSColor colorWithSRGBRed:1 green:.53 blue:.21 alpha:1]);
}
@end

@interface LiveApp : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate>
@end
@implementation LiveApp {
    Sources *sources;
    Radio *radio;
    NSWindow *window;
    NSStatusItem *item;
    NSView *body;
    Canvas *display;
    NSSegmentedControl *bleFilter;
    NSPopUpButton *source, *style, *locationDisplay, *rate;
    NSTextField *message, *detail, *minutes, *summary;
    NSButton *timerButton;
    NSTimer *ticker;
    id activity;
    double sampleAt, quitBy;
}
- (NSTextField *)label:(NSString *)value rect:(NSRect)rect size:(int)size {
    NSTextField *l = [NSTextField labelWithString:value];
    l.frame = rect;
    l.font = [NSFont systemFontOfSize:size weight:size >= 16 ? NSFontWeightSemibold : NSFontWeightRegular];
    if (size < 15)
        l.textColor = NSColor.secondaryLabelColor;
    [body addSubview:l];
    return l;
}
- (NSButton *)button:(NSString *)title x:(int)x y:(int)y width:(int)width action:(SEL)action {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    b.frame = NSMakeRect(x, y, width, 34);
    [body addSubview:b];
    return b;
}
- (NSPopUpButton *)menu:(NSArray *)values x:(int)x width:(int)width {
    NSPopUpButton *menu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, 213, width, 34) pullsDown:NO];
    [menu addItemsWithTitles:values];
    menu.target = self;
    menu.action = @selector(change:);
    [body addSubview:menu];
    return menu;
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    sources = [Sources new];
    window = BadgeMainWindow(@"Badge Live", self);
    body = window.contentView;
    item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.title = @"Badge Live";
    item.menu = [NSMenu new];
    [item.menu addItemWithTitle:@"Show Badge Live" action:@selector(show:) keyEquivalent:@""].target = self;
    [item.menu addItemWithTitle:@"Stop all streams" action:@selector(stop:) keyEquivalent:@""].target = self;
    [item.menu addItem:NSMenuItem.separatorItem];
    [item.menu addItemWithTitle:@"Quit Badge Live" action:@selector(terminate:) keyEquivalent:@"q"];
    [self label:@"Live display" rect:NSMakeRect(33, 501, 290, 32) size:21];
    summary = [self label:@"Preview" rect:NSMakeRect(337, 506, 430, 20) size:14];
    summary.alignment = NSTextAlignmentRight;
    display = [[Canvas alloc] initWithFrame:NSMakeRect(33, 263, 734, 234)];
    [body addSubview:display];
    source = [self menu:sources.names x:33 width:278];
    style = [self menu:@[ @"5 × 7  ·  Standard", @"3 × 5  ·  Compact", @"3 × 5  ·  Two lines" ]
                     x:319
                 width:254];
    locationDisplay = [self menu:@[ @"Split · Coordinates + street", @"Coordinates only" ] x:319 width:254];
    [locationDisplay setAccessibilityLabel:@"Location display"];
    locationDisplay.toolTip = @"Split uses Apple Maps and shows the street address on the badge.";
    rate = [self menu:@[ @"1 fps", @"4 fps", @"8 fps", @"12 fps", @"16 fps", @"20 fps" ] x:581 width:186];
    [rate setAccessibilityLabel:@"Maximum frame rate"];
    [style setAccessibilityLabel:@"Text layout"];
    [source setAccessibilityLabel:@"Live source"];
    [style selectItemAtIndex:2];
    [rate selectItemAtIndex:rate.numberOfItems - 1];
    message = [NSTextField textFieldWithString:sources.message];
    message.delegate = self;
    message.frame = NSMakeRect(33, 163, 734, 29);
    [body addSubview:message];
    minutes = [NSTextField textFieldWithString:@"5"];
    minutes.placeholderString = @"Minutes";
    minutes.frame = NSMakeRect(33, 163, 92, 29);
    [body addSubview:minutes];
    timerButton = [self button:@"Start countdown" x:133 y:160 width:196 action:@selector(startTimer:)];

    bleFilter = [NSSegmentedControl segmentedControlWithLabels:@[ @"All devices", @"Named only" ]
                                                  trackingMode:NSSegmentSwitchTrackingSelectOne
                                                        target:self
                                                        action:@selector(change:)];
    bleFilter.frame = NSMakeRect(33, 160, 734, 34);
    bleFilter.selectedSegment =
        [NSUserDefaults.standardUserDefaults boolForKey:@"StrongBLENamedOnly"] ? 1 : 0;
    [bleFilter setAccessibilityLabel:@"Strongest Bluetooth candidates"];
    [body addSubview:bleFilter];
    detail = [self label:@"" rect:NSMakeRect(33, 114, 734, 39) size:13];
    detail.maximumNumberOfLines = 2;
    detail.lineBreakMode = NSLineBreakByWordWrapping;
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    divider.frame = NSMakeRect(33, 53, 734, 1);
    [body addSubview:divider];
    [self label:@"Closing this window keeps streams running. Use Badge Live in the menu bar to stop."
           rect:NSMakeRect(33, 16, 734, 25)
           size:13];
    radio = [[Radio alloc] initWithFrame:NSMakeRect(800, 0, 410, 550) sources:sources];
    [body addSubview:radio];
    [self change:nil];
    [window center];
    [self show:nil];
}
- (void)windowDidResize:(NSNotification *)note {
    body.bounds = BadgeWindowBounds;
}
- (void)show:(id)sender {
    [window makeKeyAndOrderFront:nil];
    [self tick:nil];
    [NSApp activateIgnoringOtherApps:YES];
}
- (void)stop:(id)sender {
    [radio stopAll:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [self show:nil];
    return YES;
}
- (void)change:(id)sender {
    sources.current = source.titleOfSelectedItem;
    sources.layoutIndex = style.indexOfSelectedItem;
    NSString *s = sources.current;
    style.hidden = [s isEqual:Coordinates];
    locationDisplay.hidden = !style.hidden;
    sources.nearby.splitCoordinates = locationDisplay.indexOfSelectedItem == 0;
    message.hidden = ![s isEqual:SourceLiveText];
    minutes.hidden = ![s isEqual:SourceCountdown];
    timerButton.hidden = minutes.hidden && ![s isEqual:SourceStopwatch];
    timerButton.frame = NSMakeRect(minutes.hidden ? 33 : 133, 160, 196, 34);
    timerButton.title = minutes.hidden ? @"Start / reset stopwatch" : @"Start countdown (min)";
    bleFilter.hidden = ![s isEqual:StrongBLE];
    sources.nearby.namedOnly = bleFilter.selectedSegment == 1;
    if (sender == bleFilter)
        [NSUserDefaults.standardUserDefaults setBool:sources.nearby.namedOnly forKey:@"StrongBLENamedOnly"];
    BOOL hasOptions = !bleFilter.hidden || !message.hidden || !timerButton.hidden;
    detail.frame = NSMakeRect(33, hasOptions ? 114 : 151, 734, 39);
    detail.stringValue =
        @{
            SourceClock : @"Two lines shows the date below the time.",
            SourceStopwatch : @"Start the stopwatch or reset it to zero.",
            SourceCountdown : @"Enter a duration in minutes, up to 24 hours.",
            SourceLiveText : @"Two lines wraps text automatically. Use | to choose where to break.",
            SourceCycle : @"Clock, live text, CPU, memory and network rotate every five seconds.",
            SourceMemory : @"Approximate active, wired and compressed RAM.",
            SourceNetwork : @"Combined incoming and outgoing traffic on active interfaces."
        }[s]
            ?: @"Follow preview streams this display. Each badge can also use its own source.";
    if (!ticker || sender == rate) {
        [ticker invalidate];
        double interval = 1.0 / MAX(1, rate.titleOfSelectedItem.intValue);
        ticker = [NSTimer timerWithTimeInterval:interval target:self selector:@selector(tick:)
                                       userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:ticker forMode:NSRunLoopCommonModes];
    }
    [self tick:nil];
}
- (void)controlTextDidChange:(NSNotification *)n {
    NSString *s = message.stringValue;
    if (s.length > 200) {
        s = [s substringToIndex:200];
        message.stringValue = s;
    }
    sources.message = s;
}
- (void)startTimer:(id)sender {
    double now = NSProcessInfo.processInfo.systemUptime;
    if (minutes.hidden)
        sources.stopwatch = now;
    else if (minutes.doubleValue > 0 && minutes.doubleValue <= 1440)
        sources.countdown = now + minutes.doubleValue * 60;
    else {
        detail.stringValue = @"Enter a positive duration up to 1440 minutes.";
        return;
    }
    [self change:nil];
}
- (void)tick:(NSTimer *)timer {
    double now = NSProcessInfo.processInfo.systemUptime;
    if (quitBy && (!radio.running || now > quitBy)) {
        quitBy = 0;
        [NSApp replyToApplicationShouldTerminate:YES];
        return;
    }
    [radio tick:now];
    NSString *status = radio.summary;
    if (![summary.stringValue isEqual:status]) {
        summary.stringValue = status;
        item.button.title = [status isEqual:@"Preview"] ? @"Badge Live" :
            [@"Badge Live · " stringByAppendingString:status];
    }
    BOOL preview = window.isVisible && !window.isMiniaturized;
    NSMutableSet *selected = [radio.activeSources mutableCopy];
    if (preview)
        [selected addObject:sources.current];
    [sources.nearby update:selected now:now];
    if (selected.count && now >= sampleAt) {
        [sources measure];
        sampleAt = now + 1;
    }
    NSMutableDictionary *frames = [NSMutableDictionary dictionary];
    for (NSString *name in selected)
        frames[name] = [sources frame:name time:now];
    [radio publish:frames];
    if (preview) {
        if (IsNearby(sources.current))
            detail.stringValue = sources.nearby.details[sources.current] ?: @"Waiting for a reading…";
        if (![display.frameData isEqual:frames[sources.current]]) {
            display.frameData = frames[sources.current];
            display.needsDisplay = YES;
        }
    }
    if (radio.running && !activity)
        activity =
            [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                         reason:@"Streaming LED frames"];
    if (!radio.running && activity) {
        [NSProcessInfo.processInfo endActivity:activity];
        activity = nil;
    }
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
    if (!radio.running)
        return NSTerminateNow;
    [radio stopAll:nil];
    quitBy = NSProcessInfo.processInfo.systemUptime + 12;
    return NSTerminateLater;
}
@end
int main(void) {
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        LiveApp *delegate = [LiveApp new];
        app.delegate = delegate;
        [app run];
    }
}
