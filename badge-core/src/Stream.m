#import "Stream.h"
#import "BadgeCore.h"

typedef NS_ENUM(int, Command) { Idle, Enter, Bitmap, Leave };
@implementation BadgeStream {
    Command waiting;
    BOOL accepted, answered, stopping;
    uint8_t result;
    NSData *latest, *last;
    NSString *failure;
}
- (void)send:(Command)command data:(NSData *)bytes {
    waiting = command;
    accepted = answered = NO;
    _write(bytes);
}
- (BOOL)awaiting {
    return waiting != Idle;
}
- (void)start {
    if (_busy)
        return;
    _busy = YES;
    stopping = NO;
    failure = nil;
    _delivered = 0;
    [self send:Enter data:[NSData dataWithBytes:"\x02\x00" length:2]];
}
- (void)offer:(NSData *)frame {
    if (!_busy || stopping || !frame)
        return;
    latest = BadgeStreamPacket(frame);
    [self pump];
}
- (void)pump {
    if (waiting != Idle || !_active)
        return;
    if (stopping) {
        [self send:Leave data:[NSData dataWithBytes:"\x02\x01" length:2]];
    } else if (latest && ![latest isEqual:last]) {
        last = latest;
        latest = nil;
        [self send:Bitmap data:last];
    }
}
- (void)stop {
    stopping = YES;
    latest = nil;
    [self pump];
}
- (void)ack {
    accepted = YES;
    [self advance];
}
- (void)result:(uint8_t)status {
    answered = YES;
    result = status;
    [self advance];
}
- (void)advance {
    if (!accepted || !answered || waiting == Idle)
        return;
    Command sent = waiting;
    waiting = Idle;
    if (result)
        failure = @"Command rejected by firmware";
    if (sent == Leave || (sent == Enter && result)) {
        _busy = _active = NO;
        latest = last = nil;
        _finished(failure);
        return;
    }
    if (sent == Enter)
        _active = YES;
    if (sent == Bitmap && !result)
        _delivered++;
    if (result)
        stopping = YES;
    [self pump];
}
@end
