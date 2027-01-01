#import "Devices.h"
#import "NameSession.h"

@interface Candidate : NSObject
@property CBPeripheral *device;
@property NSString *name;
@property NSNumber *signal;
@end
@implementation Candidate
@end

@interface Devices () <CBCentralManagerDelegate, NSTableViewDataSource, NSTableViewDelegate,
                       NSTextFieldDelegate> {
    CBCentralManager *central;
    NSMutableArray<Candidate *> *rows;
    NSTableView *table;
    NSTextField *status, *nameField, *identity, *hint, *counter;
    NSButton *scan, *connect, *save;
    NSTextField *securityHint;
    NSTimer *scanTimer, *connectTimer;
    BOOL requested;
    NameSession *session;
    NSUUID *pendingID;
    NSString *pendingName;
}
@end

@implementation Devices
- (NSTextField *)label:(NSString *)title frame:(NSRect)frame size:(CGFloat)size {
    NSTextField *field = [NSTextField wrappingLabelWithString:title];
    field.frame = frame;
    field.font = size >= 16 ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    if (size < 16)
        field.textColor = NSColor.secondaryLabelColor;
    [self addSubview:field];
    return field;
}
- (NSButton *)button:(NSString *)title frame:(NSRect)frame action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:title target:self action:action];
    button.frame = frame;
    [self addSubview:button];
    return button;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    rows = [NSMutableArray array];
    [self label:@"Nearby badges" frame:NSMakeRect(33, 432, 470, 30) size:20];
    scan = [self button:@"Scan for badges" frame:NSMakeRect(581, 429, 186, 36) action:@selector(scan:)];
    hint = [self
        label:
            @"Scan here to find badges. Disconnect Studio or Live first. A connected badge stops advertising."
        frame:NSMakeRect(33, 382, 734, 40)
         size:14];
    [self label:@"Bluetooth name" frame:NSMakeRect(41, 348, 405, 22) size:13];
    [self label:@"Short ID" frame:NSMakeRect(478, 348, 120, 22) size:13];
    [self label:@"Signal" frame:NSMakeRect(629, 348, 120, 22) size:13];
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(33, 173, 734, 171)];
    scroll.hasVerticalScroller = YES;
    table = [NSTableView new];
    table.style = NSTableViewStylePlain;
    table.headerView = nil;
    scroll.borderType = NSBezelBorder;
    for (NSString *title in @[ @"Bluetooth name", @"Short ID", @"Signal" ]) {
        NSTableColumn *column = [[NSTableColumn alloc] initWithIdentifier:title];
        column.title = title;
        column.width = table.tableColumns.count ? 134 : 420;
        column.editable = NO;
        [table addTableColumn:column];
    }
    table.columnAutoresizingStyle = NSTableViewNoColumnAutoresizing;
    table.rowHeight = 26;
    table.usesAlternatingRowBackgroundColors = YES;
    table.dataSource = self;
    table.delegate = self;
    scroll.documentView = table;
    [self addSubview:scroll];
    [self label:@"Security" frame:NSMakeRect(33, 127, 734, 28) size:17];
    securityHint = [self label:@"" frame:NSMakeRect(33, 25, 734, 95) size:14];
    [self label:@"Bluetooth badge" frame:NSMakeRect(825, 492, 360, 34) size:21];
    identity = [self label:@"Select a badge to connect." frame:NSMakeRect(825, 419, 360, 60) size:14];
    connect = [self button:@"Connect" frame:NSMakeRect(823, 380, 364, 36) action:@selector(connect:)];

    [self label:@"Public Bluetooth name" frame:NSMakeRect(825, 294, 360, 29) size:17];
    nameField = [NSTextField textFieldWithString:@""];
    nameField.delegate = self;
    nameField.frame = NSMakeRect(825, 260, 360, 30);
    nameField.placeholderString = @"New Bluetooth name";
    [nameField setAccessibilityLabel:@"Public Bluetooth name"];
    [self addSubview:nameField];
    counter = [self label:@"" frame:NSMakeRect(825, 229, 360, 24) size:13];
    [self
        label:
            @"Saving stores all current settings and restarts the badge. Nearby devices can see the new name."
        frame:NSMakeRect(825, 166, 360, 56)
         size:14];
    save = [self button:@"Review name change…" frame:NSMakeRect(823, 127, 364, 36) action:@selector(review:)];
    save.bezelColor = NSColor.controlAccentColor;
    status = [self label:@"Connect to check firmware support." frame:NSMakeRect(825, 20, 360, 85) size:14];
    [self refresh];
    return self;
}
- (NSInteger)numberOfRowsInTableView:(NSTableView *)view {
    return rows.count;
}
- (id)tableView:(NSTableView *)view objectValueForTableColumn:(NSTableColumn *)col row:(NSInteger)index {
    Candidate *row = rows[index];
    if ([col.identifier isEqual:@"Signal"])
        return row.signal.intValue == 127 ? @"—" : [row.signal.stringValue stringByAppendingFormat:@" dBm"];
    if ([col.identifier isEqual:@"Short ID"])
        return [row.device.identifier.UUIDString substringToIndex:6];
    return row.name;
}
- (Candidate *)selected {
    NSInteger index = table.selectedRow;
    return index >= 0 && index < (NSInteger)rows.count ? rows[index] : nil;
}
- (void)tableViewSelectionDidChange:(NSNotification *)note {
    [self showSelection];
}
- (void)showSelection {
    Candidate *row = self.selected;
    identity.stringValue =
        row ? [NSString stringWithFormat:@"%@\n%@", row.name, row.device.identifier.UUIDString]
            : @"Select a badge to connect.";
    nameField.stringValue = row.name ?: @"";
    if (!pendingID)
        status.stringValue = @"Connect to check firmware support.";
    [self refresh];
}
- (BOOL)writing {
    return session.renamePhase != RenameIdle;
}
- (void)controlTextDidChange:(NSNotification *)note {
    [self refresh];
}
- (void)refreshSecurity {
    BadgeSecurity current = session ? session.securityMode : BadgeSecurityUnknown;
    if (current == BadgeSecurityPaired)
        securityHint.stringValue = @"Paired with this Mac. To remove trusted devices, choose BLUETOOTH → "
                                   @"FORGET ALL on the badge.";
    else if (current == BadgeSecurityDisabled)
        securityHint.stringValue =
            @"Anyone nearby can control this badge. To require pairing, disconnect, open "
            @"BLUETOOTH and hold SECURITY. Then hold PAIR NEW.";
    else
        securityHint.stringValue = @"If the badge requires pairing, select BLUETOOTH → PAIR NEW on the badge "
                                   @"before connecting. Enter the displayed passkey in macOS.";
}
- (void)refresh {
    scan.enabled = !session;
    scan.title = requested ? @"Stop scan" : @"Scan for badges";
    table.enabled = !session;
    connect.enabled = !self.writing && (session || self.selected);
    connect.title = session ? @"Disconnect" : @"Connect";
    [self refreshSecurity];
    BOOL ready = session.canRename;
    nameField.enabled = ready;
    NSString *name = ready ? [session validatedName:nameField.stringValue] : nil;
    save.enabled = name && ![name isEqual:self.selected.name];
    if (!ready) {
        counter.stringValue = @"Up to 20 UTF-8 bytes";
        return;
    }
    NSString *normalized = [NameSession normalizedName:nameField.stringValue];
    NSUInteger bytes = [normalized lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    counter.stringValue = [NSString stringWithFormat:@"%lu / %lu UTF-8 bytes%@", (unsigned long)bytes,
                                                     (unsigned long)session.nameLimit,
                                                     name ? @"" : @"   ·   Enter a valid name"];
}
- (void)endScan {
    requested = NO;
    [scanTimer invalidate];
    if (central.isScanning)
        [central stopScan];
    hint.stringValue =
        rows.count ? @"Select a badge, then click Connect."
                   : @"No badges advertising. Check Bluetooth on the badge and disconnect any active client.";
    if (pendingID && !session)
        status.stringValue = [NSString
            stringWithFormat:@"“%@” not confirmed on %@. Turn the badge off and on, then scan again.",
                             pendingName, [pendingID.UUIDString substringToIndex:6]];
    [self refresh];
}
- (void)scan:(id)sender {
    if (session)
        return;
    if (requested) {
        [self endScan];
        return;
    }
    [table deselectAll:nil];
    [rows removeAllObjects];
    [table reloadData];
    requested = YES;
    hint.stringValue = @"Waiting for Bluetooth…";
    if (pendingID)
        status.stringValue = [NSString stringWithFormat:@"Looking for “%@” on badge %@…", pendingName,
                                                        [pendingID.UUIDString substringToIndex:6]];
    [self refresh];
    if (!central)
        central = [[CBCentralManager alloc] initWithDelegate:self queue:nil];
    else
        [self centralManagerDidUpdateState:central];
}
- (void)centralManagerDidUpdateState:(CBCentralManager *)manager {
    if (manager.state != CBManagerStatePoweredOn) {
        if (manager.state == CBManagerStateUnknown || manager.state == CBManagerStateResetting)
            return;
        [self stop];
        hint.stringValue = @"Check Bluetooth power and Badge Manager’s Bluetooth permission.";
        return;
    }
    if (!requested || manager.isScanning)
        return;
    hint.stringValue = @"Scanning for Bluetooth badges for 15 seconds…";
    [manager scanForPeripheralsWithServices:BadgeScanServices()
                                    options:@{CBCentralManagerScanOptionAllowDuplicatesKey : @YES}];
    [scanTimer invalidate];
    scanTimer = [NSTimer scheduledTimerWithTimeInterval:15
                                                 target:self
                                               selector:@selector(scanExpired:)
                                               userInfo:nil
                                                repeats:NO];
}
- (void)scanExpired:(NSTimer *)timer {
    [self endScan];
}
- (void)centralManager:(CBCentralManager *)manager
    didDiscoverPeripheral:(CBPeripheral *)p
        advertisementData:(NSDictionary *)ad
                     RSSI:(NSNumber *)rssi {
    if (!requested)
        return;
    NSUInteger index = [rows indexOfObjectPassingTest:^BOOL(Candidate *item, NSUInteger idx, BOOL *stop) {
        return [item.device.identifier isEqual:p.identifier];
    }];
    BOOL added = index == NSNotFound;
    Candidate *row = added ? [Candidate new] : rows[index];
    NSString *name = BadgeName(p, ad, row.name);
    BOOL renamed = ![name isEqual:row.name];
    row.device = p;
    row.name = name;
    row.signal = rssi;
    if (added) {
        [rows addObject:row];
        hint.stringValue = [NSString
            stringWithFormat:
                @"%lu nearby · Select a badge and click Connect. Complete pairing in macOS if prompted.",
                (unsigned long)rows.count];
        [table reloadData];
    } else {
        [table reloadDataForRowIndexes:[NSIndexSet indexSetWithIndex:index]
                         columnIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 3)]];
        if (renamed && self.selected == row)
            [self showSelection];
    }
    [self verifyCandidate:row advertisement:ad];
}
- (void)verifyCandidate:(Candidate *)row advertisement:(NSDictionary *)ad {
    // A cached peripheral name is not proof of what the badge is advertising.
    if ([pendingID isEqual:row.device.identifier]) {
        NSString *advertised = CleanBluetoothName(ad[CBAdvertisementDataLocalNameKey]);
        if ([advertised isEqual:pendingName]) {
            [table selectRowIndexes:[NSIndexSet indexSetWithIndex:[rows indexOfObjectIdenticalTo:row]]
                byExtendingSelection:NO];
            [table scrollRowToVisible:table.selectedRow];
            status.stringValue = [NSString stringWithFormat:@"Verified “%@” on badge %@.", pendingName,
                                                            [pendingID.UUIDString substringToIndex:6]];
            pendingID = nil;
            pendingName = nil;
            [self endScan];
        } else if (advertised) {
            status.stringValue =
                [NSString stringWithFormat:@"Still seeing “%@”. Waiting for “%@”…", advertised, pendingName];
        }
    }
}
- (void)stop {
    [self endScan];
    [connectTimer invalidate];
    if (session) {
        CBPeripheral *p = session.device;
        [session stop];
        session = nil;
        if (p.state != CBPeripheralStateDisconnected)
            [central cancelPeripheralConnection:p];
        status.stringValue = @"Disconnected.";
    }
    [self refresh];
}
- (void)connect:(id)sender {
    if (self.writing)
        return;
    if (session) {
        [self stop];
        return;
    }
    CBPeripheral *p = self.selected.device;
    if (!p || p.state != CBPeripheralStateDisconnected || central.state != CBManagerStatePoweredOn) {
        status.stringValue = @"Badge unavailable. Scan again.";
        return;
    }
    [self endScan];
    pendingID = nil;
    pendingName = nil;
    __weak Devices *weak = self;
    session = [[NameSession alloc] initWithDevice:p
                                          changed:^(NSString *message, BOOL finished) {
                                              [weak update:message finished:finished];
                                          }];
    [self update:@"Connecting…" finished:NO];
    connectTimer = [NSTimer scheduledTimerWithTimeInterval:12
                                                   repeats:NO
                                                     block:^(NSTimer *timer) {
                                                         [weak update:@"Connection timed out." finished:YES];
                                                     }];
    [central connectPeripheral:p options:nil];
}
- (void)update:(NSString *)message finished:(BOOL)finished {
    if (finished) {
        NSString *saved = session.savedName;
        NSUUID *identifier = session.device.identifier;
        [self stop];
        if (saved) {
            pendingID = identifier;
            pendingName = saved;
            [self scan:nil];
            return;
        }
    }
    status.stringValue = message;
    [self refresh];
}
- (void)centralManager:(CBCentralManager *)manager didConnectPeripheral:(CBPeripheral *)p {
    if (p != session.device) {
        [manager cancelPeripheralConnection:p];
        return;
    }
    [connectTimer invalidate];
    status.stringValue = @"Checking badge model and firmware…";
    [session inspect];
}
- (void)centralManager:(CBCentralManager *)manager
    didFailToConnectPeripheral:(CBPeripheral *)p
                         error:(NSError *)error {
    if (p == session.device)
        [self update:@"Could not connect. Try scanning again." finished:YES];
}
- (void)centralManager:(CBCentralManager *)manager
    didDisconnectPeripheral:(CBPeripheral *)p
                      error:(NSError *)error {
    if (p == session.device)
        [session disconnected];
}
- (void)review:(id)sender {
    NameSession *target = session;
    NSString *name = [target validatedName:nameField.stringValue];
    if (!target.canRename || !name || [name isEqual:self.selected.name])
        return;
    NSAlert *alert = [NSAlert new];
    alert.messageText = [NSString stringWithFormat:@"Rename “%@” to “%@”?", self.selected.name, name];
    alert.informativeText =
        [NSString stringWithFormat:@"%@\n\nThis saves the public name and current configuration to badge "
                                   @"flash. Manager will restart the badge and scan for its new name.",
                                   target.device.identifier.UUIDString];
    [alert addButtonWithTitle:@"Cancel"];
    [alert addButtonWithTitle:@"Save and restart"];
    [alert beginSheetModalForWindow:self.window
                  completionHandler:^(NSModalResponse result) {
                      if (result == NSAlertSecondButtonReturn && self->session == target && target.canRename)
                          [target beginRename:name];
                  }];
}
@end
