#import "platform.h"

bool preview, readOnly;
NSWindow *settings;
static uint64_t model;
static NSStatusItem *item;
static NSMenu *menu;
static NSMenuItem *stateLine, *deviceLine, *toggleItem, *detailLine;
static bool directClick, quitting, riskAtExit;
static NSString *mockStatus;

void sendEventToBlood(uint32_t action, uint32_t value) {
    if (!quitting) mk_event(model, action, value);
}

static NSString *prefName(uint32_t i) { return i == 5 ? @"FollowPointer" : i == 4 ? @"GhostStrip" : i == 3 ? @"HideDeviceName" : i == 2 ? @"ShowNotch" : i ? @"DirectClick" : @"ShowText"; }
uint64_t mk_clock(void) {
    return (uint64_t)(NSDate.date.timeIntervalSince1970 * 1000);
}
bool mk_pref(uint32_t i) {
    NSNumber *saved = preview ? nil : [NSUserDefaults.standardUserDefaults objectForKey:prefName(i)];
    return saved ? saved.boolValue : i == 0 || i == 2;
}
void mk_save(uint32_t i, bool value) {
    if (!preview && !readOnly) [NSUserDefaults.standardUserDefaults setBool:value forKey:prefName(i)];
}
void mk_open(uint32_t page) {
    NSString *link = page == 30 ? @"x-apple.systempreferences:com.apple.Sound-Settings.extension?input"
                                : @"x-apple.systempreferences:com.apple.Keyboard-Settings.extension";
    if (!preview && ![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:link]]) NSBeep();
}

void mk_status(SLICE(name), SLICE(icon), SLICE(title), SLICE(detail), SLICE(action), bool text, bool direct, bool risk) {
    riskAtExit = risk;
    if (preview) { mockStatus = STR(title); return; }
    NSString *deviceName = STR(name), *status = STR(title);
    NSImage *image = [NSImage imageWithSystemSymbolName:STR(icon) accessibilityDescription:status];
    image.template = YES;
    item.button.image = image;
    item.button.imagePosition = text || !image ? NSImageLeading : NSImageOnly;
    item.button.title = text || !image ? [@" " stringByAppendingString:status] : @"";
    item.button.toolTip = [NSString stringWithFormat:@"%@ · %@\n%@", status, deviceName, STR(detail)];
    [item.button setAccessibilityLabel:item.button.toolTip];
    stateLine.title = status;
    deviceLine.title = [@"Default input · " stringByAppendingString:deviceName];
    detailLine.title = STR(detail);
    toggleItem.enabled = !readOnly && actionLen > 0;
    toggleItem.title = readOnly ? @"Read-only session" : actionLen ? [STR(action) stringByAppendingString:@" microphone"] : [status hasPrefix:@"Guard"] ? @"Mute Guard active" : @"Mute unavailable";
    directClick = !readOnly && direct;
}

// One cancellable deadline. No timer runs when Borrowed Voice is idle.
static NSTimer *deadline;
void mk_deadline(uint32_t ms) {
    [deadline invalidate];
    deadline = nil;
    if (!ms || preview || readOnly) return;
    deadline = [NSTimer timerWithTimeInterval:ms/1000. repeats:NO block:^(NSTimer *tick) {
        if (tick == deadline) sendEventToBlood(8,0);
    }];
    [NSRunLoop.mainRunLoop addTimer:deadline forMode:NSRunLoopCommonModes];
}
@interface Delegate : NSObject <NSApplicationDelegate>
@end

