#import "Import.h"
#import "SimulatorReply.h"
#include <assert.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *bits = [@"" stringByPaddingToLength:132 withString:@"7ff" startingAtIndex:0];
        NSString *line = [@"1 -4 1 800 0 " stringByAppendingString:bits];
        SimulatorReply *reply = [[SimulatorReply alloc] initWithLine:line];
        assert(reply.mode == SimulatorDisplay && reply.requiresPairing && reply.result == -4 && [reply.modeName isEqual:@"Display"] &&
               [reply.columns isEqual:bits]);
        NSString *off = [NSString stringWithFormat:@"6 0 0 0 0 %@ ab01\r\n", bits];
        reply = [[SimulatorReply alloc] initWithLine:off];
        assert(reply.mode == SimulatorOff && [reply.modeName isEqual:@"Off"] && !reply.requiresPairing);
        for (NSString *bad in @[
                 [@"1 -4 2 800 0 " stringByAppendingString:bits], @"", @"1 0 0",
                 [@"9 0 0 800 0 " stringByAppendingString:bits],
                 [line stringByReplacingOccurrencesOfString:@"7ff" withString:@"800"]
             ])
            assert(![[SimulatorReply alloc] initWithLine:bad]);
        NSInteger mode = 0;
        NSURL *url = [NSURL fileURLWithPath:@"build/test.badge"];
        for (int slots = 1; slots <= 3; slots += 2) {
            NSString *hex = [@"" stringByPaddingToLength:132 * 8 * slots withString:@"001" startingAtIndex:0];
            NSData *data = [NSJSONSerialization dataWithJSONObject:@{
                @"format" : @"badge44-v1",
                @"slots" : @(slots),
                @"columns" : hex
            }
                                                           options:0
                                                             error:nil];
            assert([data writeToURL:url atomically:YES]);
            assert([ImportBadge(url, &mode) isEqual:hex] && mode == (slots == 3 ? 10 : 9));
            NSString *invalid = [hex stringByReplacingCharactersInRange:NSMakeRange(0, 1) withString:@"8"];
            data = [NSJSONSerialization dataWithJSONObject:@{
                @"format" : @"badge44-v1",
                @"slots" : @(slots),
                @"columns" : invalid
            }
                                                   options:0
                                                     error:nil];
            assert([data writeToURL:url atomically:YES]);
            assert(!ImportBadge(url, &mode));
        }
        assert(ImportBadge([NSURL fileURLWithPath:@"moin.gif"], &mode).length == 28 * 132 && mode == 9);
        for (int i = 1; i < argc; i++) {
            NSString *hex = ImportBadge([NSURL fileURLWithPath:@(argv[i])], &mode);
            assert(hex.length);
            printf("500 0 %ld -1 %s\n", (long)mode, hex.UTF8String);
        }
        fprintf(stderr, "Image, single-slot, three-slot and malformed import checks passed\n");
    }
}
