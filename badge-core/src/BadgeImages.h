#import <Foundation/Foundation.h>
// Each sample has 484 signed brightness values. Transparent pixels use -1.
NSArray<NSData *> *LoadSamples(NSURL *url, BOOL *portrait);
