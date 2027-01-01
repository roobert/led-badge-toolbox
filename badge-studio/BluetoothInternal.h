#import "Bluetooth.h"
#import <CoreBluetooth/CoreBluetooth.h>
@class FlippedList;

// One connection, write queue and timeout per badge. All callbacks run on the main queue.
@interface BadgeRow : NSView <CBPeripheralDelegate>
@property(nonatomic, weak) BadgeBrowser *browser;
@property(nonatomic, strong) CBPeripheral *device;
@property(nonatomic, strong) CBCharacteristic *writer, *battery;
@property(nonatomic, strong) NSString *model, *version, *charge, *advertisedName, *radioInfo;
@property(nonatomic, strong) NSData *job;
@property(nonatomic) NSUInteger position;
@property(nonatomic, strong) NSTextField *identity, *details, *status;
@property(nonatomic) BOOL accessReady;
@property(nonatomic) NSTimeInterval accessStarted;
@property(nonatomic, strong) NSButton *connect, *sendButton, *selection;
@property(nonatomic, strong) NSTimer *timeout, *accessRetry;
@property(nonatomic, strong) CBCharacteristic *accessCharacteristic;
- (void)connected;
- (void)disconnected:(NSString *)reason;
- (void)refresh;
- (void)sendPreview:(id)sender;
@end

@interface BadgeBrowser () <CBCentralManagerDelegate>
@property(nonatomic, strong) CBCentralManager *central;
@property(nonatomic, strong) NSMutableDictionary<NSUUID *, BadgeRow *> *rows;
@property(nonatomic, strong) FlippedList *list;
@property(nonatomic, strong) NSTextField *status, *previewLabel;
@property(nonatomic, strong) NSView *empty;
@property(nonatomic, strong) NSButton *scanButton, *groupButton;
- (void)selectionChanged:(id)sender;
- (void)sendSelected:(id)sender;
@property(nonatomic, strong) NSTimer *scanTimer;
@property(nonatomic) BOOL requested;
@end
