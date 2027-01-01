#import "Programmer.h"
#import "Firmware.h"
#include <fcntl.h>
#include <unistd.h>

@interface Programmer ()
@property(copy) NSString *tool;
@property(readwrite) BOOL resetConfirmed;
@end

@implementation Programmer
+ (instancetype)installedProgrammer {
    NSArray *paths = @[ @"~/.cargo/bin/wchisp", @"/opt/homebrew/bin/wchisp", @"/usr/local/bin/wchisp" ];
    for (NSString *path in paths) {
        if ([NSFileManager.defaultManager isExecutableFileAtPath:path.stringByExpandingTildeInPath]) {
            Programmer *programmer = [self new];
            programmer.tool = path.stringByExpandingTildeInPath;
            return programmer;
        }
    }
    return nil;
}
static NSString *plainText(NSString *log) {
    // Some versions color the level even in a pipe, inserting an ANSI reset
    // between "[INFO] " and the message. Keep the exact message check.
    if ([log containsString:@"\033["])
        log = [log stringByReplacingOccurrencesOfString:@"\033\\[[0-9;]*m"
                                             withString:@""
                                                options:NSRegularExpressionSearch
                                                  range:NSMakeRange(0, log.length)];
    return log;
}
// wchisp verifies before it asks the device to reset. USB teardown may
// block after the badge has already rebooted. Never infer verification from
// process exit, elapsed time or a disappearing USB device.
static BOOL hasRecord(NSString *log, NSString *record) {
    NSString *suffix = [@"[INFO] " stringByAppendingString:record];
    for (NSString *line in
         [plainText(log) componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet])
        if ([line isEqual:record] || [line hasSuffix:suffix])
            return YES;
    return NO;
}
- (NSTimeInterval)idleLimit {
    return 90;
}
- (NSTimeInterval)resetLimit {
    return 5;
}

- (void)report:(NSString *)line {
    if (_outputHandler && line.length)
        _outputHandler(line);
}

