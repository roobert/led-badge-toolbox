#import "Sources.h"
#import "core/badge.h"
#import <ifaddrs.h>
#import <mach/mach.h>
#import <net/if.h>
#import <net/if_dl.h>

int rotation;

NSString *const SourceClock = @"Clock";
NSString *const SourceCountdown = @"Countdown";
NSString *const SourceStopwatch = @"Stopwatch";
NSString *const SourceLiveText = @"Live text";
NSString *const SourceCPU = @"CPU";
NSString *const SourceMemory = @"Memory";
NSString *const SourceNetwork = @"Network";
NSString *const SourceCycle = @"Cycle";

static NSString *duration(double seconds) {
    int s = MAX(0, (int)seconds);
    return [NSString stringWithFormat:@"%02d:%02d", s / 60, s % 60];
}

// Keep the rest of a line readable when a single glyph is unavailable.
static NSString *displayText(NSString *value) {
    NSString *text = value.uppercaseString;
    if ([text canBeConvertedToEncoding:NSASCIIStringEncoding] &&
        [text rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound)
        return text;
    text = [text stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:NSLocale.currentLocale];
    return [text stringByReplacingOccurrencesOfString:@"[^ -~]"
                                          withString:@"?"
                                             options:NSRegularExpressionSearch
                                               range:NSMakeRange(0, text.length)];
}

// Prefer a word boundary near the middle. Preserve explicit line breaks.
static NSArray<NSString *> *textRows(NSString *value, BOOL two) {
    NSString *s = displayText(value);
    if (!two)
        return @[ [s stringByReplacingOccurrencesOfString:@"|" withString:@" "] ];
    NSRange separator = [s rangeOfString:@"|"];
    if (separator.location != NSNotFound) {
        NSString *bottom = [s substringFromIndex:NSMaxRange(separator)];
        return @[
            [s substringToIndex:separator.location], [bottom stringByReplacingOccurrencesOfString:@"|"
                                                                                       withString:@" "]
        ];
    }
    s = [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    const char *chars = [s cStringUsingEncoding:NSASCIIStringEncoding];
    if (!chars)
        return @[ s ];
    // small_width includes a trailing column of spacing.
    const int limit = WIDTH + 1;
    int width = small_width(chars, (int)s.length);
    int split = 0, skip = 0, best = INT_MAX, left = 0;
    for (int i = 0; i < (int)s.length - 1; i++) {
        left += small_width(chars + i, 1);
        BOOL space = chars[i + 1] == ' ';
        if (!space && width <= limit)
            continue;
        int right = width - left - (space ? 4 : 0);
        int score = MAX(0, MAX(left, right) - limit) * 4 + abs(left - right) + (space ? 0 : 24);
        if (score < best) {
            best = score;
            split = i + 1;
            skip = space;
        }
    }
    if (!split)
        return @[ s ];
    return @[ [s substringToIndex:split], [s substringFromIndex:split + skip] ];
}

static NSData *renderText(NSString *string, TextLayout style, double t) {
    Column pixels[WIDTH] = {0};
    NSArray<NSString *> *lines = textRows(string, style == TextLayoutTwoLines);
    BOOL two = lines.count == 2;
    for (NSUInteger row = 0; row < lines.count; row++) {
        NSString *s = lines[row];
        if (!s.length)
            continue;
        const char *chars = [s cStringUsingEncoding:NSASCIIStringEncoding] ?: "?";
        int n = (int)strlen(chars);
        BOOL small = style != TextLayoutStandard;
        int w = (small ? small_width(chars, n) : 6 * n) - 1;
        BOOL wide = !(two && w > WIDTH && 4 * n - 1 <= WIDTH);
        if (!wide)
            w = 4 * n - 1;
        int x = (WIDTH - w) / 2;
        if (w > WIDTH)
            x = -((int64_t)(t * 10) % (w + 8));
        for (int i = 0; i < (w > WIDTH ? 2 : 1); i++, x += w + 8) {
            if (small)
                small_at(pixels, x, two ? row * 6 : 3, chars, n, wide);
            else
                text(pixels, x, 2, chars);
        }
    }
    return [NSData dataWithBytes:pixels length:sizeof pixels];
}
// Narrow separators keep six 5x7 digits stationary on all 44 columns.
NSData *ClockFrame(NSString *value) {
    Column pixels[WIDTH] = {0};
    int x = 1;
    for (NSUInteger i = 0; i < value.length; i++) {
        char c = [value characterAtIndex:i];
        if (c == ':') {
            pixel(pixels, x, 4);
            pixel(pixels, x, 7);
            x += 3;
        } else {
            char digit[] = {c, 0};
            text(pixels, x, 2, digit);
            x += 6;
        }
    }
    return [NSData dataWithBytes:pixels length:sizeof pixels];
}
@implementation Sources {
    NSDateFormatter *clock, *date;
    host_cpu_load_info_data_t previous;
    uint64_t previousBytes;
    double measured;
    NSString *cpu, *memory, *network;
    NSArray<NSString *> *cycle;
}
- (instancetype)init {
    if (!(self = [super init]))
        return nil;
    _nearby = [Nearby new];
    _names = @[
        SourceClock, Coordinates, StrongWiFi, StrongBLE, SourceCountdown, SourceStopwatch, SourceLiveText,
        SourceCPU, SourceMemory, SourceNetwork, SourceCycle
    ];
    cycle = @[ SourceClock, SourceLiveText, SourceCPU, SourceMemory, SourceNetwork ];
    _current = _names.firstObject;
    _message = @"HELLO";
    clock = [NSDateFormatter new];
    clock.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    clock.dateFormat = @"HH:mm:ss";
    date = clock.copy;
    date.dateFormat = @"EEE dd MMM";
    cpu = memory = network = @"...";
    [self measure];
    return self;
}
- (void)measure {
    double now = NSProcessInfo.processInfo.systemUptime;
    host_t host = mach_host_self();
    host_cpu_load_info_data_t info;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    if (host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count) == KERN_SUCCESS) {
        uint64_t total = 0;
        for (int i = 0; i < CPU_STATE_MAX; i++)
            total += (unsigned)(info.cpu_ticks[i] - previous.cpu_ticks[i]);
        unsigned idle = info.cpu_ticks[CPU_STATE_IDLE] - previous.cpu_ticks[CPU_STATE_IDLE];
        if (total && measured)
            cpu = [NSString stringWithFormat:@"CPU|%.0f%%", 100.0 * (total - idle) / total];
        previous = info;
    }
    vm_statistics64_data_t vm;
    count = HOST_VM_INFO64_COUNT;
    if (host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count) == KERN_SUCCESS) {
        double used = (double)vm.active_count + vm.wire_count + vm.compressor_page_count;
        memory = [NSString stringWithFormat:@"RAM|%.0f%%", 100.0 * used * vm_page_size /
                                                               NSProcessInfo.processInfo.physicalMemory];
    }
    mach_port_deallocate(mach_task_self(), host);
    struct ifaddrs *list;
    if (!getifaddrs(&list)) {
        uint64_t bytes = 0;
        for (struct ifaddrs *a = list; a; a = a->ifa_next) {
            if (!a->ifa_data || !a->ifa_addr || a->ifa_addr->sa_family != AF_LINK ||
                !(a->ifa_flags & IFF_UP) || (a->ifa_flags & IFF_LOOPBACK))
                continue;
            struct if_data *d = a->ifa_data;
            bytes += (uint64_t)d->ifi_ibytes + d->ifi_obytes;
        }
        freeifaddrs(list);
        if (measured && now > measured && bytes >= previousBytes)
            network = [NSString
                stringWithFormat:@"NET|%.0f KB/S", (bytes - previousBytes) / (now - measured) / 1024];
        previousBytes = bytes;
    }
    measured = now;
}
- (NSData *)frame:(NSString *)source time:(double)t {
    if ([source isEqual:SourceCycle])
        source = cycle[(NSUInteger)(t / 5) % cycle.count];
    NSString *value = @"WAITING";
    if ([source isEqual:SourceClock]) {
        NSDate *now = NSDate.date;
        value = [clock stringFromDate:now];
        if (_layoutIndex == TextLayoutTwoLines)
            value = [value stringByAppendingFormat:@"|%@", [date stringFromDate:now]];
        if (_layoutIndex == TextLayoutStandard)
            return ClockFrame(value);
    } else if (IsNearby(source)) {
        value = _nearby.values[source] ?: @"WAITING";
        if ([source isEqual:Coordinates])
            return renderText(value, TextLayoutTwoLines, t);
        if ([source isEqual:StrongWiFi] || [source isEqual:StrongBLE]) {
            value = [value stringByReplacingOccurrencesOfString:@"|" withString:@" "];
            NSNumber *signal = _nearby.signals[source];
            if (_layoutIndex == TextLayoutTwoLines && signal)
                value = [value stringByAppendingFormat:@"|%@ DBM", signal];
        }
    } else if ([source isEqual:SourceLiveText]) {
        value = _message;
    } else if ([source isEqual:SourceCountdown] || [source isEqual:SourceStopwatch]) {
        double elapsed = _stopwatch ? t - _stopwatch : 0;
        value = duration([source isEqual:SourceCountdown] ? ceil(_countdown - t) : elapsed);
        if (_layoutIndex == TextLayoutTwoLines)
            value = [NSString stringWithFormat:@"%@|%@", source, value];
    } else if ([source isEqual:SourceCPU]) {
        value = cpu;
    } else if ([source isEqual:SourceMemory]) {
        value = memory;
    } else if ([source isEqual:SourceNetwork]) {
        value = network;
    }
    return renderText(value, _layoutIndex, t);
}
@end
