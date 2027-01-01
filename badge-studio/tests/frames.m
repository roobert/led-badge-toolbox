#import "../Studio.h"
#include <assert.h>

@interface Editor (FrameTests)
- (void)change:(id)sender;
- (BOOL)load:(NSURL *)url;
- (void)copyLoop:(id)sender;
- (void)drawAction:(NSButton *)button;
- (void)pickFrame:(NSButton *)button;
@end

static void checkControls(NSView *view) {
    for (NSView *a in view.subviews) {
        if (a.hidden)
            continue;
        assert(NSContainsRect(view.bounds, a.frame));
        for (NSView *b in view.subviews) {
            if (a == b || b.hidden)
                continue;
            assert(!NSIntersectsRect(a.frame, b.frame));
        }
    }
}

static void testLayout(void) {
    Editor *editor = [[Editor alloc] initWithFrame:NSMakeRect(0, 0, 800, 550)];
    NSSegmentedControl *mode = [editor valueForKey:@"mode"];
    NSSegmentedControl *orientation = [editor valueForKey:@"orientation"];
    NSPopUpButton *gallery = [editor valueForKey:@"gallery"], *scroll = [editor valueForKey:@"scroll"];
    NSView *tools = [editor valueForKey:@"tools"];
    for (int turn = 0; turn < 3; turn++) {
        orientation.selectedSegment = turn;
        [editor change:orientation];
        for (int i = 0; i < 3; i++) {
            mode.selectedSegment = i;
            [editor change:mode];
            NSPopUpButton *picker = i == 0 ? gallery : i == 1 ? scroll : nil;
            for (int j = 0; j < MAX(1, picker.numberOfItems); j++) {
                [picker selectItemAtIndex:j];
                if (picker)
                    [editor change:picker];
                checkControls(editor);
                checkControls(tools);
                if (i == 2)
                    checkControls([editor valueForKey:@"strip"]);
            }
        }
    }
    puts("Studio layout bounds and spacing passed");
}

int main(void) {
    @autoreleasepool {
        testLayout();
        Editor *editor = [[Editor alloc] initWithFrame:NSMakeRect(0, 0, 800, 550)];
        NSPopUpButton *gallery = [editor valueForKey:@"gallery"];
        NSTextField *word = [editor valueForKey:@"word"];
        NSTimer *timer = [editor valueForKey:@"timer"];
        assert([gallery.titleOfSelectedItem isEqual:@"Dissolve"] && !word.hidden &&
               [word.stringValue isEqual:@"40C3"]);
        assert([[editor valueForKey:@"playing"] boolValue] && timer.timeInterval == 0.125);
        NSData *upload = BluetoothBytes(editor.snapshot);
        assert(upload.length > 8 && ((const uint8_t *)upload.bytes)[8] == 0x75);
        puts("Dissolve startup text, 8 fps playback and maximum BLE animation speed passed");
        NSSegmentedControl *orientation = [editor valueForKey:@"orientation"];
        assert(orientation.segmentCount == 3 && orientation.selectedSegment == 0);
        NSView *tools = [editor valueForKey:@"tools"];
        NSView *strip = [editor valueForKey:@"strip"];
        NSView *edge = [editor valueForKey:@"copyButton"];
        NSView *timeline = [editor valueForKey:@"timeline"];
        for (int i = 1; i <= 12; i++) {
            orientation.selectedSegment = i % 3;
            [editor change:orientation];
            CGFloat width = i % 3 ? 630 : 734;
            assert(NSWidth(tools.frame) == width && NSWidth(strip.frame) == width);
            assert(NSMaxX(edge.frame) >= width - 1 && NSMaxX(edge.frame) <= width + 1);
            assert(NSWidth(timeline.frame) == width - 370);
            if (i % 3 == 0)
                assert(NSMinX(tools.frame) == 33 && NSMaxX(tools.frame) == 767);
            assert([[editor valueForKey:@"turn"] intValue] == (i % 3 == 1 ? -1 : i % 3 == 2 ? 1 : 0));
        }
        for (int i = 0; i < 11; i++)
            [editor shortcut:@"→"];
        Loop source = editor.snapshot.firstObject;
        assert(source.count > 14);
        [editor copyLoop:nil];
        assert([editor.snapshot.firstObject isEqual:source]);
        assert([[editor valueForKey:@"tick"] intValue] == 11);
        NSArray *thumbs = [editor valueForKey:@"thumbnails"];
        NSButton *item = thumbs[2];
        assert(item.tag == 9);
        [editor pickFrame:item];
        NSArray *controls = [editor valueForKey:@"drawButtons"];
        [editor drawAction:controls[5]];
        [editor shortcut:@"→"];
        [editor drawAction:controls[5]];
        Loop edited = editor.snapshot.firstObject;
        assert(edited.count == source.count);
        for (NSUInteger i = 0; i < source.count; i++)
            assert([edited[i] isEqual:source[i]] == (i != 9 && i != 10));
        [editor shortcut:@"undo"];
        [editor shortcut:@"undo"];
        assert([editor.snapshot.firstObject isEqual:source]);
        [editor pickFrame:[editor valueForKey:@"nextPage"]];
        assert([[editor valueForKey:@"tick"] intValue] == 16);
        [editor shortcut:@"←"];
        assert([[editor valueForKey:@"tick"] intValue] == 15);
        editor.review = ^BOOL(Playlist frames, NSString *name) {
            return YES;
        };
        assert([editor toggleUSBReview]);
        assert(!orientation.enabled);
        [editor shortcut:@"→"];
        assert([editor toggleUSBReview]);
        assert(orientation.enabled && [[editor valueForKey:@"tick"] intValue] == 15);
        assert(![[editor valueForKey:@"playing"] boolValue]);
        assert(![editor load:[NSURL fileURLWithPath:@"Gallery.json"]]);
        assert([editor.snapshot.firstObject isEqual:source]);
        assert([editor load:[NSURL fileURLWithPath:@"tests/fixtures/moin.gif"]]);
        checkControls(tools);
        puts("Frame selection, paging, independent edits and undo passed");
    }
}
