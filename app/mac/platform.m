#import "platform.h"

bool preview, readOnly;
NSWindow *settings;
NSImage *statusRaven;
static uint64_t model;
static NSStatusItem *item;
static NSMenu *menu;
static NSMenuItem *keyItem, *afterItem, *stateLine, *deviceLine, *toggleItem, *detailLine;
static bool directClick, quitting, riskAtExit;
static NSString *mockStatus;
static bool mockAlert;
static NSString *mockAlertTitle;

void sendEventToBlood(uint32_t action, uint32_t value) {
    if (!quitting) mk_event(model, action, value);
}

static NSString *prefName(uint32_t i) {
    NSArray *names = @[@"ShowText", @"DirectClick", @"ShowNotch", @"HideDeviceName", @"GhostStrip", @"FollowPointer",
        @"Aftercall", @"TypeAtCursor", @"KeyOn", @"KeyMuteOnly", @"KeyHoldOnly", @"KeyStandard", @"KeyVerified"];
    return names[i];
}
static NSMutableDictionary *mockPrefs;
uint64_t mk_clock(void) {
    return (uint64_t)(NSDate.date.timeIntervalSince1970 * 1000);
}
bool mk_pref(uint32_t i) {
    NSNumber *saved = preview ? mockPrefs[prefName(i)] : [NSUserDefaults.standardUserDefaults objectForKey:prefName(i)];
    return saved ? saved.boolValue : i == 0 || i == 2;
}
void mk_save(uint32_t i, bool value) {
    if (readOnly) return;
    if (preview) {
        if (!mockPrefs) mockPrefs = [NSMutableDictionary new];
        mockPrefs[prefName(i)] = @(value);
    } else [NSUserDefaults.standardUserDefaults setBool:value forKey:prefName(i)];
}
void mk_open(uint32_t page) {
    NSString *link = page == 30 ? @"x-apple.systempreferences:com.apple.Sound-Settings.extension?input"
                                : @"x-apple.systempreferences:com.apple.Keyboard-Settings.extension";
    if (!preview && ![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:link]]) NSBeep();
}

void mk_alert_menu(SLICE(title)) {
    if (preview) { mockAlert = titleLen != 0; mockAlertTitle = STR(title); }
    afterItem.title = titleLen ? [NSString stringWithFormat:@"Aftercall · %@…", STR(title)] : @"Aftercall…";
}

// Redraw the Tuck silhouette in points so the wing stays open at menu-bar size.
static NSImage *ravenIcon(bool muted, bool warning, bool capturing) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(18, 18) flipped:YES
        drawingHandler:^BOOL(NSRect bounds) {
        (void)bounds;
        NSBezierPath *bird = [NSBezierPath bezierPath];
        [bird moveToPoint:NSMakePoint(1.3, 6.9)];
        [bird curveToPoint:NSMakePoint(5.7, 3.5) controlPoint1:NSMakePoint(2, 5.3) controlPoint2:NSMakePoint(4, 4.2)];
        [bird curveToPoint:NSMakePoint(9.8, 0.5) controlPoint1:NSMakePoint(6, 1.6) controlPoint2:NSMakePoint(7.7, 0.5)];
        [bird curveToPoint:NSMakePoint(17.2, 8.6) controlPoint1:NSMakePoint(14, 0.5) controlPoint2:NSMakePoint(17.2, 4.6)];
        [bird curveToPoint:NSMakePoint(9, 17.5) controlPoint1:NSMakePoint(17.2, 13.3) controlPoint2:NSMakePoint(13.5, 17.5)];
        [bird curveToPoint:NSMakePoint(1.1, 7.2) controlPoint1:NSMakePoint(3.5, 17.5) controlPoint2:NSMakePoint(-0.4, 11.8)];
        [bird curveToPoint:NSMakePoint(13, 14) controlPoint1:NSMakePoint(0.9, 12.7) controlPoint2:NSMakePoint(8.7, 17)];
        [bird curveToPoint:NSMakePoint(2.8, 8.8) controlPoint1:NSMakePoint(8.7, 15.1) controlPoint2:NSMakePoint(3.2, 12.2)];
        [bird curveToPoint:NSMakePoint(10.6, 6.6) controlPoint1:NSMakePoint(2.5, 6.4) controlPoint2:NSMakePoint(7.5, 5.6)];
        [bird curveToPoint:NSMakePoint(1.3, 6.9) controlPoint1:NSMakePoint(8.3, 4.7) controlPoint2:NSMakePoint(4, 5.2)];
        [bird closePath];
        bird.windingRule = NSWindingRuleEvenOdd;
        if (warning) {
            [bird appendBezierPathWithRoundedRect:NSMakeRect(9, 7.5, 2, 3.5) xRadius:0.7 yRadius:0.7];
            [bird appendBezierPathWithOvalInRect:NSMakeRect(9, 11.7, 2, 2)];
        } else if (capturing) {
            for (int i = 0; i < 3; i++) {
                CGFloat height = i == 1 ? 6 : 3;
                [bird appendBezierPathWithRoundedRect:NSMakeRect(7 + i * 2.5, 10.3 - height / 2, 1.5, height)
                                              xRadius:0.75 yRadius:0.75];
            }
        }
        [NSColor.labelColor setFill];
        [bird fill];

        // Shape also distinguishes open and muted when color is hard to see.
        if (muted && !warning) {
            [rgb(0x258fff) setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(6.5, 2.5, 5, 2.25) xRadius:1.125 yRadius:1.125] fill];
        } else {
            [rgb(warning ? 0xffbf00 : 0xff6500) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(7.25, 1.75, 3.5, 3.5)] fill];
        }
        return YES;
    }];
    image.cacheMode = NSImageCacheNever;
    return image;
}

