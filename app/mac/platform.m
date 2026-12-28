#import "platform.h"

bool preview, readOnly;
NSWindow *settings;
static uint64_t model;
static NSStatusItem *item;
static NSMenu *menu;
static NSMenuItem *stateLine, *deviceLine, *toggleItem, *detailLine;
static bool directClick, quitting;

void sendEventToBlood(uint32_t action, uint32_t value) {
    if (!quitting) mk_event(model, action, value);
}

static NSString *prefName(uint32_t i) { return i == 3 ? @"HideDeviceName" : i == 2 ? @"ShowNotch" : i ? @"DirectClick" : @"ShowText"; }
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
uint32_t mk_style(void) {
    NSInteger value = preview ? 0 : [NSUserDefaults.standardUserDefaults integerForKey:@"NotchStyle"];
    return value >= 0 && value <= UINT32_MAX ? (uint32_t)value : 0;
}
void mk_save_style(uint32_t style) {
    if (!preview && !readOnly) [NSUserDefaults.standardUserDefaults setInteger:style forKey:@"NotchStyle"];
}
void mk_open(uint32_t page) {
    NSString *link = page == 30 ? @"x-apple.systempreferences:com.apple.Sound-Settings.extension?input"
                                : @"x-apple.systempreferences:com.apple.Keyboard-Settings.extension";
    if (!preview && ![NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:link]]) NSBeep();
}

void mk_status(SLICE(name), SLICE(icon), SLICE(title), SLICE(detail), SLICE(action), bool text, bool direct) {
    if (preview) return;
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
    sendEventToBlood((uint32_t)control.tag, value);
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
    for (NSString *name in @[@"Inputs…", @"Black Box…"]) {
        NSMenuItem *link = [menu addItemWithTitle:name action:@selector(navigate:) keyEquivalent:@""];
        link.target = self;
        link.tag = [name hasPrefix:@"Inputs"] ? 13 : 14;
    }
    [menu addItemWithTitle:@"Settings…" action:@selector(show:) keyEquivalent:@","].target = self;
    [menu addItemWithTitle:@"Quit RAZ" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    NSNotificationCenter *nc = NSWorkspace.sharedWorkspace.notificationCenter;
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
    quitting = true;
    stopAudio();
    restoreKeyboard();
}
@end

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
            snapshot(@"general");
            sendEventToBlood(28, 0);
            extern int32_t previewValue;
            previewValue = 1;
            sendEventToBlood(2, 0);
            snapshot(@"muted");
            sendEventToBlood(41, 0);
            sendEventToBlood(40, 0);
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
            snapshot(@"studio-pulse");
            if (!readOnly) {
                sendEventToBlood(41, 0);
                snapshot(@"studio-orbit");
                sendEventToBlood(42, 0);
                snapshot(@"studio");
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
