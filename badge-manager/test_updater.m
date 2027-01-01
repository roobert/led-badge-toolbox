#import "Firmware.h"
#import "USBInternal.h"
#include <assert.h>
#include <unistd.h>

@interface FakeUSB : Programmer
@property NSData *image;
@property(nonatomic) int count, resets, flashes;
@property(nonatomic, copy) NSString *reply;
@property(nonatomic, copy) NSString *flashLog;
@property(nonatomic) BOOL verify, swapAfterReset;
@end
@implementation FakeUSB
- (NSString *)run:(NSArray *)args {
    if ([args.lastObject isEqual:@"probe"])
        return [NSString stringWithFormat:@"Found %d USB device", self.count];
    if ([args.lastObject isEqual:@"info"])
        return self.reply;
    if ([args.firstObject isEqual:@"config"]) {
        self.resets++;
        if (self.swapAfterReset)
            self.reply = [self.reply stringByReplacingOccurrencesOfString:@"01-02" withString:@"FF-02"];
        return @"OK";
    }
    assert([args.firstObject isEqual:@"flash"]);
    NSData *actual = [NSData dataWithContentsOfFile:args.lastObject];
    if (NeedsProvisioning(self.image)) {
        NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:args.lastObject error:nil];
        assert(([attrs filePosixPermissions] & 077) == 0);
        assert(actual.length == self.image.length && ![actual isEqual:self.image]);
        NSData *marker = [@"BM-SC-SEED-V1!!!" dataUsingEncoding:NSASCIIStringEncoding];
        NSRange range = [self.image rangeOfData:marker options:0 range:NSMakeRange(0, self.image.length)];
        NSMutableData *restored = actual.mutableCopy;
        [restored resetBytesInRange:NSMakeRange(NSMaxRange(range), 32)];
        assert([restored isEqual:self.image]);
    } else
        assert([actual isEqual:self.image]);
    self.flashes++;
    if (self.outputHandler) {
        self.outputHandler(@"14:38:02 [INFO] Verifying...");
        self.outputHandler(self.verify ? @"14:38:02 [INFO] Verify OK" : @"Error: verify response failed");
    }
    return self.flashLog ?: (self.verify ? @"Verify OK" : nil);
}
@end

// Exercise the UI's open requests without putting a test panel on the user's screen.
@interface TestLog : UpdateLog
@property(nonatomic) NSUInteger opens;
@end
@implementation TestLog
- (void)showWindow:(id)sender {
    self.opens++;
}
@end

static void waitForIdle(USBUpdater *flow) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (flow.working && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    assert(!flow.working);
}

static void setLogSwitch(USBUpdater *flow, BOOL on) {
    flow.showLog.state = on ? NSControlStateValueOn : NSControlStateValueOff;
    [flow.showLog sendAction:flow.showLog.action to:flow.showLog.target];
}