void mk_status(SLICE(name), bool muted, bool warning, bool capturing, SLICE(title), SLICE(detail),
               SLICE(action), bool text, bool direct, bool risk, SLICE(mode)) {
    riskAtExit = risk;
    statusRaven = ravenIcon(muted, warning, capturing);
    if (preview) { mockStatus = STR(title); return; }
    NSString *deviceName = STR(name), *status = STR(title);
    item.button.image = statusRaven;
    item.button.imagePosition = text ? NSImageLeading : NSImageOnly;
    item.button.title = text ? [@" " stringByAppendingString:status] : @"";
    item.button.toolTip = [NSString stringWithFormat:@"%@ · %@\n%@", status, deviceName, STR(detail)];
    [item.button setAccessibilityLabel:item.button.toolTip];
    keyItem.title = [STR(mode) stringByAppendingString:@"…"];
    stateLine.title = status;
    deviceLine.title = [@"Default input · " stringByAppendingString:deviceName];
    detailLine.title = STR(detail);
    toggleItem.hidden = hasVirtualInput();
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
- (void)applicationDidBecomeActive:(NSNotification *)note {
    if (settings.visible) sendEventToBlood(78,0);
}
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
    keyItem = [menu addItemWithTitle:@"F5 setup…" action:@selector(navigate:) keyEquivalent:@""];
    keyItem.target = self;
    keyItem.tag = 10;
    NSMenuItem *relay = [menu addItemWithTitle:@"Relay & Virtual Mic…" action:@selector(navigate:) keyEquivalent:@""];
    relay.target = self;
    relay.tag = 18;
    afterItem = [menu addItemWithTitle:@"Aftercall…" action:@selector(navigate:) keyEquivalent:@""];
    afterItem.target = self;
    afterItem.tag = 16;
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
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--background"]) {
        // A background relaunch must not take focus from a live session.
        createSettings();
    } else [self show:nil];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--setup-relay"] && !readOnly) sendEventToBlood(97,0);
    else if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-f5"]) sendEventToBlood(10,0);
    else if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-relay"]) sendEventToBlood(18,0);
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show-aftercall"]) {
        // Only the real microphone state goes to the desktop. The sample
        // alert plays inside settings without enabling any watchers.
        sendEventToBlood(28, 0);
        sendEventToBlood(16, 0);
    }
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)app hasVisibleWindows:(BOOL)visible {
    [self show:nil];
    return YES;
}
- (void)applicationWillTerminate:(NSNotification *)notification {
    sendEventToBlood(9,0);
    mk_vm_stop(false);
    quitting = true;
    stopAudio();
    restoreKeyboard();
    if (riskAtExit) {
        NSAlert *warning = [NSAlert new];
        warning.messageText = @"Couldn’t verify microphone mute";
        warning.informativeText = @"Temporary unmute ended without a confirmed re-mute. Check the original microphone before continuing your call.";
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
            if (scenario==4) sendEventToBlood(6,0); // wake re-arms by itself
            [NSThread sleepForTimeInterval:.70];
            sendEventToBlood(4,1);
            [NSThread sleepForTimeInterval:.90];
            sendEventToBlood(4,0);
            // After a timeout the first press only wakes the key.
            if (previewValue!=(scenario==3)) abort();
            previewValue = 1;
            sendEventToBlood(2,0);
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

// Exercise the actual controller and UI using in-memory activity and mics.
static void checkAftercall(void) {
    extern uint32_t mockActivity;
    extern int32_t previewValue;
    extern bool previewReject;
    if (!preview || readOnly || previewValue) abort();
    sendEventToBlood(50,0);
    sendEventToBlood(102,0);
    sendEventToBlood(40,0);
    mockActivity = (1u<<2) | 1;
    sendEventToBlood(41,0);
    mockActivity = 1u<<2;
    sendEventToBlood(41,0);
    sendEventToBlood(48,0);
    if (![mockAlertTitle hasPrefix:@"Wispr Flow"] || previewValue) abort();
    sendEventToBlood(102,0);
    if (mockAlert || previewValue) abort();
    mockActivity = 0;
    sendEventToBlood(40,0);
    sendEventToBlood(16,0);
    snapshot(@"aftercall");
    NSSize normal = settings.contentView.bounds.size;
    [settings setContentSize:settings.contentMinSize];
    snapshot(@"aftercall-small");
    [settings setContentSize:normal];
    sendEventToBlood(50,0);
    sendEventToBlood(102,0);
    snapshot(@"aftercall-voice-apps");
    sendEventToBlood(16,0);
    snapshot(@"aftercall-flow");
    sendEventToBlood(40,0);
    mockActivity = 7; // Zoom, Granola and Wispr Flow.
    sendEventToBlood(41,0);
    mockActivity = 6;
    sendEventToBlood(41,0);
    sendEventToBlood(48,0);
    if (![mockAlertTitle hasPrefix:@"2 apps"] || previewValue) abort();
    sendEventToBlood(43,0);
    snapshot(@"aftercall-multiple");
    mockActivity = 4;
    sendEventToBlood(41,0);
    if (![mockAlertTitle hasPrefix:@"Wispr Flow"]) abort();
    sendEventToBlood(152,0);
    sendEventToBlood(42,0);
    if (mockAlert || previewValue) abort();
    // Deselecting a source during the countdown cancels its deadline.
    mockActivity = 5;
    sendEventToBlood(41,0);
    mockActivity = 4;
    sendEventToBlood(41,0);
    sendEventToBlood(50,0);
    sendEventToBlood(102,0);
    sendEventToBlood(16,0);
    sendEventToBlood(48,0);
    if (mockAlert || previewValue) abort();
    // Add and remove a custom voice app using in-memory preferences only.
    extern void simulateCustomApp(void);
    sendEventToBlood(50,0);
    simulateCustomApp();
    sendEventToBlood(16,0);
    mockActivity = (1u<<9) | 1;
    sendEventToBlood(41,0);
    mockActivity = 1u<<9;
    sendEventToBlood(41,0);
    sendEventToBlood(48,0);
    if (![mockAlertTitle hasPrefix:@"Test Notes"] || previewValue) abort();
    sendEventToBlood(50,0);
    sendEventToBlood(109,0);
    sendEventToBlood(16,0);
    if (mockAlert || previewValue) abort();
    mockActivity = 2;
    sendEventToBlood(41,0);
    sendEventToBlood(48,0);
    if (mockAlert) abort();
    for (unsigned i=0; i<7; i++) {
        mockActivity = 3;
        sendEventToBlood(41,0);
        if (mockAlert) abort();
        if (i==0) snapshot(@"aftercall-together");
        mockActivity = 2;
        sendEventToBlood(41,0);
        if (mockAlert) abort();
        if (i==0) mockActivity = 3;
        if (i==1) sendEventToBlood(46,0);
        if (i==2) { sendEventToBlood(9,0); sendEventToBlood(6,0); }
        sendEventToBlood(48,0);
        if (previewValue || mockAlert != (i>=3)) abort();
        if (i==3) {
            snapshot(@"aftercall-alert");
            sendEventToBlood(43,0);
            if (!mockAlert || previewValue) abort();
            sendEventToBlood(42,0);
            sendEventToBlood(41,0);
            if (mockAlert) abort();
        }
        if (i==4) {
            mockActivity = 0;
            sendEventToBlood(44,0);
            if (mockAlert || previewValue) abort();
        }
        if (i==5) {
            previewReject = true;
            sendEventToBlood(44,0);
            if (previewValue || mockAlert || ![mockStatus isEqual:@"Unmuted"]) abort();
            previewReject = false;
        }
        if (i==6) {
            sendEventToBlood(44,0);
            if (previewValue!=1 || mockAlert || ![mockStatus isEqual:@"Muted"]) abort();
            snapshot(@"aftercall-partial");
        }
    }
    sendEventToBlood(40,0);
    previewValue = 0;
    sendEventToBlood(2,0);
    if (previewValue || mockAlert) abort();
    fprintf(stderr,"Aftercall simulation passed: Wispr Flow, custom app, grouped review, deselection, overlap, cancellation, reset, wake, dismiss, stale action, failed and successful mute.\n");
}

extern uint64_t mappingHandle;
uint8_t mk_vm_fixture(uint64_t handle) {
    @autoreleasepool {
        model = handle;
        [NSApplication.sharedApplication setActivationPolicy:NSApplicationActivationPolicyAccessory];
        return runVirtualFixture();
    }
}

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
            if (!readOnly && [NSProcessInfo.processInfo.arguments containsObject:@"--integration-test"]) {
                extern void checkIntegration(void);
                checkIntegration();
                return;
            }
            if (!readOnly && [NSProcessInfo.processInfo.arguments containsObject:@"--relay-test"]) {
                extern void checkRelay(void);
                checkRelay();
                if (![mockStatus isEqual:@"Check inputs"]) abort();
                return;
            }
            if (!readOnly && [NSProcessInfo.processInfo.arguments containsObject:@"--voice-test"]) {
                checkLoan();
                return;
            }
            if (!readOnly && [NSProcessInfo.processInfo.arguments containsObject:@"--after-test"]) {
                checkAftercall();
                return;
            }
            snapshot(@"general");
            sendEventToBlood(18,0);
            snapshot(@"relay");
            sendEventToBlood(96,0);
            snapshot(@"relay-demo");
            sendEventToBlood(96,0);
            sendEventToBlood(16,0);
            snapshot(@"aftercall");
            sendEventToBlood(10,0);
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
