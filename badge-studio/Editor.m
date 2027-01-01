#import "Studio.h"
#import "scenes/badge.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Gallery scenes use nonnegative IDs from badge.h.
enum { DrawingScene = -1, ImageScene = -2 };

static NSData *blank(void) { return [NSMutableData dataWithLength:WIDTH * sizeof(Column)]; }
static NSData *picture(int tick) { return [NSData dataWithBytes:render(tick) length:WIDTH * sizeof(Column)]; }
static NSColor *color(int i) {
    unsigned colors[] = {0xff8736, 0xff4136, 0x4be881, 0x459cff, 0xff59ad, 0xe8eefc};
    unsigned c = colors[i];
    return [NSColor colorWithSRGBRed:(c >> 16) / 255.
                               green:((c >> 8) & 255) / 255.
                                blue:(c & 255) / 255.
                               alpha:1];
}
static NSImage *thumbnail(NSData *frame, int turn, NSColor *light) {
    NSSize size = turn ? NSMakeSize(9, 36) : NSMakeSize(66, 16.5);
    return [NSImage imageWithSize:size
                          flipped:YES
                   drawingHandler:^BOOL(NSRect rect) {
                       [[NSColor colorWithWhite:.043 alpha:1] setFill];
                       NSRectFill(rect);
                       BadgeDraw(rect, frame, turn, light);
                       return YES;
                   }];
}
@interface Flipped : NSView
@end
@implementation Flipped
- (BOOL)isFlipped {
    return YES;
}
@end

