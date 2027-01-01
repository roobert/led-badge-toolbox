#import "SimulatorReply.h"

@implementation SimulatorReply
- (instancetype)initWithLine:(NSString *)line {
    if (!(self = [super init]) || !line.length || line.length > 4096)
        return nil;
    static NSRegularExpression *format;
    static NSString *const modes[] = {
        [SimulatorMenu] = @"Menu", [SimulatorDisplay] = @"Display", [SimulatorPairing] = @"Pairing",
        [SimulatorClock] = @"Clock", [SimulatorGame] = @"Game", [SimulatorShuttingDown] = @"Shutting down",
        [SimulatorOff] = @"Off", [SimulatorBootloader] = @"Bootloader", [SimulatorRestarting] = @"Restarting"
    };
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // State, upload result, security setting, peak heap, errors, 44 LED columns,
        // followed by optional packet diagnostics from the test harness.
        format = [NSRegularExpression
            regularExpressionWithPattern:
                @"^[0-9] -?[0-9]+ 0*[01] [0-9]+ [0-9]+ (?:[0-7][a-f0-9]{2}){44}(?: [a-f0-9]+)?$"
                                 options:0
                                   error:nil];
    });
    NSString *clean = [line stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet];
    if (![format firstMatchInString:clean options:0 range:NSMakeRange(0, clean.length)])
        return nil;
    NSArray<NSString *> *parts = [clean componentsSeparatedByString:@" "];
    _mode = parts[0].integerValue;
    if ((NSUInteger)_mode >= sizeof modes / sizeof modes[0])
        return nil;
    _modeName = modes[_mode];
    _result = parts[1].integerValue;
    _requiresPairing = parts[2].integerValue != 0;
    _stats = [NSString stringWithFormat:@"Peak heap  %@ / 896 B    •    Errors  %@", parts[3], parts[4]];
    _columns = parts[5];
    return self;
}
@end
