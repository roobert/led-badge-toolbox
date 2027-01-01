#import "BadgeCore.h"
#import "badge.h"
NSData *BadgeStreamPacket(NSData *frame) {
    if (!BadgeFrameValid(frame))
        return nil;
    uint8_t bytes[1 + BadgeFrameBytes] = {3};
    memcpy(bytes + 1, frame.bytes, BadgeFrameBytes);
    return [NSData dataWithBytes:bytes length:sizeof bytes];
}
int BadgeIndex(int x, int y, int turn) {
    return turn < 0 ? x * 44 + 43 - y : turn > 0 ? (10 - x) * 44 + y : y * 44 + x;
}
#if TARGET_OS_OSX
void BadgeDraw(NSRect r, NSData *frame, int turn, NSColor *light) {
    if (!BadgeFrameValid(frame))
        return;
    int w = turn ? 11 : 44, h = 484 / w;
    CGFloat pitch = r.size.width / w;
    const Column *cols = frame.bytes;
    NSBezierPath *on = [NSBezierPath bezierPath], *off = [NSBezierPath bezierPath];
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            int i = BadgeIndex(x, y, turn);
            NSRect cell = NSMakeRect(r.origin.x + x * pitch, r.origin.y + y * pitch, pitch, pitch);
            BOOL lit = cols[i % 44] & (1 << (i / 44)) ? YES : NO;
            [(lit ? on : off) appendBezierPathWithOvalInRect:NSInsetRect(cell, .12 * pitch, .12 * pitch)];
        }
    [[NSColor colorWithWhite:.16 alpha:1] setFill];
    [off fill];
    [light setFill];
    [on fill];
}
#endif
// Legacy BLE packs adjacent 44-column frames continuously within each slot.
// A fresh immutable buffer lets each badge finish even if the editor changes.
NSData *BluetoothBytes(Playlist list) {
    NSData *frames = BadgeTransferFrames(list);
    if (!frames)
        return nil;
    NSUInteger columns = frames.length / (sizeof(uint16_t) * list.count);
    NSUInteger chunks = (columns + 7) / 8;
    NSUInteger size = 64 + 11 * chunks * list.count;
    NSMutableData *data = [NSMutableData dataWithLength:(size + 15) / 16 * 16];
    uint8_t *bytes = data.mutableBytes;
    memcpy(bytes, "wang", 4);
    const uint16_t *src = frames.bytes;
    for (NSUInteger slot = 0; slot < list.count; slot++) {
        bytes[8 + slot] = columns == 44 ? 0x44 : 0x75;
        bytes[17 + slot * 2] = chunks;
        for (NSUInteger x = 0; x < columns; x++) {
            uint16_t bits = *src++;
            for (int y = 0; y < 11; y++)
                if (bits & (1 << y))
                    bytes[64 + (slot * chunks + x / 8) * 11 + y] |= 128 >> (x % 8);
        }
    }
    return [data copy];
}

NSUInteger WriteReports(NSData *bytes, uint64_t expected, uint64_t connected,
                        BOOL (^writeReport)(const uint8_t *, NSUInteger)) {
    if (!expected || expected != connected || bytes.length % 64)
        return 0;
    NSUInteger done = 0;
    while (done < bytes.length / 64 && writeReport((const uint8_t *)bytes.bytes + 64 * done, done))
        done++;
    return done;
}

NSData *StockBytes(Playlist list, NSDate *date) {
    NSUInteger n = list.firstObject.count, total = n * list.count;
    if (!n || total > 42 || list.count > 8)
        return nil;
    NSMutableData *report = [NSMutableData dataWithLength:64 + 64 * ((total * 66 + 63) / 64)];
    uint8_t *b = report.mutableBytes;
    memcpy(b, "wang", 4);
    memset(b + 8, 0x55, 8);
    if (n > 1)
        memset(b + 8, 0x75, list.count); // Maximum speed for populated animation slots.
    NSDateComponents *c = [[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian]
        components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour |
                   NSCalendarUnitMinute | NSCalendarUnitSecond
          fromDate:date];
    b[38] = c.year % 100;
    b[39] = c.month;
    b[40] = c.day;
    b[41] = c.hour;
    b[42] = c.minute;
    b[43] = c.second;
    int slot = 0, offset = 64;
    for (Loop frames in list) {
        if (frames.count != n)
            return nil;
        b[17 + 2 * slot++] = 6 * n;
        for (NSData *frame in frames) {
            if (!BadgeFrameValid(frame))
                return nil;
            const uint16_t *cols = frame.bytes;
            for (int x = 0; x < 44; x++)
                for (int y = 0; y < 11; y++)
                    if (cols[x] & (1 << y))
                        b[offset + x / 8 * 11 + y] |= 128 >> (x % 8);
            offset += 66;
        }
    }
    return report;
}