@implementation Editor {
    NSArray *library, *samples;
    NSMutableArray *drawing, *history, *events[2], *social;
    Playlist frozen;
    int tick, selected, turn, importTurn, state, previous;
    BOOL playing, ink, invalid;
    NSRect grid;
    NSSegmentedControl *mode, *battery, *orientation;
    NSPopUpButton *gallery, *tint, *scroll;
    NSButton *replaceFile, *aButton, *bButton, *play, *step, *restart, *invert, *copyButton, *undo;
    NSTextField *top, *bottom, *greeting, *word, *line1, *line2, *hint, *counter;
    NSSlider *threshold, *timeline;
    Flipped *tools;
    NSArray *drawButtons, *exports, *captions;
    NSTextField *thresholdLabel;
    int savedTick;
    BOOL savedPlaying;
    Flipped *strip;
    NSMutableArray<NSButton *> *thumbnails;
    NSButton *backPage, *nextPage;
    NSTimer *timer;
}
- (BOOL)isFlipped {
    return YES;
}
- (NSButton *)button:(NSString *)name action:(SEL)action {
    NSButton *b = [NSButton buttonWithTitle:name target:self action:action];
    [tools addSubview:b];
    return b;
}
- (NSPopUpButton *)menu:(NSArray *)names x:(int)x y:(int)y w:(int)w {
    NSPopUpButton *b = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, y, w, 30) pullsDown:NO];
    [b addItemsWithTitles:names];
    b.target = self;
    b.action = @selector(change:);
    [tools addSubview:b];
    return b;
}
- (NSTextField *)field:(NSString *)value {
    NSTextField *f = [NSTextField textFieldWithString:value];
    [tools addSubview:f];
    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(edited:)
                                               name:NSControlTextDidChangeNotification
                                             object:f];
    return f;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    NSURL *url = [NSBundle.mainBundle URLForResource:@"Gallery" withExtension:@"json"];
    library = [NSJSONSerialization
        JSONObjectWithData:[NSData dataWithContentsOfURL:url ?: [NSURL fileURLWithPath:@"Gallery.json"]]
                   options:0
                     error:nil];
    drawing = [NSMutableArray arrayWithObject:blank()];
    history = [NSMutableArray array];
    events[0] = [NSMutableArray array];
    events[1] = [NSMutableArray array];
    social = [@[ @"", @"", @"", @"", @"", @"" ] mutableCopy];
    environment(0x5a);
    tools = [[Flipped alloc] initWithFrame:NSMakeRect(20, 260, 630, 278)];
    [self addSubview:tools];
    orientation =
        [NSSegmentedControl segmentedControlWithLabels:@[ @"Horizontal", @"Vertical ↶", @"Vertical ↷" ]
                                          trackingMode:NSSegmentSwitchTrackingSelectOne
                                                target:self
                                                action:@selector(change:)];
    orientation.frame = NSMakeRect(362, 14, 297, 32);
    orientation.selectedSegment = 0;
    [orientation setToolTip:@"Horizontal" forSegment:0];
    [orientation setToolTip:@"Vertical, counterclockwise" forSegment:1];
    [orientation setToolTip:@"Vertical, clockwise" forSegment:2];
    [self addSubview:orientation];
    tint = [self menu:@[ @"Amber", @"Red", @"Green", @"Blue", @"Pink", @"White" ] x:667 y:15 w:100];
    [tint removeFromSuperview];
    [self addSubview:tint];
    mode = [NSSegmentedControl segmentedControlWithLabels:@[ @"Animations", @"Text", @"Draw", @"Import…" ]
                                             trackingMode:NSSegmentSwitchTrackingSelectOne
                                                   target:self
                                                   action:@selector(change:)];
    mode.frame = NSMakeRect(33, 14, 321, 32);
    mode.selectedSegment = 0;
    tint.toolTip = @"Preview LED color. The badge uses its built-in LEDs.";
    [tint setAccessibilityLabel:@"Preview LED color"];
    [mode setAccessibilityLabel:@"Editor mode"];
    [orientation setAccessibilityLabel:@"Badge orientation"];
    [self addSubview:mode];
    gallery = [self menu:[library valueForKey:@"name"] x:0 y:5 w:205];
    [gallery setAccessibilityLabel:@"Animation"];
    // Render menu thumbnails before restoring the active scene.
    for (NSUInteger i = 0; i < library.count; i++) {
        NSDictionary *entry = library[i];
        if ([entry[@"id"] intValue] == DISSOLVE)
            [gallery selectItemAtIndex:i];
        reset([entry[@"id"] intValue]);
        layout(0, 0);
        strcpy(message(), "40C3");
        NSData *sample = picture([entry[@"sample"] intValue]);
        [gallery itemAtIndex:i].image = thumbnail(sample, 0, color(0));
    }
    scroll = [self menu:@[ @"Across", @"Vertical", @"Two lines", @"Opposite" ] x:0 y:5 w:205];
    aButton = [self button:@"A" action:@selector(pressKey:)];
    bButton = [self button:@"B" action:@selector(pressKey:)];
    copyButton = [self button:@"Edit frames" action:@selector(copyLoop:)];
    top = [self field:@"HELLO"];
    bottom = [self field:@"WORLD"];
    greeting = [self field:@"MOIN"];
    word = [self field:@"40C3"];
    battery = [NSSegmentedControl segmentedControlWithLabels:@[ @"Open", @"Brief", @"Busy" ]
                                                trackingMode:NSSegmentSwitchTrackingSelectOne
                                                      target:self
                                                      action:@selector(change:)];
    [tools addSubview:battery];
    line1 = [self field:@""];
    line2 = [self field:@""];
    threshold = [NSSlider sliderWithValue:128 minValue:0 maxValue:255 target:self action:@selector(change:)];
    thresholdLabel = [NSTextField labelWithString:@"Threshold"];
    [tools addSubview:thresholdLabel];
    [threshold setAccessibilityLabel:@"Brightness threshold"];
    [scroll setAccessibilityLabel:@"Text direction"];
    [top setAccessibilityLabel:@"First text line"];
    [bottom setAccessibilityLabel:@"Second text line"];
    [line1 setAccessibilityLabel:@"First status line"];
    [line2 setAccessibilityLabel:@"Second status line"];
    [word setAccessibilityLabel:@"Dissolve text"];
    [greeting setAccessibilityLabel:@"Cat greeting"];
    top.placeholderString = @"Enter text";
    bottom.placeholderString = @"Second line";
    copyButton.toolTip = @"Copy the entire loop to Draw and edit the current frame.";
    threshold.toolTip = @"Brightness threshold";
    [tools addSubview:threshold];
    invert = [NSButton checkboxWithTitle:@"Invert" target:self action:@selector(change:)];
    [tools addSubview:invert];
    NSMutableArray *buttons = [NSMutableArray array];
    for (NSString *s in
         @[ @"Add frame", @"Duplicate", @"Move left", @"Move right", @"Delete", @"Clear", @"Undo" ]) {
        NSButton *b = [self button:s action:@selector(drawAction:)];
        b.tag = buttons.count;
        [buttons addObject:b];
    }
    drawButtons = buttons;
    strip = [[Flipped alloc] initWithFrame:NSMakeRect(0, 39, 630, 66)];
    [tools addSubview:strip];
    thumbnails = [NSMutableArray array];
    for (int i = 0; i < 9; i++) {
        NSButton *b = [NSButton buttonWithTitle:@"" target:self action:@selector(pickFrame:)];
        [strip addSubview:b];
        if (i == 0 || i == 8) {
            b.title = i ? @"›" : @"‹";
            b.frame = NSMakeRect(i ? 600 : 0, 13, 30, 38);
            b.toolTip = i ? @"Next seven frames" : @"Previous seven frames";
            if (i)
                nextPage = b;
            else
                backPage = b;
        } else {
            b.bezelStyle = NSBezelStyleRegularSquare;
            b.imagePosition = NSImageAbove;
            b.wantsLayer = YES;
            b.layer.cornerRadius = 6;
            b.layer.borderColor = color(0).CGColor;
            b.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightMedium];
            [thumbnails addObject:b];
        }
    }
    undo = buttons.lastObject;
    hint = [NSTextField labelWithString:@""];
    hint.textColor = NSColor.secondaryLabelColor;
    [tools addSubview:hint];
    play = [self button:@"Pause" action:@selector(play:)];
    step = [self button:@"Step" action:@selector(step:)];
    restart = [self button:@"Restart" action:@selector(restart:)];
    timeline = [NSSlider sliderWithValue:0 minValue:0 maxValue:41 target:self action:@selector(seek:)];
    [tools addSubview:timeline];
    counter = [NSTextField labelWithString:@""];
    [tools addSubview:counter];
    replaceFile = [self button:@"Choose file…" action:@selector(openFile:)];
    play.toolTip = @"Play or pause (Space)";
    step.toolTip = @"Next frame (→). Use ← for the previous frame.";
    restart.toolTip = @"Return to the beginning and reset scene controls (R)";
    [timeline setAccessibilityLabel:@"Frame"];
    counter.alignment = NSTextAlignmentRight;
    counter.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightMedium];
    counter.textColor = NSColor.secondaryLabelColor;
    exports = @[
        [self button:@"Export PNG…" action:@selector(save:)],
        [self button:@"Export GIF…" action:@selector(save:)],
        [self button:@"Export .badge…" action:@selector(exportBadge:)]
    ];
    [exports[1] setTag:1];
    captions = @[
        [NSTextField labelWithString:@"Current frame"], [NSTextField labelWithString:@"Full animation"],
        [NSTextField labelWithString:@"Converted badge artwork"]
    ];
    for (NSTextField *caption in captions) {
        caption.textColor = NSColor.secondaryLabelColor;
        caption.font = [NSFont systemFontOfSize:12];
        caption.alignment = NSTextAlignmentCenter;
        [tools addSubview:caption];
    }
    NSBox *divider = [NSBox new];
    divider.boxType = NSBoxSeparator;
    divider.frame = NSMakeRect(0, 169, 630, 1);
    divider.autoresizingMask = NSViewWidthSizable;
    [tools addSubview:divider];

    [self registerForDraggedTypes:@[ NSPasteboardTypeFileURL ]];
    playing = YES;
    [self change:mode];
    __weak Editor *weak = self;
    timer = [NSTimer scheduledTimerWithTimeInterval:1.0 / StudioFPS
                                            repeats:YES
                                              block:^(NSTimer *t) {
                                                  [weak advance];
                                              }];
    return self;
}
- (void)dealloc {
    [timer invalidate];
}
- (int)scene {
    switch (mode.selectedSegment) {
    case 0:
        return [library[gallery.indexOfSelectedItem][@"id"] intValue];
    case 1:
        return MARQUEE;
    case 2:
        return DrawingScene;
    default:
        return ImageScene;
    }
}
- (void)put:(NSString *)s offset:(int)offset limit:(NSUInteger)limit compact:(BOOL)small {
    NSString *value = s.uppercaseString;
    if (value.length > limit)
        invalid = YES;
    for (NSUInteger i = 0; i < MIN(limit, value.length); i++) {
        unichar c = [value characterAtIndex:i];
        if (c < 32 || c > 95 || (small && !strchr("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !?:./'+&-", c))) {
            c = '?';
            invalid = YES;
        }
        message()[offset + i] = c;
    }
}
- (void)restore {
    int scene = self.scene;
    if (scene < 0)
        return;
    reset(scene);
    layout(turn, scene == MARQUEE ? (int)scroll.indexOfSelectedItem : !!turn);
    memset(message(), 0, MESSAGE_SIZE * 2);
    invalid = NO;
    if (scene == BATTERY) {
        for (int i = 0; i < 6; i++)
            [self put:social[i] offset:i * 10 limit:9 compact:YES];
    } else if (scene == MARQUEE) {
        BOOL two = scroll.indexOfSelectedItem >= 2;
        [self put:top.stringValue offset:0 limit:96 compact:two];
        if (two)
            [self put:bottom.stringValue offset:97 limit:96 compact:YES];
    } else if (scene == CAT || scene == DISSOLVE)
        [self put:scene == CAT ? greeting.stringValue : word.stringValue
             offset:0
              limit:(scene == CAT ? 4 : 7)
            compact:NO];
    for (NSArray *event in events[mode.selectedSegment])
        press([event[0] intValue], [event[1] intValue]);
}
- (int)count {
    if (frozen)
        return (int)(frozen.count * frozen.firstObject.count);
    switch (self.scene) {
    case DrawingScene:
        return (int)drawing.count;
    case ImageScene:
        return MAX(1, (int)samples.count);
    default:
        return period();
    }
}
- (NSData *)frameAt:(int)i {
    if (frozen)
        return frozen[i / frozen.firstObject.count][i % frozen.firstObject.count];
    if (self.scene == DrawingScene)
        return drawing[i % drawing.count];
    if (self.scene != ImageScene)
        return picture(i);
    if (!samples.count)
        return blank();
    const int16_t *values = [samples[i % samples.count] bytes];
    const int width = importTurn ? HEIGHT : WIDTH;
    const int cutoff = threshold.intValue;
    const BOOL inverted = invert.state != NSControlStateValueOff;
    Column cols[WIDTH] = {0};
    for (int j = 0; j < WIDTH * HEIGHT; j++) {
        if (values[j] < 0 || (values[j] >= cutoff) == inverted)
            continue;
        int p = BadgeIndex(j % width, j / width, importTurn);
        cols[p % WIDTH] |= 1 << (p / WIDTH);
    }
    return [NSData dataWithBytes:cols length:sizeof cols];
}
- (Loop)loop {
    int start = self.scene == MARQUEE || (self.scene == CAT && control(1)) ? tick : 0;
    NSMutableArray *frames = [NSMutableArray array];
    for (int i = 0; i < self.count; i++)
        [frames addObject:[self frameAt:start + i]];
    return frames;
}
- (Playlist)snapshot {
    if (frozen)
        return frozen;
    if (self.scene != BATTERY)
        return @[ [self loop] ];
    NSMutableArray *list = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        [list addObject:[self loop]];
        press(1, 0);
    }
    return list;
}
- (void)pickFrame:(NSButton *)sender {
    if (frozen || self.scene != DrawingScene)
        return;
    playing = NO;
    tick = (int)sender.tag;
    [self update];
}
- (void)refreshStrip {
    if (strip.hidden)
        return;
    int n = (int)drawing.count, current = tick % n, first = current / 7 * 7;
    backPage.enabled = first > 0;
    backPage.tag = MAX(0, current - 7);
    nextPage.enabled = first + 7 < n;
    nextPage.tag = MIN(n - 1, current + 7);
    NSColor *light = color((int)tint.indexOfSelectedItem);
    for (int i = 0; i < 7; i++) {
        NSButton *b = thumbnails[i];
        int index = first + i;
        b.hidden = index >= n;
        if (b.hidden)
            continue;
        b.tag = index;
        b.title = [NSString stringWithFormat:@"%d", index + 1];
        b.layer.borderWidth = index == current ? 2 : 0;
        [b setAccessibilitySelected:index == current];
        b.toolTip = [NSString stringWithFormat:@"Edit frame %d of %d", index + 1, n];
        [b setAccessibilityLabel:b.toolTip];
        b.image = thumbnail(drawing[index], turn, light);
    }
    for (NSButton *button in drawButtons) {
        switch (button.tag) {
        case 0:
        case 1:
            button.enabled = n < 42;
            break;
        case 2:
            button.enabled = current > 0;
            break;
        case 3:
            button.enabled = current < n - 1;
            break;
        case 4:
            button.enabled = n > 1;
            break;
        }
    }
}
// The same rows fit beside a portrait board or below a landscape board.
- (void)layoutTools {
    tools.frame = turn ? NSMakeRect(155, 129, 630, 278) : NSMakeRect(33, 265, 734, 278);
    CGFloat w = NSWidth(tools.bounds);
    CGFloat picker = round(w * .32), action = floor((w - picker - 132) / 2);
    gallery.frame = scroll.frame = NSMakeRect(0, 4, picker, 30);
    aButton.frame = NSMakeRect(picker + 8, 3, action, 32);
    bButton.frame = NSMakeRect(picker + 16 + action, 3, w - picker - action - 132, 32);
    copyButton.frame = NSMakeRect(w - 108, 3, 108, 32);
    CGFloat half = floor((w - 8) / 2);
    top.frame = NSMakeRect(0, 46, bottom.hidden ? w : half, 26);
    bottom.frame = NSMakeRect(half + 8, 46, w - half - 8, 26);
    greeting.frame = word.frame = NSMakeRect(0, 46, picker, 26);
    CGFloat third = floor((w - 16) / 3);
    battery.frame = NSMakeRect(0, 44, 220, 30);
    CGFloat statusWidth = (w - 236) / 2;
    line1.frame = NSMakeRect(228, 46, statusWidth, 26);
    line2.frame = NSMakeRect(236 + statusWidth, 46, statusWidth, 26);
    thresholdLabel.frame = NSMakeRect(0, 10, 78, 22);
    threshold.frame = NSMakeRect(80, 5, w - 430, 28);
    invert.frame = NSMakeRect(w - 340, 5, 80, 28);
    replaceFile.frame = NSMakeRect(w - 252, 3, 136, 32);
    hint.frame =
        NSMakeRect(0, (!top.hidden || !battery.hidden || !greeting.hidden || !word.hidden) ? 81 : 58, w, 24);
    CGFloat x = 0;
    for (NSButton *button in drawButtons) {
        CGFloat end = round((button.tag + 1) * (w + 5) / 7) - 5;
        button.frame = NSMakeRect(x, 3, end - x, 32);
        x = end + 5;
    }
    strip.frame = NSMakeRect(0, 41, w, 66);
    nextPage.frame = NSMakeRect(w - 30, 13, 30, 38);
    for (int i = 0; i < 7; i++) {
        CGFloat left = 35 + round(i * (w - 65) / 7);
        thumbnails[i].frame = NSMakeRect(left, 1, 30 + round((i + 1) * (w - 65) / 7) - left, 62);
    }
    play.frame = NSMakeRect(0, 116, 75, 32);
    step.frame = NSMakeRect(81, 116, 65, 32);
    restart.frame = NSMakeRect(152, 116, 80, 32);
    timeline.frame = NSMakeRect(241, 119, w - 370, 26);
    counter.frame = NSMakeRect(w - 122, 123, 122, 22);
    for (int i = 0; i < 3; i++) {
        CGFloat left = (third + 8) * i, width = i == 2 ? w - left : third;
        [exports[i] setFrame:NSMakeRect(left, 190, width, 32)];
        [captions[i] setFrame:NSMakeRect(left, 228, width, 22)];
    }
}
- (void)update {
    int scene = self.scene, n = self.count;
    BOOL draw = scene == DrawingScene, image = scene == ImageScene, textMode = scene == MARQUEE;
    strip.hidden = !draw || frozen;
    hint.hidden = !strip.hidden;
    [self refreshStrip];
    gallery.hidden = scene < 0 || textMode;
    scroll.hidden = !textMode;
    top.hidden = !textMode;
    bottom.hidden = !textMode || scroll.indexOfSelectedItem < 2;
    greeting.hidden = scene != CAT;
    word.hidden = scene != DISSOLVE;
    line1.hidden = line2.hidden = battery.hidden = scene != BATTERY;
    thresholdLabel.hidden = threshold.hidden = invert.hidden = replaceFile.hidden = !image;
    copyButton.hidden = draw;
    copyButton.enabled = !frozen && (!image || samples.count);
    for (NSButton *b in drawButtons)
        b.hidden = !draw;
    undo.enabled = !frozen && history.count > 0;
    aButton.hidden = bButton.hidden = scene < 0;
    NSDictionary *entry = library[gallery.indexOfSelectedItem];
    if (scene >= 0) {
        NSArray *a = entry[@"a"], *b = entry[@"b"];
        aButton.title =
            textMode ? @"A   Reverse" : [@"A   " stringByAppendingString:a[(control(1) + a.count) % a.count]];
        bButton.title =
            textMode ? @"B   Invert" : [@"B   " stringByAppendingString:b[(control(2) + b.count) % b.count]];
    }
    NSString *desc = entry[@"description"];
    if (scene == BATTERY) {
        state = control(1);
        battery.selectedSegment = state;
        line1.placeholderString = entry[@"lines"][state][0];
        line2.placeholderString = entry[@"lines"][state][1];
        if (!line1.currentEditor)
            line1.stringValue = social[2 * state];
        if (!line2.currentEditor)
            line2.stringValue = social[2 * state + 1];
    }
    if (scene == CAT)
        desc = [NSString stringWithFormat:@"Pets  %d    ·    Greeting up to four letters", control(1)];
    if (textMode)
        desc = scroll_distance() > 2 * n ? @"Fast scroll • shorten the message for readability."
               : bottom.hidden           ? @"Enter up to 96 characters. Use A to reverse or B to invert."
                                         : @"Both lines use the same loop length.";
    if (scene >= 0 && invalid)
        desc = @"Text shortened or unsupported symbols replaced with ?   ·   Check the preview.";
    self.toolTip = draw && !frozen ? @"Drag to paint. Start on a lit LED to erase. Up to 42 frames." : nil;
    if (image)
        desc = samples ? @"Adjust threshold and inversion before copying to Draw."
                       : @"Drop an image here or choose a file.";
    hint.stringValue =
        frozen ? @"USB review   ·   Frozen frames in upload order. Choose Back to editor to return." : desc;
    play.enabled = step.enabled = n > 1;
    restart.enabled = n > 1 || (!frozen && scene >= 0);
    if (n == 1)
        playing = NO;
    play.title = playing ? @"Pause" : @"Play";
    timeline.maxValue = MAX(n - 1, 1);
    timeline.enabled = n > 1;
    timeline.intValue = tick % n;
    counter.stringValue =
        n == 1 ? @"1 frame" : [NSString stringWithFormat:@"Frame %d of %d", 1 + tick % n, n];
    [self layoutTools];
    self.needsDisplay = YES;
    if (self.changed)
        self.changed(self.sendSummary);
}
- (NSString *)sendSummary {
    NSUInteger n = frozen ? frozen.firstObject.count : self.count;
    NSUInteger out = BadgeTransferCount(n);
    NSString *frames = n == out ? [NSString stringWithFormat:@"%lu %@", n, n == 1 ? @"frame" : @"frames"]
                                : [NSString stringWithFormat:@"%lu → %lu frames", n, out];
    return
        [NSString stringWithFormat:@"%@ · %@%@", self.title, self.scene == BATTERY ? @"3 × " : @"", frames];
}
- (void)drawRect:(NSRect)dirty {
    CGFloat pitch = turn ? 10 : 16;
    CGFloat w = (turn ? 11 : 44) * pitch, h = (turn ? 44 : 11) * pitch;
    grid = NSMakeRect((turn ? 78 : 400) - w / 2, (turn ? 295 : 156) - h / 2, w, h);
    [[NSColor colorWithWhite:.043 alpha:1] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(grid, -15, -15) xRadius:14 yRadius:14] fill];
    BadgeDraw(grid, [self frameAt:(frozen ? tick % self.count : tick)], turn,
              color((int)tint.indexOfSelectedItem));
}
- (void)edited:(NSNotification *)note {
    if (note.object == line1 || note.object == line2)
        social[2 * state + (note.object == line2)] = [note.object stringValue];
    [self restore];
    [self update];
}
- (void)change:(id)sender {
    if (previous == 2 && !frozen)
        selected = tick % drawing.count;
    if (sender == mode && self.scene == ImageScene && !samples) {
        mode.selectedSegment = previous;
        [self openFile:nil];
        return;
    }
    turn = orientation.selectedSegment == 1 ? -1 : orientation.selectedSegment == 2 ? 1 : 0;
    if (sender == battery) {
        int target = (int)battery.selectedSegment;
        for (int i = 0; i < 3 && control(1) != target; i++)
            [self pressKey:aButton];
    } else if (sender == mode || sender == gallery || sender == scroll) {
        previous = (int)mode.selectedSegment;
        if (sender != mode)
            [events[previous] removeAllObjects];
        tick = self.scene == DrawingScene ? selected : 0;
        playing = self.scene != DrawingScene;
    }
    [self restore];
    [self update];
}
- (void)pressKey:(id)sender {
    int key = sender == aButton ? 1 : 2;
    [events[mode.selectedSegment] addObject:@[ @(key), @(tick) ]];
    press(key, tick);
    [self update];
}
- (void)advance {
    if (playing && !self.hidden && self.count > 1) {
        tick++;
        [self refreshStrip];
        timeline.intValue = tick % self.count;
        counter.stringValue =
            [NSString stringWithFormat:@"Frame %d of %d", 1 + tick % self.count, self.count];
        self.needsDisplay = YES;
    }
}
- (void)play:(id)sender {
    playing = !playing;
    [self update];
}
- (void)step:(id)sender {
    playing = NO;
    tick = (tick + 1) % self.count;
    [self update];
}
- (void)seek:(id)sender {
    playing = NO;
    tick = timeline.intValue;
    [self update];
}
- (void)restart:(id)sender {
    tick = 0;
    if (!frozen && self.scene >= 0) {
        [events[mode.selectedSegment] removeAllObjects];
        [self restore];
    }
    [self update];
}
- (void)checkpoint {
    [history addObject:@[ [drawing copy], @(selected) ]];
    if (history.count > 100)
        [history removeObjectAtIndex:0];
}
- (void)copyLoop:(id)sender {
    [self checkpoint];
    // Transient scenes capture the loop from the playhead. Rotate it back
    // so the displayed frame stays at the same index as in the source.
    int index = tick % self.count;
    Loop frames = [self loop];
    drawing = [frames mutableCopy];
    if (self.scene == MARQUEE || (self.scene == CAT && control(1)))
        for (NSUInteger i = 0; i < frames.count; i++)
            drawing[(index + i) % frames.count] = frames[i];
    selected = index;
    mode.selectedSegment = 2;
    [self change:mode];
}
- (void)drawAction:(NSButton *)button {
    selected = tick % drawing.count;
    playing = NO;
    int op = (int)button.tag;
    if (op == 6) {
        if (!history.count)
            return;
        drawing = [history.lastObject[0] mutableCopy];
        selected = [history.lastObject[1] intValue];
        [history removeLastObject];
    } else {
        int n = (int)drawing.count;
        if ((op <= 1 && n >= 42) || (op == 2 && !selected) || (op == 3 && selected == n - 1) ||
            (op == 4 && n == 1)) {
            NSBeep();
            return;
        }
        [self checkpoint];
        if (op <= 1) {
            NSData *f = op ? drawing[selected] : blank();
            [drawing insertObject:f atIndex:selected + 1];
            selected++;
        } else if (op <= 3) {
            int dest = selected + (op == 2 ? -1 : 1);
            [drawing exchangeObjectAtIndex:selected withObjectAtIndex:dest];
            selected = dest;
        } else if (op == 4) {
            [drawing removeObjectAtIndex:selected];
            selected = MIN(selected, n - 2);
        } else
            drawing[selected] = blank();
    }
    tick = selected;
    [self update];
}
- (void)paint:(NSEvent *)event start:(BOOL)start {
    if (self.scene != DrawingScene || frozen)
        return;
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!NSPointInRect(p, grid))
        return;
    CGFloat pitch = grid.size.width / (turn ? 11 : 44);
    int i = BadgeIndex((p.x - grid.origin.x) / pitch, (p.y - grid.origin.y) / pitch, turn);
    selected = tick % drawing.count;
    playing = NO;
    NSMutableData *f = [drawing[selected] mutableCopy];
    Column *bits = f.mutableBytes;
    int mask = 1 << (i / 44);
    if (start) {
        [self checkpoint];
        ink = !(bits[i % 44] & mask);
    }
    if (ink)
        bits[i % 44] |= mask;
    else
        bits[i % 44] &= ~mask;
    drawing[selected] = f;
    [self update];
}
- (void)mouseDown:(NSEvent *)e {
    [self paint:e start:YES];
}
- (void)mouseDragged:(NSEvent *)e {
    [self paint:e start:NO];
}
- (BOOL)shortcut:(NSString *)key {
    if ([key isEqual:@" "] && play.enabled)
        [self play:nil];
    else if ([key isEqual:@"←"]) {
        playing = NO;
        tick = (tick + self.count - 1) % self.count;
        [self update];
    } else if ([key isEqual:@"→"])
        [self step:nil];
    else if ([key isEqual:@"r"] && !frozen)
        [self restart:nil];
    else if (!frozen && self.scene >= 0 && ([key isEqual:@"a"] || [key isEqual:@"b"]))
        [self pressKey:[key isEqual:@"a"] ? aButton : bButton];
    else if (!frozen && self.scene == DrawingScene && [key isEqual:@"undo"])
        [self drawAction:undo];
    else if (!frozen && !gallery.hidden && ([key isEqual:@"["] || [key isEqual:@"]"])) {
        [gallery
            selectItemAtIndex:(gallery.indexOfSelectedItem + library.count + ([key isEqual:@"["] ? -1 : 1)) %
                              library.count];
        [self change:gallery];
    } else
        return NO;
    return YES;
}
- (void)showFileError:(NSString *)message {
    // Draw mode uses the hint area for thumbnails.
    if (!self.window)
        return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = message;
    [alert beginSheetModalForWindow:self.window completionHandler:nil];
}
- (BOOL)load:(NSURL *)url {
    BOOL vertical = NO;
    NSArray *result = LoadSamples(url, &vertical);
    if (!result) {
        [self showFileError:@"Cannot read image. Choose a valid image up to 16 MB."];
        return NO;
    }
    samples = result;
    importTurn = vertical ? (turn ?: -1) : 0;
    orientation.selectedSegment = importTurn < 0 ? 1 : importTurn ? 2 : 0;
    mode.selectedSegment = 3;
    [self change:mode];
    return YES;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    return frozen ? NSDragOperationNone : NSDragOperationCopy;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSURL *url = [NSURL URLFromPasteboard:sender.draggingPasteboard];
    if (!url.isFileURL || frozen)
        return NO;
    return [self load:url];
}
- (void)openFile:(id)sender {
    if (frozen) {
        hint.stringValue = @"Choose Back to editor to leave USB review before importing.";
        return;
    }
    NSOpenPanel *p = NSOpenPanel.openPanel;
    p.allowedContentTypes = @[ UTTypeGIF, UTTypePNG, UTTypeJPEG, UTTypeWebP, UTTypeBMP, UTTypeTIFF ];
    [p beginSheetModalForWindow:self.window
              completionHandler:^(NSModalResponse r) {
                  if (r == NSModalResponseOK)
                      [self load:p.URL];
              }];
}
- (void)save:(NSButton *)sender {
    BOOL gif = sender.tag == 1;
    Loop frames = gif ? [self loop] : @[ [self frameAt:(frozen ? tick % self.count : tick)] ];
    NSSavePanel *p = NSSavePanel.savePanel;
    p.allowedContentTypes = @[ gif ? UTTypeGIF : UTTypePNG ];
    p.nameFieldStringValue = gif ? @"Badge.gif" : @"Badge.png";
    [p beginSheetModalForWindow:self.window
              completionHandler:^(NSModalResponse r) {
                  if (r == NSModalResponseOK && !SaveArt(frames, p.URL, gif))
                      [self showFileError:@"Could not save artwork."];
              }];
}
- (NSString *)title {
    if (mode.selectedSegment == 3)
        return @"Import";
    return mode.selectedSegment ? [mode labelForSegment:mode.selectedSegment] : gallery.titleOfSelectedItem;
}
- (BOOL)toggleUSBReview {
    Playlist next = frozen ? nil : self.snapshot;
    NSString *name =
        [NSString stringWithFormat:@"%@   ·   %lu %@ × %lu frames", self.title, next.count,
                                   next.count == 1 ? @"message" : @"messages", next.firstObject.count];
    if (!self.review || !self.review(next, name))
        return NO;
    if (next) {
        savedTick = tick;
        savedPlaying = playing;
    }
    frozen = next;
    for (NSControl *c in tools.subviews)
        if ([c isKindOfClass:NSControl.class] && c != timeline && c != play && c != step && c != restart &&
            !([c isKindOfClass:NSTextField.class] && ![(NSTextField *)c isEditable]))
            c.enabled = !frozen;
    mode.enabled = orientation.enabled = !frozen;
    tick = next ? 0 : savedTick;
    playing = next ? YES : savedPlaying;
    [self update];
    return YES;
}
- (void)exportBadge:(id)sender {
    NSData *file = BadgeFile(self.snapshot);
    if (!file) {
        NSBeep();
        return;
    }
    NSSavePanel *panel = NSSavePanel.savePanel;
    panel.allowedContentTypes = @[ [UTType typeWithFilenameExtension:@"badge"] ?: UTTypeData ];
    panel.nameFieldStringValue = @"Animation.badge";
    [panel beginSheetModalForWindow:self.window
                  completionHandler:^(NSModalResponse result) {
                      if (result != NSModalResponseOK)
                          return;
                      NSError *error = nil;
                      if (![file writeToURL:panel.URL options:NSDataWritingAtomic error:&error])
                          [NSApp presentError:error];
                  }];
}
@end
