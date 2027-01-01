#import "Studio.h"
#import "core/BadgeWindow.h"
#import <IOKit/hid/IOHIDManager.h>

static NSArray *devices(void) {
    IOHIDManagerRef mgr = IOHIDManagerCreate(NULL, 0);
    if (!mgr)
        return @[];
    NSDictionary *filter = @{
        @kIOHIDVendorIDKey : @0x0416,
        @kIOHIDProductIDKey : @0x5020,
        @kIOHIDPrimaryUsagePageKey : @0xff00,
        @kIOHIDPrimaryUsageKey : @1,
        @kIOHIDProductKey : @"CH583"
    };
    IOHIDManagerSetDeviceMatching(mgr, (__bridge CFDictionaryRef)filter);
    NSSet *found = CFBridgingRelease(IOHIDManagerCopyDevices(mgr));
    NSMutableArray *result = [NSMutableArray array];
    for (id obj in found) {
        IOHIDDeviceRef dev = (__bridge IOHIDDeviceRef)obj;
        NSNumber *size = (__bridge id)IOHIDDeviceGetProperty(dev, CFSTR(kIOHIDMaxOutputReportSizeKey));
        NSArray *elements = CFBridgingRelease(IOHIDDeviceCopyMatchingElements(dev, NULL, 0));
        if (size.intValue != 64)
            continue;
        for (id element in elements) {
            IOHIDElementRef el = (__bridge IOHIDElementRef)element;
            if (IOHIDElementGetType(el) == kIOHIDElementTypeOutput && !IOHIDElementGetReportID(el)) {
                [result addObject:obj];
                break;
            }
        }
    }
    CFRelease(mgr);
    return result;
}

// New IOHIDManager instances may wrap the same USB device in different objects.
static uint64_t registryID(id device) {
    uint64_t value = 0;
    io_service_t service = IOHIDDeviceGetService((__bridge IOHIDDeviceRef)device);
    if (!service || IORegistryEntryGetRegistryEntryID(service, &value) != KERN_SUCCESS)
        return 0;
    return value;
}

@implementation Stock {
    NSTextField *summary, *status;
    NSButton *choose, *upload;
    Playlist job;
    id device;
    uint64_t detected;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    NSTextField *title = [NSTextField labelWithString:@"Stock USB"];
    title.font = [NSFont boldSystemFontOfSize:21];
    title.frame = NSMakeRect(18, 501, 374, 32);
    summary = [NSTextField wrappingLabelWithString:@"Choose Stock USB in the editor to stage a loop."];
    summary.frame = NSMakeRect(18, 433, 374, 58);
    choose = [NSButton buttonWithTitle:@"Detect CH583" target:self action:@selector(detect:)];
    choose.frame = NSMakeRect(18, 325, 374, 36);
    choose.enabled = NO;
    status = [NSTextField wrappingLabelWithString:@"Connect one stock badge using a USB data cable."];
    status.frame = NSMakeRect(18, 209, 374, 95);
    NSTextField *warning =
        [NSTextField wrappingLabelWithString:@"Upload replaces all saved messages. Firmware stays intact."];
    warning.frame = NSMakeRect(18, 62, 374, 50);
    warning.textColor = BadgeStatusTextColor(NSColor.systemOrangeColor);
    upload = [NSButton buttonWithTitle:@"Upload messages" target:self action:@selector(send:)];
    upload.frame = NSMakeRect(174, 15, 218, 36);
    upload.enabled = NO;
    upload.bezelColor = NSColor.controlAccentColor;
    NSTextField *instructions = [NSTextField
        wrappingLabelWithString:
            @"Connect one stock CH583 badge with a USB data cable. Detection only checks the connection."];
    instructions.frame = NSMakeRect(18, 368, 374, 54);
    instructions.textColor = NSColor.secondaryLabelColor;
    for (NSView *v in @[ title, summary, instructions, choose, status, warning, upload ])
        [self addSubview:v];
    return self;
}
- (void)stage:(Playlist)list name:(NSString *)name {
    if (_sending)
        return;
    device = nil;
    upload.enabled = NO;
    job = list;
    choose.enabled = StockBytes(job, NSDate.date) != nil;
    summary.stringValue = list ? name : @"Choose Stock USB in the editor to stage a loop.";
    status.stringValue = !list ? @"Connect one stock badge using a USB data cable."
                               : @"Review the frames on the left, then choose Detect CH583.";
}
- (void)detect:(id)sender {
    NSArray *matches = devices();
    device = matches.count == 1 ? matches.firstObject : nil;
    detected = device ? registryID(device) : 0;
    upload.enabled = detected != 0;
    status.stringValue =
        detected ? @"CH583 connected. Nothing sent." : @"Expected exactly one compatible CH583.";
}
- (void)send:(id)sender {
    NSData *bytes = StockBytes(job, NSDate.date);
    if (!device || !bytes || _sending)
        return;
    NSArray *matches = devices();
    if (matches.count != 1 || !detected || registryID(matches.firstObject) != detected) {
        status.stringValue = @"Device changed. Detect again.";
        upload.enabled = NO;
        return;
    }
    device = matches.firstObject;
    _sending = YES;
    upload.enabled = choose.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        IOHIDDeviceRef d = (__bridge IOHIDDeviceRef)self->device;
        NSUInteger done = 0, total = bytes.length / 64;
        if (IOHIDDeviceOpen(d, 0) == kIOReturnSuccess) {
            done = WriteReports(bytes, self->detected, registryID(self->device),
                                ^BOOL(const uint8_t *report, NSUInteger index) {
                                    if (index)
                                        [NSThread sleepForTimeInterval:.08];
                                    if (IOHIDDeviceSetReport(d, kIOHIDReportTypeOutput, 0, report, 64))
                                        return NO;
                                    NSString *s = [NSString
                                        stringWithFormat:@"Sent %lu of %lu reports", index + 1, total];
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        self->status.stringValue = s;
                                    });
                                    return YES;
                                });
            IOHIDDeviceClose(d, 0);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            self->_sending = NO;
            self->device = nil;
            self->choose.enabled = YES;
            self->status.stringValue =
                done == total
                    ? @"Sent. Check playback on the badge."
                    : [NSString
                          stringWithFormat:@"Stopped after %lu reports. Check the badge before retrying.",
                                           done];
        });
    });
}
@end