static void testUSB(void) {
    NSData *plain = [@"legacy" dataUsingEncoding:NSASCIIStringEncoding];
    assert(!NeedsProvisioning(plain) && StagedImage(plain) == plain);
    assert(!StagedImage(nil));
    NSMutableData *template = [[@"BM-SC-SEED-V1!!!" dataUsingEncoding:NSASCIIStringEncoding] mutableCopy];
    assert(!StagedImage(template));
    [template increaseLengthBy:32];
    assert(NeedsProvisioning(template));
    NSData *one = StagedImage(template), *two = StagedImage(template);
    assert(one && two && ![one isEqual:two] && NeedsProvisioning(template));
    assert(!StagedImage(one) && one.length == template.length && !memcmp(one.bytes, template.bytes, 16));
    [template appendData:one];
    assert(!StagedImage(template));
    NSString *uid = @"01-02-03-04-05-06-07-08";
    NSString *info = [@"Chip: CH582[0x8216] (Code Flash: 448KiB, Data EEPROM: 32KiB)\nBTVER(bootloader ver): "
                      @"02.40\nChip UID: " stringByAppendingString:uid];
    assert([VerifiedChipID(info) isEqual:uid]);
    NSString *logged = [info stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n19:39:06 [INFO] "];
    assert([VerifiedChipID(logged) isEqual:uid]);
    assert(!VerifiedChipID([info stringByAppendingString:@"\nChip UID: B0-83-25-5A-04-DC-D9-B9"]));
    assert(!VerifiedChipID([info stringByReplacingOccurrencesOfString:@"02.40" withString:@"02.401"]));
    assert(!VerifiedChipID([info stringByAppendingString:@"-09"]));
    assert(!VerifiedChipID([info stringByReplacingOccurrencesOfString:@"CH582" withString:@"CH583"]));
    assert(!VerifiedChipID([info stringByReplacingOccurrencesOfString:@"02.40" withString:@"00.00"]));
    assert(SingleUSBDevice(@"19:39:06 [INFO] Found 1 USB device\r\n"));
    assert(!SingleUSBDevice(@"Found 1 USB devices"));
    assert(!SingleUSBDevice(@"Found 1 USB device\nFound 2 USB devices"));
    assert(!SingleUSBDevice(nil));
    FakeUSB *u = [FakeUSB new];
    u.reply = info;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults removeObjectForKey:@"ShowFirmwareUpdateLog"];
    USBUpdater *flow = [[USBUpdater alloc] initWithFrame:NSMakeRect(0, 0, 1210, 550)];
    TestLog *log = [TestLog new];
    flow.updateLog = log;
    assert(NSMaxX(flow.stateTitle.frame) <= NSMinX(flow.spinner.frame));
    assert(NSWidth(flow.showLog.frame) > 0 && NSMaxX(flow.showLog.frame) < NSMinX(flow.write.frame));
    assert(fabs(NSMidY(flow.showLog.frame) - NSMidY(flow.write.frame)) <= 1);
    flow.programmer = u;
    [flow refresh];
    assert(flow.choose.enabled && !flow.detect.enabled && !flow.write.enabled && flow.showLog.enabled);
    assert(flow.showLog.state == NSControlStateValueOff && [flow.write.title isEqual:@"Flash…"]);
    setLogSwitch(flow, YES);
    assert(!log.opens && [defaults boolForKey:@"ShowFirmwareUpdateLog"]);
    USBUpdater *reopened = [[USBUpdater alloc] initWithFrame:flow.frame];
    assert(reopened.showLog.state == NSControlStateValueOn);
    setLogSwitch(flow, NO);
    assert(!log.opens && ![defaults boolForKey:@"ShowFirmwareUpdateLog"]);
    [flow detectChip:nil];
    assert(!flow.working);
    u.image = [@"test payload" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"build/%@.bin", NSUUID.UUID.UUIDString]];
    assert(!KnownFirmware(u.image, url));
    NSURL *receipt = [url URLByAppendingPathExtension:@"b1144c"];
    NSString *bound = [NSString stringWithFormat:@"B1144C single 2 PB6 %@\n", FirmwareDigest(u.image)];
    assert([bound writeToURL:receipt atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(KnownFirmware(u.image, url));
    assert(!KnownFirmware([@"wrong" dataUsingEncoding:NSUTF8StringEncoding], url));
    u.count = 1;
    u.verify = YES;
    assert([u.image writeToURL:url options:NSDataWritingWithoutOverwriting error:nil]);
    [flow loadImage:url];
    assert(flow.detect.enabled && !flow.write.enabled);
    [flow detectChip:nil];
    assert(flow.working && !flow.choose.enabled && !flow.write.enabled);
    waitForIdle(flow);
    assert(flow.write.enabled && !u.flashes && !u.resets);
    [flow install];
    assert(flow.showLog.enabled && [flow.write.title isEqual:@"Flashing…"]);
    assert(flow.writing && !flow.detect.enabled && !flow.write.enabled);
    waitForIdle(flow);
    assert(!flow.writing && flow.spinner.hidden && [flow.stateTitle.stringValue isEqual:@"Update complete"]);
    assert([flow.status.stringValue containsString:@"Restart unconfirmed"]);
    assert(flow.verified && u.flashes == 1 && !flow.uid && !flow.write.enabled && flow.detect.enabled);
    assert(flow.showLog.enabled && [flow.updateLog.text containsString:@"[INFO] Verify OK"]);
    assert(!log.opens && flow.showLog.state == NSControlStateValueOff);
    setLogSwitch(flow, YES);
    assert(log.opens == 1 && flow.showLog.state == NSControlStateValueOn);
    assert([defaults boolForKey:@"ShowFirmwareUpdateLog"]);
    [flow detectChip:nil];
    assert(!flow.updateLog.text.length);
    setLogSwitch(flow, NO);
    setLogSwitch(flow, YES);
    assert(log.opens == 1);
    waitForIdle(flow);
    assert(!flow.verified && flow.write.enabled);
    setLogSwitch(flow, NO);
    setLogSwitch(flow, YES);
    assert(log.opens == 1);
    // wchisp 0.3.0 with TERM=xterm-256color resets the color after the log level.
    u.flashLog = @"14:38:02 \033[0m\033[34m[INFO] \033[0mVerify OK\r\n"
                  "14:38:02 \033[0m\033[34m[INFO] \033[0mDevice reset\n";
    [flow install];
    assert(log.opens == 2);
    [log.window performClose:nil];
    assert(flow.showLog.state == NSControlStateValueOff && ![defaults boolForKey:@"ShowFirmwareUpdateLog"]);
    waitForIdle(flow);
    assert(flow.verified && u.resetConfirmed && [flow.stateTitle.stringValue isEqual:@"Update complete"]);
    assert([flow.status.stringValue containsString:@"disconnect the USB cable"]);
    [flow detectChip:nil];
    waitForIdle(flow);
    u.verify = NO;
    u.flashLog = @"14:38:02 [INFO] \033[0mNo Verify OK reported\n14:38:02 [INFO] Device reset\n";
    [flow install];
    waitForIdle(flow);
    assert(!flow.writing && flow.spinner.hidden && !flow.verified);
    assert([flow.stateTitle.stringValue isEqual:@"Update incomplete"]);
    assert(log.opens == 2);
    setLogSwitch(flow, YES);
    assert(log.opens == 3);
    [defaults removeObjectForKey:@"ShowFirmwareUpdateLog"];
    assert([flow.updateLog.text containsString:@"verify response failed"] &&
           ![flow.updateLog.text containsString:@"Verify OK"]);
    u.flashLog = nil;
    [NSFileManager.defaultManager removeItemAtURL:receipt error:nil];
    [flow loadImage:url];
    assert(!flow.uid && !flow.write.enabled && !flow.detect.enabled);
    [NSFileManager.defaultManager removeItemAtURL:url error:nil];
    u.resets = u.flashes = 0;
    u.count = 2;
    assert(![u installImage:u.image chipUID:uid willProgram:nil error:NULL]);
    u.count = 0;
    assert(![u installImage:u.image chipUID:uid willProgram:nil error:NULL]);
    u.count = 1;
    assert(![u installImage:u.image chipUID:@"different" willProgram:nil error:NULL]);
    assert(!u.resets && !u.flashes);
    NSString *failure = nil;
    u.verify = NO;
    assert(![u installImage:u.image chipUID:uid willProgram:nil error:&failure]);
    assert([failure containsString:@"could not be verified"]);
    u.verify = YES;
    assert([u installImage:u.image chipUID:uid willProgram:nil error:&failure] && !failure);
    assert(u.resets == 2 && u.flashes == 2);
    u.swapAfterReset = YES;
    assert(![u installImage:u.image chipUID:uid willProgram:nil error:&failure]);
    assert([failure containsString:@"Firmware write stopped"]);
    assert(u.resets == 3 && u.flashes == 2);
    NSString *path = NSProcessInfo.processInfo.environment[@"SC_TEMPLATE"];
    if (path.length) {
        NSURL *firmware = [NSURL fileURLWithPath:path];
        u.image = [NSData dataWithContentsOfURL:firmware];
        assert(NeedsProvisioning(u.image) && KnownFirmware(u.image, firmware));
        u.reply = info;
        u.swapAfterReset = NO;
        assert([u installImage:u.image chipUID:uid willProgram:nil error:&failure]);
        assert([u.image isEqual:[NSData dataWithContentsOfURL:firmware]]);
        puts("Real SC1 template verified, private copy personalized and source unchanged");
    }
}

// Exercise the real child process and output pipe, including a stalled reset.
@interface Programmer (TestRunner)
- (NSString *)run:(NSArray *)args;
@end
@interface ShortProgrammer : Programmer
@end
@implementation ShortProgrammer
- (NSTimeInterval)idleLimit {
    return 2;
}
- (NSTimeInterval)resetLimit {
    return 0.15;
}
@end

static void testStalledProcess(void) {
    ShortProgrammer *p = [ShortProgrammer new];
    [p setValue:NSBundle.mainBundle.executablePath forKey:@"tool"];
    NSMutableArray *lines = [NSMutableArray array];
    p.outputHandler = ^(NSString *line) {
        [lines addObject:line];
    };
    NSString *log = [p run:@[ @"flash", @"normal" ]];
    assert([log containsString:@"Device reset"]);
    assert([lines.firstObject isEqual:@"$ wchisp --usb flash <firmware.bin>"]);
    assert([lines[1] isEqual:@"Reading <firmware.bin> · ready"]);
    assert([lines[2] isEqual:@"12:34:56 [INFO] Verify OK"]);
    assert([lines.lastObject isEqual:@"12:34:56 [INFO] Device reset"] && lines.count == 4);
    [lines removeAllObjects];
    NSTimeInterval start = NSProcessInfo.processInfo.systemUptime;
    log = [p run:@[ @"flash", @"reset-hang" ]];
    assert([log containsString:@"Verify OK"] && [log containsString:@"Device reset"]);
    assert([lines.lastObject isEqual:@"12:34:56 [INFO] Device reset"]);
    assert(NSProcessInfo.processInfo.systemUptime - start < 3);
    [lines removeAllObjects];
    start = NSProcessInfo.processInfo.systemUptime;
    log = [p run:@[ @"flash", @"hang" ]];
    assert([log containsString:@"Verify OK"] && ![log containsString:@"Device reset"]);
    assert(NSProcessInfo.processInfo.systemUptime - start < 3);
    assert([lines[2] containsString:@"Verify OK"] && [lines.lastObject containsString:@"reset unconfirmed"]);
    [lines removeAllObjects];
    assert((![p run:@[ @"flash", @"unverified" ]]));
    assert([lines[1] isEqual:@"No Verify OK reported"] && [lines.lastObject containsString:@"Timed out"]);
    [lines removeAllObjects];
    assert((![p run:@[ @"flash", @"failed.bin" ]]));
    assert([lines[1] isEqual:@"Error: verify response failed"] &&
           [lines.lastObject containsString:@"status 1"]);
    puts("Normal reset, stalled USB teardown, unconfirmed reset and unverified timeout passed");
}

static void testLogWindow(void) {
    UpdateLog *log = [UpdateLog new];
    [log setStatus:@"Verifying firmware" detail:@"Keep USB connected." working:YES];
    [log appendLine:@"Start"];
    NSPanel *panel = log.window;
    assert(!panel.appearance);
    NSScrollView *scroll = nil;
    for (NSView *view in panel.contentView.subviews)
        if ([view isKindOfClass:NSScrollView.class])
            scroll = (NSScrollView *)view;
    NSTextView *console = (NSTextView *)scroll.documentView;
    assert(console.selectable && !console.editable && [console.string isEqual:@"Start\n"]);
    [panel close];
    [log appendLine:@"[INFO] Verify OK"];
    [log setStatus:@"Update complete" detail:@"Firmware verified." working:NO];
    assert(panel == log.window && [console.string isEqual:log.text]);
    [log clear];
    [log appendLine:@"New detection"];
    assert([console.string isEqual:@"New detection\n"]);
    puts("Log window, hidden output and clearing between badges passed");
}

int main(int argc, char **argv) {
    if (argc == 4 && !strcmp(argv[1], "--usb") && !strcmp(argv[2], "flash")) {
        assert(getenv("NO_COLOR") && !strcmp(getenv("NO_COLOR"), "1"));
        if (!strcmp(argv[3], "unverified")) {
            fprintf(stderr, "No Verify OK reported\n12:34:56 [INFO] Device reset\n");
            sleep(6);
            return 1;
        }
        if (!strcmp(argv[3], "failed.bin")) {
            fprintf(stderr, "Error: verify response failed");
            return 1;
        }
        fprintf(stdout, "Reading %s \xc2", argv[3]);
        fflush(stdout);
        usleep(80000);
        fprintf(stderr, "\xb7 ready\r\n12:34:56 \033[0m\033[34m[INFO] \033[0mVerify ");
        usleep(80000);
        fprintf(stderr, "OK\n");
        if (!strcmp(argv[3], "hang"))
            sleep(6);
        if (!strcmp(argv[3], "reset-hang"))
            fprintf(stderr, "12:34:56 [INFO] Now reset device and skip any communication errors\n");
        fprintf(stderr, "12:34:56 [INFO] Device reset\n");
        if (!strcmp(argv[3], "reset-hang"))
            sleep(6);
        return 0;
    }
    @autoreleasepool {
        testStalledProcess();
        [NSApplication sharedApplication];
        testLogWindow();
        testUSB();
        puts("Updater checks passed with simulated wchisp");
    }
}