@implementation Delegate
- (void)show:(id)sender {
    if (!settings) createSettings();
    [settings makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
    sendEventToBlood(2, 0);
}
- (void)navigate:(NSMenuItem *)sender {
    [self show:nil];
    sendEventToBlood((uint32_t)sender.tag, 0);
}
- (void)control:(NSControl *)control {
    uint32_t value = [control isKindOfClass:NSSegmentedControl.class] ? (uint32_t)[(NSSegmentedControl *)control selectedSegment] : 0;
    sendEventToBlood(control.tag==60 ? 60+value : (uint32_t)control.tag, value);
}
- (void)toggle:(id)sender { sendEventToBlood(3, 0); }
- (void)refresh:(id)sender { sendEventToBlood(7, 0); }
- (void)statusClick:(id)sender {
    NSEvent *event = NSApp.currentEvent;
    if (directClick && toggleItem.enabled && event.type == NSEventTypeLeftMouseUp &&
        !(event.modifierFlags & NSEventModifierFlagControl)) {
        [self toggle:nil];
        return;
    }
    sendEventToBlood(2, 0);
    item.menu = menu;
    [item.button performClick:nil];
    item.menu = nil;
}
- (void)suspend:(NSNotification *)note { sendEventToBlood(9,0); }
- (void)applicationDidChangeScreenParameters:(NSNotification *)note {
    if (item) sendEventToBlood(66,0);
}
- (void)wake:(NSNotification *)note {
    stopAudio();
    sendEventToBlood(6, 0);
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.target = self;
    item.button.action = @selector(statusClick:);
    [item.button sendActionOn:NSEventMaskLeftMouseUp | NSEventMaskRightMouseUp];
    menu = [NSMenu new];
    menu.autoenablesItems = NO;
    stateLine = [menu addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    deviceLine = [menu addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    detailLine = [menu addItemWithTitle:@"" action:NULL keyEquivalent:@""];
    stateLine.enabled = deviceLine.enabled = detailLine.enabled = NO;
    [menu addItem:NSMenuItem.separatorItem];
    toggleItem = [menu addItemWithTitle:@"" action:@selector(toggle:) keyEquivalent:@""];
    toggleItem.target = self;
    [menu addItemWithTitle:@"Check again" action:@selector(refresh:) keyEquivalent:@""].target = self;
    [menu addItem:NSMenuItem.separatorItem];
    for (NSString *name in @[@"Inputs…", @"History…", @"Notch Studio…"]) {
        NSMenuItem *link = [menu addItemWithTitle:name action:@selector(navigate:) keyEquivalent:@""];
        link.target = self;
        link.tag = [name hasPrefix:@"Inputs"] ? 13 : [name hasPrefix:@"Notch"] ? 15 : 14;
    }
    [menu addItemWithTitle:@"Settings…" action:@selector(show:) keyEquivalent:@","].target = self;
    [menu addItemWithTitle:@"Quit RAZ" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    NSNotificationCenter *nc = NSWorkspace.sharedWorkspace.notificationCenter;
    [nc addObserver:self selector:@selector(suspend:) name:NSWorkspaceWillSleepNotification object:nil];
    [nc addObserver:self selector:@selector(suspend:) name:NSWorkspaceSessionDidResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(wake:) name:NSWorkspaceDidWakeNotification object:nil];
    [nc addObserver:self selector:@selector(wake:) name:NSWorkspaceSessionDidBecomeActiveNotification object:nil];
    sendEventToBlood(1, readOnly);
    [self show:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [self show:nil];
    return YES;
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    sendEventToBlood(9,0);
    quitting = true;
    stopAudio();
    restoreKeyboard();
    if (riskAtExit) {
        NSAlert *warning = [NSAlert new];
        warning.messageText = @"Couldn’t verify microphone mute";
        warning.informativeText = @"Borrowed Voice ended without a confirmed re-mute. Check the original microphone before continuing your call.";
        [warning runModal];
    }
}
@end

// Feed the normal controller synthetic key edges and mock Core Audio data.
// No run loop, global key, HID change, preferences or real audio device.
static void checkLoan(void) {
    if (!preview || readOnly) abort();
    extern int32_t previewValue;
    extern uint32_t previewDevice;
    extern bool previewReject;
    previewValue = 1;
    sendEventToBlood(11,0);
    sendEventToBlood(22,1);
    sendEventToBlood(23,0);
    for (int scenario=0; scenario<5; ++scenario) {
        if (scenario==0 || scenario>=3) {
            sendEventToBlood(4,1);
            [NSThread sleepForTimeInterval:1.05];
            sendEventToBlood(4,0);
            if (previewValue!=1) abort();
            sendEventToBlood(24,0);
            sendEventToBlood(33,0);
        }
        [NSThread sleepForTimeInterval:.70];
        sendEventToBlood(4,1);
        if (previewValue!=0 || ![mockStatus isEqual:@"Unmuted"]) abort();
        sendEventToBlood(4,1);
        if (previewValue!=0) abort();
        if (scenario==1) {
            previewDevice = 78;
            sendEventToBlood(2,0);
            if (previewValue!=1) abort();
            previewDevice = 77;
            sendEventToBlood(2,0);
        }
        if (scenario==2) {
            sendEventToBlood(8,0);
            if (previewValue!=1) abort();
        }
        if (scenario==3) {
            sendEventToBlood(9,0);
            if (previewValue!=1) abort();
        }
        if (scenario==4) previewReject = true;
        sendEventToBlood(4,0);
        if (!previewReject && (previewValue!=1 || ![mockStatus isEqual:@"Muted"])) abort();
    }
    if (previewValue!=0 || ![mockStatus isEqual:@"Check inputs"]) abort();
    sendEventToBlood(13,0);
    snapshot(@"restore-warning");
    fprintf(stderr,"Borrowed Voice simulation passed: release, handoff, timeout, suspension, rejected restore.\n");
}

extern uint64_t mappingHandle;
void mk_run(uint64_t handle, uint64_t mapping, bool mock) {
    @autoreleasepool {
        readOnly = [NSProcessInfo.processInfo.arguments containsObject:@"--read-only"];
        model = handle;
        mappingHandle = mapping;
        preview = mock || [NSProcessInfo.processInfo.arguments containsObject:@"--preview"];
        NSApplication *application = [NSApplication sharedApplication];
        [application setActivationPolicy:NSApplicationActivationPolicyAccessory];
        application.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        if (preview) {
            createSettings();
            sendEventToBlood(1, readOnly);
            if (!readOnly && [NSProcessInfo.processInfo.arguments containsObject:@"--voice-test"]) {
                checkLoan();
                return;
            }
            snapshot(@"general");
            sendEventToBlood(28,0);
            sendEventToBlood(34,0);
            sendEventToBlood(34,0);
            sendEventToBlood(15, 0);
            snapshot(@"studio");
            for (int i=1;i<=4;i++) {
                sendEventToBlood(60+i,0);
                snapshot([NSString stringWithFormat:@"scene-%d",i]);
            }
            sendEventToBlood(10,0);
            sendEventToBlood(28, 0);
            extern int32_t previewValue;
            previewValue = 1;
            sendEventToBlood(2, 0);
            snapshot(@"muted");
            previewValue = -2;
            sendEventToBlood(2, 0);
            snapshot(@"unsupported");
            previewValue = 0;
            sendEventToBlood(11, 0);
            snapshot(@"keyboard");
            sendEventToBlood(12, 0);
            snapshot(@"help");
            sendEventToBlood(13, 0);
            snapshot(@"inputs");
            sendEventToBlood(25, 0);
            snapshot(@"guard");
            sendEventToBlood(14, 0);
            snapshot(@"timeline");
            sendEventToBlood(10, 0);
            snapshot(@"partial");
            extern bool previewPair;
            previewPair = true;
            sendEventToBlood(2, 0);
            snapshot(@"protected");
            sendEventToBlood(28, 0);
            sendEventToBlood(27, 0);
            sendEventToBlood(14, 0);
            snapshot(@"cleared");
            sendEventToBlood(15, 0);
            snapshot(@"studio-guard");
            if (!readOnly) {
                sendEventToBlood(63,0);
                [settings setContentSize:settings.contentMinSize];
                snapshot(@"studio-small");
                [settings setContentSize:settings.contentMaxSize];
                snapshot(@"studio-wide");
                [settings setContentSize:settings.contentMinSize];
                sendEventToBlood(10, 0);
                snapshot(@"overview-small");
            }
            return;
        }
        NS_VALID_UNTIL_END_OF_SCOPE Delegate *delegate = [Delegate new];
        application.delegate = delegate;
        [application run];
        application.delegate = nil;
        (void)delegate;
    }
}
