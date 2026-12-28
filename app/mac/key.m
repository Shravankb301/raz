#import "platform.h"
#import <Carbon/Carbon.h>

// Reserve just one global key. Carbon does not deliver unrelated typing.
static EventHotKeyRef hotkey;
static EventHandlerRef handler;
static const OSType signature = 'MiKy';
static UInt32 generation;
static OSStatus receiveKey(EventHandlerCallRef next, EventRef event, void *context) {
    (void)next; (void)context;
    EventHotKeyID key;
    if (GetEventParameter(event, kEventParamDirectObject, typeEventHotKeyID, NULL, sizeof(key), NULL, &key)
        || key.signature != signature || key.id != generation || !hotkey) return eventNotHandledErr;
    sendEventToBlood(4, GetEventKind(event) == kEventHotKeyPressed);
    return noErr;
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
        uint32_t code = mk_remap(mappingHandle, install ? 1 : 0);
        dispatch_async(dispatch_get_main_queue(), ^{ sendEventToBlood(5, code); });
    });
}

void restoreKeyboard(void) {
    mk_unregister();
    if (preview || readOnly) return;
    __block uint32_t code;
    dispatch_sync(mappingQueue(), ^{ code = mk_remap(mappingHandle, 0); });
    if (code) {
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"Couldn’t verify Dictation key restoration";
        alert.informativeText = @"The keyboard or its mapping may have changed. Check hidutil or restart your Mac to clear temporary mappings.";
        [alert runModal];
    }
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
