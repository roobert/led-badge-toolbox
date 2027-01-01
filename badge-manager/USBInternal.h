#import "Programmer.h"
#import "USB.h"
#import "UpdateLog.h"

@interface USBUpdater () <NSWindowDelegate>
@property(nonatomic, strong) NSTextField *file, *checksum, *target, *status;
@property(nonatomic, strong) NSTextField *imageHint, *detectHint, *reviewHint, *stateTitle;
@property(nonatomic, strong) NSArray<NSBox *> *markers;
@property(nonatomic, strong) NSProgressIndicator *spinner;
@property(nonatomic, strong) NSButton *choose, *detect, *write;
@property(nonatomic, strong) NSSwitch *showLog;
@property(nonatomic, strong) UpdateLog *updateLog;
@property(nonatomic) BOOL hasFlashLog;
@property(nonatomic, strong) NSData *image;
@property(nonatomic, copy) NSString *uid;
@property(nonatomic, strong) Programmer *programmer;
@property(nonatomic, readwrite) BOOL working, writing, verified;
- (void)loadImage:(NSURL *)url;
- (void)refresh;
- (void)install;
- (void)detectChip:(id)sender;
@end
