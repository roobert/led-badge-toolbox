#import "BadgeFrames.h"

BOOL BadgeFrameValid(NSData *frame) {
    if (frame.length != BadgeFrameBytes)
        return NO;
    const uint8_t *bytes = frame.bytes;
    for (NSUInteger i = 1; i < BadgeFrameBytes; i += 2)
        if (bytes[i] > 7)
            return NO;
    return YES;
}

NSUInteger BadgeTransferCount(NSUInteger count) {
    if (count <= 1)
        return count;
    if (count >= BadgeMaxTransferFrames)
        return BadgeMaxTransferFrames;
    return count + count % 2;
}

NSData *BadgeTransferFrames(Playlist list) {
    if (list.count != 1 && list.count != 3)
        return nil;
    NSUInteger n = list.firstObject.count, count = BadgeTransferCount(n);
    if (!count || count * list.count > BadgeMaxTransferFrames || (count == 1 && list.count > 1))
        return nil;
    NSMutableData *data = [NSMutableData dataWithCapacity:count * list.count * BadgeFrameBytes];
    for (Loop loop in list) {
        if (loop.count != n)
            return nil;
        for (NSData *frame in loop)
            if (!BadgeFrameValid(frame))
                return nil;
        // Preserve the first and last frames when resampling to an even length.
        for (NSUInteger i = 0; i < count; i++) {
            NSUInteger index = count == 1 ? 0 : (NSUInteger)llround(i * (n - 1.0) / (count - 1));
            [data appendData:loop[index]];
        }
    }
    return data;
}

NSString *PreviewHex(Playlist list) {
    NSData *frames = BadgeTransferFrames(list);
    if (!frames)
        return nil;
    const uint16_t *columns = frames.bytes;
    NSMutableString *hex = [NSMutableString stringWithCapacity:frames.length / 2 * 3];
    for (NSUInteger i = 0; i < frames.length / sizeof(uint16_t); i++)
        [hex appendFormat:@"%03x", columns[i]];
    return hex;
}

NSData *BadgeFile(Playlist list) {
    NSString *columns = PreviewHex(list);
    if (!columns)
        return nil;
    NSDictionary *art = @{@"format" : @"badge44-v1", @"slots" : @(list.count), @"columns" : columns};
    return [NSJSONSerialization dataWithJSONObject:art options:0 error:nil];
}

NSString *BadgeFileColumns(NSData *data, NSUInteger *slots) {
    if (!data.length || data.length > 3800)
        return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:NSDictionary.class] || ![obj[@"format"] isEqual:@"badge44-v1"])
        return nil;
    NSNumber *count = obj[@"slots"];
    if (![count isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)count) == CFBooleanGetTypeID() ||
        (![count isEqual:@1] && ![count isEqual:@3]))
        return nil;
    NSString *hex = obj[@"columns"];
    if (![hex isKindOfClass:NSString.class] || !hex.length ||
        hex.length > BadgeMaxTransferFrames * BadgeFrameHexLength || hex.length % BadgeFrameHexLength)
        return nil;
    NSUInteger frames = hex.length / BadgeFrameHexLength;
    if (!(frames == 1 && count.integerValue == 1) && frames % (2 * count.unsignedIntegerValue))
        return nil;
    if ([hex rangeOfString:@"[^a-f0-9]" options:NSRegularExpressionSearch].location != NSNotFound)
        return nil;
    for (NSUInteger i = 0; i < hex.length; i += 3)
        if ([hex characterAtIndex:i] > '7')
            return nil;
    if (slots)
        *slots = count.unsignedIntegerValue;
    return hex;
}