- (NSString *)run:(NSArray<NSString *> *)args {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:_tool];
    task.arguments = [@[ @"--usb" ] arrayByAddingObjectsFromArray:args];
    BOOL flash = [args.firstObject isEqual:@"flash"];
    NSString *command = flash ? @"flash <firmware.bin>" : [args componentsJoinedByString:@" "];
    [self report:[@"$ wchisp --usb " stringByAppendingString:command]];
    NSMutableDictionary *environment = [NSProcessInfo.processInfo.environment mutableCopy];
    environment[@"NO_COLOR"] = @"1";
    task.environment = environment;
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = pipe;
    int fd = pipe.fileHandleForReading.fileDescriptor;
    if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0) {
        [self report:@"Could not open the programmer output pipe."];
        return nil;
    }
    dispatch_semaphore_t exited = dispatch_semaphore_create(0);
    task.terminationHandler = ^(NSTask *finished) {
        dispatch_semaphore_signal(exited);
    };
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) {
        [self report:error.localizedDescription];
        return nil;
    }
    BOOL done = NO, verified = NO, resetReported = NO;
    NSMutableString *output = [NSMutableString string];
    NSMutableData *pending = [NSMutableData data];
    NSProcessInfo *clock = NSProcessInfo.processInfo;
    NSTimeInterval deadline = clock.systemUptime + self.idleLimit;
    for (;;) {
        char chunk[8192];
        ssize_t n = read(fd, chunk, sizeof(chunk));
        if (n > 0) {
            if (!verified)
                deadline = clock.systemUptime + self.idleLimit;
            // A pipe read can end in the middle of a UTF-8 character or a verification record.
            ssize_t start = 0;
            for (ssize_t i = 0; i < n; ++i) {
                if (chunk[i] != '\n' && chunk[i] != '\r')
                    continue;
                [pending appendBytes:chunk + start length:i - start];
                start = i + 1;
                if (!pending.length)
                    continue;
                NSString *line = [self consumeLine:pending output:output path:flash ? args.lastObject : nil];
                if (flash && !verified && hasRecord(line, @"Verify OK")) {
                    verified = YES;
                    deadline = clock.systemUptime + self.resetLimit;
                } else if (verified && !resetReported && hasRecord(line, @"Device reset")) {
                    // Both device operations finished. Allow a short grace period for USB teardown.
                    resetReported = YES;
                    deadline = clock.systemUptime + 0.25;
                }
            }
            [pending appendBytes:chunk + start length:n - start];
        } else if (done) {
            break;
        }
        if (clock.systemUptime >= deadline && !done) {
            if (!resetReported)
                [self report:verified ? @"Firmware verified. Device reset unconfirmed."
                                      : @"Timed out waiting for programmer output."];
            if (task.running)
                [task terminate];
            if (dispatch_semaphore_wait(exited, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) &&
                task.running)
                kill(task.processIdentifier, SIGKILL);
            break;
        }
        if (!done && n <= 0)
            done = dispatch_semaphore_wait(exited, dispatch_time(DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC)) == 0;
    }
    if (pending.length)
        [self consumeLine:pending output:output path:flash ? args.lastObject : nil];
    if (done && task.terminationStatus != 0)
        [self report:[NSString stringWithFormat:@"wchisp exited with status %d.", task.terminationStatus]];
    if (!verified && (!done || task.terminationStatus != 0))
        return nil;
    return output;
}
- (NSString *)consumeLine:(NSMutableData *)bytes output:(NSMutableString *)output path:(NSString *)path {
    NSString *line = [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding]
                         ?: [[NSString alloc] initWithData:bytes encoding:NSISOLatin1StringEncoding];
    bytes.length = 0;
    line = plainText(line);
    [output appendFormat:@"%@\n", line];
    [self report:path ? [line stringByReplacingOccurrencesOfString:path withString:@"<firmware.bin>"] : line];
    return line;
}
- (NSString *)inspect:(BOOL)wait {
    NSString *probe = [self run:wait ? @[ @"--retry", @"30", @"probe" ] : @[ @"probe" ]];
    if (!SingleUSBDevice(probe))
        return nil;
    return VerifiedChipID([self run:@[ @"info" ]]);
}
- (BOOL)installImage:(NSData *)image
             chipUID:(NSString *)uid
         willProgram:(void (^)(void))willProgram
               error:(NSString **)failure {
    self.resetConfirmed = NO;
    NSString *reason = [self installationFailureForImage:image chipUID:uid willProgram:willProgram];
    if (failure)
        *failure = reason;
    return reason == nil;
}
- (NSString *)installationFailureForImage:(NSData *)image
                                  chipUID:(NSString *)uid
                              willProgram:(void (^)(void))willProgram {
    if (!uid.length || !image.length)
        return @"Missing firmware or chip ID. Nothing written.";
    NSURL *tmp = [[NSURL fileURLWithPath:NSTemporaryDirectory()]
        URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"bin"]];
    NSData *staged = StagedImage(image);
    if (!staged)
        return @"Invalid seed field. Nothing written.";
    int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL, 0600);
    if (fd < 0)
        return @"Could not stage firmware. Nothing written.";
    @try {
        ssize_t written = write(fd, staged.bytes, staged.length);
        if (close(fd) || written != (ssize_t)staged.length)
            return @"Could not stage firmware. Nothing written.";
        if (![[self inspect:YES] isEqual:uid])
            return @"Missing or different chip. Nothing written.";
        if (willProgram)
            willProgram();
        if (![self run:@[ @"config", @"reset" ]])
            return @"Chip configuration failed. No firmware flashed.";
        if (![[self inspect:NO] isEqual:uid])
            return @"Chip changed or left ISP after configuration. Firmware write stopped.";
        NSString *log = [self run:@[ @"flash", tmp.path ]];
        if (!hasRecord(log, @"Verify OK"))
            return @"Update could not be verified. Re-enter ISP and retry with a known-good image.";
        self.resetConfirmed = hasRecord(log, @"Device reset");
        return nil;
    } @finally {
        [NSFileManager.defaultManager removeItemAtURL:tmp error:nil];
    }
}
@end
