#import "UpdateLog.h"

@implementation UpdateLog {
    NSPanel *panel;
    NSMutableString *history;
    NSTextView *console;
    NSTextField *headline, *hint;
    NSProgressIndicator *spinner;
    NSButton *copyButton;
    NSString *status, *detailText;
    BOOL busy;
}

- (instancetype)init {
    if ((self = [super init]))
        history = [NSMutableString string];
    return self;
}

- (void)showWindow:(id)sender {
    [self.window makeKeyAndOrderFront:sender];
}

- (NSPanel *)window {
    if (panel)
        return panel;
    panel = [[NSPanel alloc]
        initWithContentRect:NSMakeRect(0, 0, 740, 466)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.title = @"Firmware update log";
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.contentMinSize = NSMakeSize(560, 340);
    NSView *root = panel.contentView;
    headline = [NSTextField labelWithString:@""];
    headline.font = [NSFont systemFontOfSize:17 weight:NSFontWeightSemibold];
    headline.frame = NSMakeRect(18, 425, 660, 24);
    headline.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [root addSubview:headline];
    spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(696, 425, 22, 22)];
    spinner.style = NSProgressIndicatorStyleSpinning;
    spinner.displayedWhenStopped = NO;
    spinner.autoresizingMask = NSViewMinXMargin | NSViewMinYMargin;
    [root addSubview:spinner];
    hint = [NSTextField wrappingLabelWithString:@""];
    hint.textColor = NSColor.secondaryLabelColor;
    hint.frame = NSMakeRect(18, 377, 704, 44);
    hint.autoresizingMask = NSViewWidthSizable | NSViewMinYMargin;
    [root addSubview:hint];

    NSScrollView *scroll = [NSTextView scrollableTextView];
    scroll.frame = NSMakeRect(0, 54, 740, 323);
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    console = (NSTextView *)scroll.documentView;
    console.editable = NO;
    console.selectable = YES;
    console.richText = NO;
    console.textContainerInset = NSMakeSize(14, 12);
    console.font = [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular];
    console.backgroundColor = NSColor.textBackgroundColor;
    console.textColor = NSColor.labelColor;
    console.string = history;
    [root addSubview:scroll];

    NSTextField *note = [NSTextField labelWithString:@"The log can include the badge UID."];
    note.textColor = NSColor.secondaryLabelColor;
    note.frame = NSMakeRect(18, 16, 290, 20);
    [root addSubview:note];
    copyButton = [NSButton buttonWithTitle:@"Copy Log" target:self action:@selector(copyLog:)];
    copyButton.frame = NSMakeRect(498, 10, 116, 34);
    copyButton.autoresizingMask = NSViewMinXMargin;
    copyButton.enabled = history.length > 0;
    [root addSubview:copyButton];
    NSButton *hide = [NSButton buttonWithTitle:@"Hide" target:panel action:@selector(performClose:)];
    hide.frame = NSMakeRect(614, 10, 110, 34);
    hide.autoresizingMask = NSViewMinXMargin;
    [root addSubview:hide];
    [panel center];
    [self setStatus:status detail:detailText working:busy];
    [console scrollRangeToVisible:NSMakeRange(history.length, 0)];
    return panel;
}

- (NSString *)text {
    return history.copy;
}
- (void)clear {
    [history setString:@""];
    console.string = @"";
    copyButton.enabled = NO;
}
- (void)appendLine:(NSString *)line {
    NSString *entry = [line stringByAppendingString:@"\n"];
    [history appendString:entry];
    if (!console)
        return;
    BOOL follow = NSMaxY(console.visibleRect) >= NSHeight(console.bounds) - 2;
    [console.textStorage appendAttributedString:[[NSAttributedString alloc]
                                                    initWithString:entry
                                                        attributes:@{
                                                            NSFontAttributeName : console.font,
                                                            NSForegroundColorAttributeName : console.textColor
                                                        }]];
    copyButton.enabled = YES;
    if (follow)
        [console scrollRangeToVisible:NSMakeRange(console.string.length, 0)];
}
- (void)setStatus:(NSString *)title detail:(NSString *)detail working:(BOOL)working {
    status = [title copy];
    detailText = [detail copy];
    busy = working;
    headline.stringValue = title ?: @"";
    hint.stringValue = detail ?: @"";
    if (busy)
        [spinner startAnimation:nil];
    else
        [spinner stopAnimation:nil];
}
- (void)copyLog:(id)sender {
    NSPasteboard *pasteboard = NSPasteboard.generalPasteboard;
    [pasteboard clearContents];
    [pasteboard setString:history forType:NSPasteboardTypeString];
    copyButton.title = @"Copied";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        self->copyButton.title = @"Copy Log";
    });
}
@end
