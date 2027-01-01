#import "Firmware.h"
#import "USBInternal.h"
#import "core/BadgeWindow.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const ShowUpdateLogKey = @"ShowFirmwareUpdateLog";

@implementation USBUpdater
- (NSTextField *)line:(NSString *)text
                    x:(CGFloat)x
                  top:(CGFloat)y
                width:(CGFloat)w
               height:(CGFloat)h
                 size:(CGFloat)size {
    NSTextField *l = [NSTextField wrappingLabelWithString:text];
    l.frame = NSMakeRect(x, NSHeight(self.bounds) - y - h, w, h);
    l.font = [NSFont systemFontOfSize:size weight:size > 14 ? NSFontWeightSemibold : NSFontWeightRegular];
    l.textColor = size > 14 ? NSColor.labelColor : NSColor.secondaryLabelColor;
    [self addSubview:l];
    return l;
}
- (void)divider:(CGFloat)y x:(CGFloat)x width:(CGFloat)width {
    NSBox *line = [NSBox new];
    line.boxType = NSBoxSeparator;
    line.frame = NSMakeRect(x, NSHeight(self.bounds) - y, width, 1);
    [self addSubview:line];
}
- (NSButton *)action:(NSString *)title top:(CGFloat)y selector:(SEL)action {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    b.frame = NSMakeRect(565, NSHeight(self.bounds) - y - 36, 204, 36);
    [self addSubview:b];
    return b;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    [self line:@"B1144C   ·   USB-C   ·   Single boot" x:537 top:27 width:230 height:24 size:13].alignment =
        NSTextAlignmentRight;
    [self line:@"Connect one two-button, 44 × 11 badge with a USB data cable. Disconnect other ISP devices."
             x:33
           top:72
         width:734
        height:42
          size:14];
    NSArray *titles = @[ @"Choose firmware", @"Detect the badge", @"Flash firmware" ];
    NSMutableArray *markers = [NSMutableArray array];
    for (int i = 0; i < 3; i++) {
        CGFloat top = 137 + i * 137;
        [self divider:top - 23 x:33 width:734];
        NSBox *circle =
            [[NSBox alloc] initWithFrame:NSMakeRect(33, NSHeight(self.bounds) - top - 28, 32, 32)];
        circle.boxType = NSBoxCustom;
        circle.titlePosition = NSNoTitle;
        circle.borderWidth = 0;
        circle.cornerRadius = 16;
        circle.contentViewMargins = NSMakeSize(0, 5);
        NSTextField *marker = [NSTextField labelWithString:@""];
        marker.alignment = NSTextAlignmentCenter;
        marker.font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
        circle.contentView = marker;
        [self addSubview:circle];
        [markers addObject:circle];
        [self line:titles[i] x:82 top:top width:(i == 2 ? 295 : 456) height:30 size:19];
    }
    _markers = markers;
    _choose = [self action:@"Choose .bin file…" top:131 selector:@selector(chooseImage:)];
    _detect = [self action:@"Detect badge" top:268 selector:@selector(detectChip:)];
    _write = [self action:@"Flash…" top:405 selector:@selector(review:)];
    _showLog = [NSSwitch new];
    _showLog.target = self;
    _showLog.action = @selector(toggleLog:);
    _showLog.accessibilityLabel = @"Show Log";
    _showLog.toolTip = @"Open the log when you confirm Flash, or show the current or last flash log.";
    _showLog.state = [NSUserDefaults.standardUserDefaults boolForKey:ShowUpdateLogKey]
                         ? NSControlStateValueOn
                         : NSControlStateValueOff;
    [_showLog sizeToFit];
    [_showLog setFrameOrigin:NSMakePoint(541 - NSWidth(_showLog.frame),
                                         NSMidY(_write.frame) - NSHeight(_showLog.frame) / 2)];
    [self line:@"Show Log" x:NSMinX(_showLog.frame) - 12 - 108 top:413 width:108 height:22 size:14]
        .alignment = NSTextAlignmentRight;
    [self addSubview:_showLog];
    _imageHint = [self line:@"Select a trusted single-boot .bin file built for the B1144C."
                          x:82
                        top:172
                      width:670
                     height:69
                       size:14];
    _detectHint = [self line:@"" x:82 top:309 width:670 height:76 size:14];
    _reviewHint = [self line:@"Check the firmware and chip ID before confirming. Updating resets chip "
                             @"configuration and replaces the firmware."
                           x:82
                         top:446
                       width:670
                      height:79
                        size:14];

    [self line:@"Update summary" x:825 top:22 width:360 height:32 size:21];
    [self line:@"Firmware" x:825 top:82 width:360 height:24 size:16];
    _file = [self line:@"No file selected" x:825 top:111 width:360 height:57 size:14];
    _file.lineBreakMode = NSLineBreakByTruncatingMiddle;
    _file.maximumNumberOfLines = 2;
    [self line:@"SHA-256" x:825 top:176 width:360 height:23 size:13];
    _checksum = [self line:@"—" x:825 top:200 width:360 height:48 size:13];
    _checksum.font = [NSFont monospacedSystemFontOfSize:13 weight:NSFontWeightRegular];
    _checksum.selectable = YES;
    [self divider:260 x:825 width:360];
    [self line:@"USB badge" x:825 top:286 width:360 height:24 size:16];
    _target = [self line:@"Not detected" x:825 top:316 width:360 height:60 size:14];
    _target.selectable = YES;
    [self divider:389 x:825 width:360];
    _stateTitle = [self line:@"" x:825 top:416 width:326 height:28 size:17];
    _updateLog = [UpdateLog new];
    _status = [self line:@"" x:825 top:450 width:360 height:85 size:14];
    _spinner = [[NSProgressIndicator alloc] initWithFrame:NSMakeRect(1158, 114, 20, 20)];
    _spinner.style = NSProgressIndicatorStyleSpinning;
    _spinner.displayedWhenStopped = NO;
    [self addSubview:_spinner];
    _programmer = [Programmer installedProgrammer];
    [self refresh];
    return self;
}
- (void)refresh {
    _choose.enabled = !_working;
    _detect.enabled = _programmer && _image && !_working;
    _write.enabled = _detect.enabled && _uid;
    _choose.title = _image ? @"Change file…" : @"Choose .bin file…";
    _detect.title = _working && !_writing ? @"Detecting…" : _uid ? @"Detect again" : @"Detect badge";
    _write.title = _writing ? @"Flashing…" : @"Flash…";
    NSUInteger step = _verified ? 3 : !_image ? 0 : !_uid ? 1 : 2;
    NSArray *buttons = @[ _choose, _detect, _write ];
    for (NSUInteger i = 0; i < 3; i++) {
        NSButton *button = buttons[i];
        button.bezelColor = i == step && button.enabled ? NSColor.controlAccentColor : nil;
        NSBox *circle = _markers[i];
        NSTextField *marker = (NSTextField *)circle.contentView;
        marker.stringValue = i < step ? @"✓" : [NSString stringWithFormat:@"%lu", (unsigned long)i + 1];
        marker.textColor = i <= step ? NSColor.alternateSelectedControlTextColor : NSColor.labelColor;
        circle.fillColor = i < step    ? NSColor.systemGreenColor
                           : i == step ? NSColor.controlAccentColor
                                       : NSColor.quaternaryLabelColor;
    }
    _spinner.hidden = !_working;
    if (_working)
        [_spinner startAnimation:nil];
    else
        [_spinner stopAnimation:nil];
    _detectHint.stringValue =
        _uid ? @"CH582 detected. Confirm the badge has two buttons and a 44 × 11 display. The chip ID alone "
               @"cannot confirm the wiring."
        : _working ? @"Hold KEY2 for 3 seconds now. Release when one pixel lights up. Detection is read-only."
                   : @"Click Detect badge, then hold KEY2 for 3 seconds. Release when one pixel lights up. "
                     @"Manager waits up to 30 seconds.";
    _reviewHint.stringValue = _writing ? @"Keep the USB cable connected until verification finishes."
                                       : @"Check the firmware and chip ID before confirming. Updating resets "
                                         @"chip configuration and replaces the firmware.";
    _stateTitle.textColor = NSColor.labelColor;
    if (_verified) {
        _detect.title = @"Detect another badge";
        _detectHint.stringValue = @"To update another badge, disconnect this one and connect the next badge. "
                                  @"Click Detect another badge, then hold KEY2 until one pixel lights up.";
        _reviewHint.stringValue = @"Firmware verified. Check that the badge restarts.";
        _stateTitle.stringValue = @"Update complete";
        _stateTitle.textColor = BadgeStatusTextColor(NSColor.systemGreenColor);
        _status.stringValue = _programmer.resetConfirmed
                                  ? @"Firmware verified. You can disconnect the USB cable."
                                  : @"Firmware verified. Restart unconfirmed. If the badge is still showing "
                                    @"one pixel, power it off and back on.";
    } else if (!_programmer) {
        _stateTitle.stringValue = @"USB programmer missing";
        _status.stringValue = @"Install wchisp and reopen Badge Manager to detect the badge.";
        _stateTitle.textColor = BadgeStatusTextColor(NSColor.systemOrangeColor);
    } else if (_writing) {
        _stateTitle.stringValue = @"Updating firmware";
        _status.stringValue =
            @"Rechecking chip ID. If the pixel disappeared, hold KEY2 again within 30 seconds.";
    } else if (_working) {
        _stateTitle.stringValue = @"Waiting for ISP mode";
        _status.stringValue = @"Hold KEY2 now. Release at one pixel.";
    } else if (_uid) {
        _stateTitle.stringValue = @"Ready to flash";
        _status.stringValue = @"Review the details before confirming. Nothing has been written yet.";
    } else if (_image) {
        _stateTitle.stringValue = @"Ready to detect";
        _status.stringValue = @"Click Detect badge to start the USB check.";
    } else {
        _stateTitle.stringValue = @"Waiting for firmware";
        _status.stringValue = @"Choose a .bin file to begin.";
    }
}
- (void)loadImage:(NSURL *)url {
    NSNumber *size = nil;
    [url getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
    NSData *data =
        size && size.unsignedLongLongValue <= FirmwareMaxBytes ? [NSData dataWithContentsOfURL:url] : nil;
    NSString *name = KnownFirmware(data, url);
    _image = name ? data : nil;
    _verified = NO;
    _uid = nil;
    _target.stringValue = @"Not detected";
    _file.toolTip = url.path;
    _file.stringValue = name ? [NSString stringWithFormat:@"%@   ·   %lu bytes\n%@", name,
                                                          (unsigned long)data.length, url.lastPathComponent]
                             : url.lastPathComponent;
    NSString *digest = name ? FirmwareDigest(data) : nil;
    _checksum.stringValue = name ? [NSString stringWithFormat:@"%@\n%@", [digest substringToIndex:32],
                                                              [digest substringFromIndex:32]]
                                 : @"—";
    _imageHint.stringValue = name ? @"The file matches a known build or a local B1144C checksum. Continue "
                                    @"only if you trust its source."
                                  : @"Unrecognized firmware. Choose a known B1144C build or a local .bin "
                                    @"with its matching .b1144c checksum file.";
    _imageHint.textColor =
        name ? NSColor.secondaryLabelColor : BadgeStatusTextColor(NSColor.systemOrangeColor);
    [self refresh];
    if (!name && _programmer) {
        _stateTitle.stringValue = @"File rejected";
        _stateTitle.textColor = BadgeStatusTextColor(NSColor.systemOrangeColor);
        _status.stringValue = @"Select a supported firmware file to continue.";
    }
}
- (void)chooseImage:(id)sender {
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    picker.allowedContentTypes = @[ [UTType typeWithFilenameExtension:@"bin"] ?: UTTypeData ];
    [picker beginSheetModalForWindow:self.window
                   completionHandler:^(NSModalResponse result) {
                       if (result == NSModalResponseOK)
                           [self loadImage:picker.URL];
                   }];
}
- (void)showUpdateLog {
    _updateLog.window.delegate = self;
    [_updateLog showWindow:nil];
}
- (void)toggleLog:(NSSwitch *)sender {
    BOOL enabled = sender.state == NSControlStateValueOn;
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:ShowUpdateLogKey];
    if (!_hasFlashLog)
        return;
    if (enabled)
        [self showUpdateLog];
    else
        [_updateLog.window orderOut:nil];
}
- (BOOL)windowShouldClose:(NSWindow *)sender {
    [NSUserDefaults.standardUserDefaults setBool:NO forKey:ShowUpdateLogKey];
    _showLog.state = NSControlStateValueOff;
    return YES;
}
- (void)syncLogStatus {
    [_updateLog setStatus:_stateTitle.stringValue detail:_status.stringValue working:_working];
}
- (void)receiveLine:(NSString *)line {
    [_updateLog appendLine:line];
    if (!_writing)
        return;
    NSString *stage = nil;
    if ([line hasSuffix:@"[INFO] Erasing..."])
        stage = @"Erasing flash";
    else if ([line hasSuffix:@"[INFO] Writing to code flash..."])
        stage = @"Writing firmware";
    else if ([line hasSuffix:@"[INFO] Verifying..."])
        stage = @"Verifying firmware";
    else if ([line hasSuffix:@"[INFO] Verify OK"])
        stage = @"Restarting badge";
    if (stage) {
        _stateTitle.stringValue = stage;
        _status.stringValue = @"Keep the USB cable connected until the update finishes.";
        [self syncLogStatus];
    }
}
- (void)detectChip:(id)sender {
    if (!_detect.enabled)
        return;
    _working = YES;
    _verified = NO;
    _uid = nil;
    [self refresh];
    _target.stringValue = @"Listening for 30 seconds…";
    if (_hasFlashLog && _showLog.state == NSControlStateValueOn)
        [_updateLog.window orderOut:nil];
    _hasFlashLog = NO;
    [_updateLog clear];
    [self syncLogStatus];
    __weak USBUpdater *weakSelf = self;
    _programmer.outputHandler = ^(NSString *line) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf receiveLine:line];
        });
    };

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *uid = [self.programmer inspect:YES];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.uid = uid;
            self.working = NO;
            self.target.stringValue =
                uid ? [NSString stringWithFormat:@"CH582  ·  448 KiB  ·  ISP 02.40\nUID  %@", uid]
                    : @"No verified chip";
            [self refresh];
            if (!uid) {
                self.stateTitle.stringValue = @"Detection failed";
                self.stateTitle.textColor = BadgeStatusTextColor(NSColor.systemOrangeColor);
                self.status.stringValue =
                    @"Check the data cable and retry with one CH582 in ISP mode, bootloader 02.40.";
            }
            [self syncLogStatus];
        });
    });
}
- (void)review:(id)sender {
    if (!_write.enabled)
        return;
    NSData *reviewedImage = _image;
    NSString *reviewedUID = _uid;
    NSAlert *alert = [NSAlert new];
    alert.messageText = @"Flash firmware to this badge?";
    alert.informativeText = [NSString
        stringWithFormat:
            @"%@\n\nCH582  ·  %@\nSHA-256\n%@\n\nOnly proceed with one B1144C two-key badge connected. This "
            @"resets chip configuration and overwrites code flash. Recovery is not guaranteed. If the pixel "
            @"disappeared, hold KEY2 again after confirming. Keep USB connected until verification finishes.",
            _file.stringValue, _uid, _checksum.stringValue];
    if (NeedsProvisioning(reviewedImage))
        alert.informativeText = [alert.informativeText
            stringByAppendingString:
                @"\n\nThe checksum identifies the template. Manager adds a unique random seed to the "
                @"temporary copy before USB programming. The programmer verifies that copy."];
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:@"Flash Firmware"];
    [alert beginSheetModalForWindow:self.window
                  completionHandler:^(NSModalResponse response) {
                      if (response == NSAlertSecondButtonReturn && self.image == reviewedImage &&
                          [self.uid isEqual:reviewedUID])
                          [self install];
                  }];
}
- (void)install {
    if (!_uid || !_image || !_programmer || _working)
        return;
    _working = YES;
    NSData *image = _image;
    NSString *uid = _uid;
    Programmer *programmer = _programmer;
    _writing = YES;
    _hasFlashLog = YES;
    [self refresh];
    [self syncLogStatus];
    if (_showLog.state == NSControlStateValueOn)
        [self showUpdateLog];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *failure = nil;
        void (^willProgram)(void) = ^{
            dispatch_async(dispatch_get_main_queue(), ^{
                self.status.stringValue = @"Updating and verifying firmware. Leave the badge connected.";
                [self syncLogStatus];
            });
        };
        BOOL verified = [programmer installImage:image chipUID:uid willProgram:willProgram error:&failure];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.uid = nil;
            self.working = NO;
            self.writing = NO;
            self.verified = verified;
            [self refresh];
            if (!self.verified) {
                self.target.stringValue = @"Detect again before another update.";
                self.stateTitle.stringValue = @"Update incomplete";
                self.stateTitle.textColor = BadgeStatusTextColor(NSColor.systemOrangeColor);
                self.status.stringValue = failure;
            }
            [self syncLogStatus];
        });
    });
}
@end
