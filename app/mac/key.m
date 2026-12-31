#import "platform.h"
#import <Carbon/Carbon.h>

// Reserve just one global key. Carbon does not deliver unrelated typing.
static EventHotKeyRef hotkey;
static EventHandlerRef handler;
static const OSType signature = 'MiKy';
static UInt32 generation;
static uint64_t eventTime;
uint64_t mk_key_time(void) { return eventTime; }
static OSStatus receiveKey(EventHandlerCallRef next, EventRef event, void *context) {
    (void)next;
    EventHotKeyID key;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(key), NULL, &key)
        || key.signature != signature || key.id != generation || (!hotkey && !context)) return eventNotHandledErr;
    // Use the physical edges even if the main queue was delayed.
    eventTime = (uint64_t)(GetEventTime(event)*1e9);
    sendEventToBlood(4, GetEventKind(event) == kEventHotKeyPressed);
    eventTime = 0;
    return noErr;
}

// Exercise the same Carbon event parser without taking over the user's
// global shortcut, installing a mapping or posting input to other apps.
bool virtualTestKey(bool down) {
    EventRef event=NULL;
    EventHotKeyID key={signature,generation};
    if (hotkey || CreateEvent(NULL,kEventClassKeyboard,down?kEventHotKeyPressed:kEventHotKeyReleased,
                              GetCurrentEventTime(),kEventAttributeNone,&event)) return false;
    bool ok=!SetEventParameter(event,kEventParamDirectObject,typeEventHotKeyID,sizeof key,&key) &&
            receiveKey(NULL,event,&key)==noErr;
    ReleaseEvent(event);
    return ok;
}

void mk_unregister(void) {
    if (hotkey) UnregisterEventHotKey(hotkey);
    if (handler) RemoveEventHandler(handler);
    hotkey = NULL;
    handler = NULL;
}

bool mk_register(bool standard) {
    if (preview) return standard && !readOnly; // Simulate registration only.
    if (readOnly || hotkey) return false;
    EventTypeSpec types[] = {{kEventClassKeyboard, kEventHotKeyPressed}, {kEventClassKeyboard, kEventHotKeyReleased}};
    if (InstallApplicationEventHandler(receiveKey, 2, types, NULL, &handler)) return false;
    EventHotKeyID key = {signature, ++generation};
    if (RegisterEventHotKey(standard ? kVK_F5 : kVK_F13, 0, key, GetApplicationEventTarget(),
                            kEventHotKeyExclusive, &hotkey)) {
        mk_unregister();
        return false;
    }
    return true;
}

extern uint32_t mk_remap(uint64_t handle, uint32_t operation);
uint64_t mappingHandle;
static dispatch_queue_t mappingQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("local.raz.mapping", DISPATCH_QUEUE_SERIAL); });
    return q;
}

void mk_mapping(bool install) {
    if (preview || readOnly) return;
    dispatch_async(mappingQueue(), ^{
        // Remember our own mapping so a crash cannot leave the key stuck.
        NSUserDefaults *saved = NSUserDefaults.standardUserDefaults;
        uint32_t code = mk_remap(mappingHandle, !install ? 0 : [saved boolForKey:@"MappingInstalled"] ? 3 : 1);
        // A matching pair installed by someone else works too, but stays theirs.
        if (!code) [saved setBool:install && mk_remap(mappingHandle, 4) forKey:@"MappingInstalled"];
        dispatch_async(dispatch_get_main_queue(), ^{ sendEventToBlood(5, code); });
    });
}

void restoreKeyboard(void) {
    mk_unregister();
    if (preview || readOnly) return;
    __block uint32_t code;
    dispatch_sync(mappingQueue(), ^{
        code = mk_remap(mappingHandle, 0);
        if (!code) [NSUserDefaults.standardUserDefaults setBool:NO forKey:@"MappingInstalled"];
    });
    if (code) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Couldn’t verify Dictation key restoration";
        alert.informativeText = @"The keyboard or its mapping may have changed. Check hidutil or restart your Mac to clear temporary mappings.";
        [alert runModal];
    }
}

// Name an app that can swallow key presses before a global shortcut sees them.
uint64_t mk_key_blocker(char *buffer, size_t capacity) {
    if (preview) return 0;
    CGEventTapInformation taps[64];
    uint32_t count = 0;
    if (CGGetEventTapList(64, taps, &count) != kCGErrorSuccess) return 0;
    for (uint32_t i=0; i<count && i<64; i++) {
        if (!taps[i].enabled || taps[i].options == kCGEventTapOptionListenOnly ||
            !(taps[i].eventsOfInterest & CGEventMaskBit(kCGEventKeyDown)) || taps[i].tappingProcess == getpid()) continue;
        NSData *name = [[NSRunningApplication runningApplicationWithProcessIdentifier:taps[i].tappingProcess].localizedName
            dataUsingEncoding:NSUTF8StringEncoding];
        if (!name.length || name.length > capacity) continue;
        memcpy(buffer, name.bytes, name.length);
        return name.length;
    }
    return 0;
}

uint32_t mk_inspect(uint64_t handle) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block uint32_t code;
    dispatch_async(mappingQueue(), ^{
        code = mk_remap(handle, 2);
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    return code;
}
