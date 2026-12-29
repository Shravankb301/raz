#import "platform.h"
#import <CoreAudio/CoreAudio.h>

static const AudioObjectID systemID = kAudioObjectSystemObject;
#define ADDRESS(key, scope) {key, kAudioObjectPropertyScope##scope, kAudioObjectPropertyElementMain}
static const AudioObjectPropertyAddress systemProps[] = {
    ADDRESS(kAudioHardwarePropertyDefaultInputDevice, Global),
    ADDRESS(kAudioHardwarePropertyServiceRestarted, Global),
    ADDRESS(kAudioHardwarePropertyDevices, Global)
};
static const AudioObjectPropertyAddress mute = ADDRESS(kAudioDevicePropertyMute, Input);
static const AudioObjectPropertyAddress alive = ADDRESS(kAudioDevicePropertyDeviceIsAlive, Global);
static const AudioObjectPropertyAddress name = ADDRESS(kAudioObjectPropertyName, Global);
static const AudioObjectPropertyAddress streams = ADDRESS(kAudioDevicePropertyStreams, Input);
static const AudioObjectPropertyAddress transport = ADDRESS(kAudioDevicePropertyTransportType, Global);
static const AudioObjectPropertyAddress uid = ADDRESS(kAudioDevicePropertyDeviceUID, Global);
static NSMutableSet<NSNumber *> *watching;
static NSMutableDictionary<NSNumber *, NSString *> *identities;
static NSMutableDictionary<NSNumber *, NSNumber *> *epochs;
static uint64_t epoch;
static NSArray<NSNumber *> *inputs;
static bool systemWatch, complete, pending;
int32_t previewValue;
uint32_t previewDevice = 77;
bool previewReject;
static int32_t secondValue = 1;
bool previewPair;

// HAL may wait synchronously for its listener while removal waits for
// that same notification. Never deliver on the thread that removes it.
// The listener copies only the restart flag and never calls back into HAL.
static dispatch_queue_t propertyQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("local.raz.audio.properties", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

static AudioObjectPropertyListenerBlock const changed = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
    bool restart = false;
    for (UInt32 i = 0; i < count; i++) {
        if (addresses[i].mSelector == kAudioHardwarePropertyServiceRestarted) {
            restart = true;
            break;
        }
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (restart) stopAudio();
        // Keep all inventory and coalescing state on the main thread.
        if (pending) return;
        pending = true;
        dispatch_async(dispatch_get_main_queue(), ^{
            pending = false;
            sendEventToBlood(2, 0);
        });
    });
};

static bool read32(AudioObjectID id, const AudioObjectPropertyAddress *p, UInt32 *v) {
    UInt32 size = sizeof(*v);
    return AudioObjectGetPropertyData(id, p, 0, NULL, &size, v) == noErr && size == sizeof(*v);
}

static NSString *stringProp(UInt32 device, const AudioObjectPropertyAddress *prop) {
    CFStringRef value = NULL;
    UInt32 size = sizeof(value);
    if (AudioObjectGetPropertyData(device, prop, 0, NULL, &size, &value) || !value) return nil;
    return CFBridgingRelease(value);
}

static void detach(UInt32 device) {
    AudioObjectRemovePropertyListenerBlock(device, &mute, propertyQueue(), changed);
    AudioObjectRemovePropertyListenerBlock(device, &alive, propertyQueue(), changed);
    AudioObjectRemovePropertyListenerBlock(device, &name, propertyQueue(), changed);
    [watching removeObject:@(device)];
    [identities removeObjectForKey:@(device)];
    [epochs removeObjectForKey:@(device)];
}

void stopAudio(void) {
    for (NSNumber *n in watching.allObjects) detach(n.unsignedIntValue);
    if (systemWatch) {
        for (unsigned i = 0; i < 3; i++)
            AudioObjectRemovePropertyListenerBlock(systemID, &systemProps[i], propertyQueue(), changed);
    }
    systemWatch = false;
    inputs = nil;
}

uint32_t mk_device(void) {
    if (preview) return previewDevice;
    if (!systemWatch) {
        watching = [NSMutableSet set];
        identities = [NSMutableDictionary dictionary];
        epochs = [NSMutableDictionary dictionary];
        systemWatch = true;
        for (unsigned i = 0; i < 3; i++) {
            if (AudioObjectAddPropertyListenerBlock(systemID, &systemProps[i], propertyQueue(), changed)) {
                stopAudio();
                return UINT32_MAX;
            }
        }
    }
    UInt32 device = 0;
    return read32(systemID, &systemProps[0], &device) ? device : UINT32_MAX;
}

// Enumerate input streams without opening them. A partial inventory can
// still identify usable devices but must never imply complete coverage.
uint32_t mk_scan(void) {
    complete = true;
    if (preview) { inputs = previewPair ? @[@77,@78] : @[@77,@78,@79]; return (uint32_t)inputs.count; }
    UInt32 size = 0;
    if (mk_device() == UINT32_MAX ||
        AudioObjectGetPropertyDataSize(systemID, &systemProps[2], 0, NULL, &size) ||
        size > 4096 * sizeof(UInt32) || size % sizeof(UInt32)) {
        complete = false;
        return 0;
    }
    NSMutableData *data = [NSMutableData dataWithLength:size];
    UInt32 *ids = data.mutableBytes;
    if (size && AudioObjectGetPropertyData(systemID, &systemProps[2], 0, NULL, &size, ids)) {
        complete = false;
        return 0;
    }
    NSMutableArray *found = [NSMutableArray array];
    for (unsigned i = 0; i < size / sizeof(UInt32); i++) {
        UInt32 bytes = 0;
        if (AudioObjectGetPropertyDataSize(ids[i], &streams, 0, NULL, &bytes)) complete = false;
        else if (bytes) [found addObject:@(ids[i])];
    }
    inputs = found;
    for (NSNumber *n in watching.allObjects)
        if (![inputs containsObject:n]) detach(n.unsignedIntValue);
    return (UInt32)inputs.count;
}

bool mk_complete(void) { return complete; }
uint32_t mk_at(uint32_t index) { return index < inputs.count ? inputs[index].unsignedIntValue : 0; }

uint64_t mk_label(uint32_t device, char *out, size_t cap) {
    NSString *text = preview ? (device == 77 ? @"MacBook Pro Microphone" :
        device == 78 ? @"AirPods Pro" : @"Studio Interface") : stringProp(device, &name);
    if (!text.length || ![text getCString:out maxLength:cap encoding:NSUTF8StringEncoding]) return 0;
    return strlen(out);
}

uint32_t mk_kind(uint32_t device) {
    if (preview) return device - 76;
    UInt32 t = 0;
    read32(device, &transport, &t);
    switch (t) {
        case kAudioDeviceTransportTypeBuiltIn: return 1;
        case kAudioDeviceTransportTypeBluetooth:
        case kAudioDeviceTransportTypeBluetoothLE: return 2;
        case kAudioDeviceTransportTypeUSB: return 3;
        default: return 0;
    }
}

static bool writable(UInt32 device) {
    Boolean canSet = false;
    return AudioObjectHasProperty(device, &mute) &&
        !AudioObjectIsPropertySettable(device, &mute, &canSet) && canSet;
}

int32_t mk_read(uint32_t device) {
    if (preview) return device == 77 ? previewValue : device == 78 ? secondValue : -2;
    if (!device || device == UINT32_MAX || !systemWatch) return -1;
    UInt32 live = 0, value = 0;
    if (!read32(device, &alive, &live) || !live) return -1;
    NSString *identity = stringProp(device, &uid);
    if (!identity.length) return -1;
    if ([watching containsObject:@(device)] && ![identities[@(device)] isEqual:identity]) detach(device);
    if (!writable(device)) {
        if ([watching containsObject:@(device)]) detach(device);
        return -2;
    }
    if (![watching containsObject:@(device)]) {
        if (AudioObjectAddPropertyListenerBlock(device, &mute, propertyQueue(), changed) ||
            AudioObjectAddPropertyListenerBlock(device, &alive, propertyQueue(), changed)) {
            detach(device);
            return -1;
        }
        AudioObjectAddPropertyListenerBlock(device, &name, propertyQueue(), changed);
        [watching addObject:@(device)];
        identities[@(device)] = identity;
        epochs[@(device)] = @(++epoch);
    }
    if (!read32(device, &mute, &value) || value > 1) return -1;
    return (int32_t)value;
}

// Do not let a recycled AudioObjectID inherit a previous device's action.
uint64_t mk_epoch(uint32_t device) {
    return preview ? device : epochs[@(device)].unsignedLongLongValue;
}

NSString *watchedInputUID(uint32_t device) {
    NSString *identity = identities[@(device)];
    if (readOnly || preview || !identity.length ||
        ![identity isEqual:stringProp(device, &uid)]) return nil;
    return identity;
}

NSString *relayInputUID(uint32_t device) {
    return mk_device() == device ? watchedInputUID(device) : nil;
}

static bool setMute(uint32_t device, uint32_t value, bool requireDefault) {
    UInt32 old = 0, live = 0;
    if (preview || readOnly || !device || ![watching containsObject:@(device)] || value > 1 ||
        ![identities[@(device)] isEqual:stringProp(device, &uid)] ||
        !read32(device, &alive, &live) || !live || !writable(device) ||
        !read32(device, &mute, &old) || old != (1 - value) ||
        (requireDefault && mk_device() != device)) return false;
    return !AudioObjectSetPropertyData(device, &mute, 0, NULL, sizeof(value), &value);
}

bool setMeetingMute(uint32_t device, NSString *identity, bool muted) {
    return [identity isEqual:watchedInputUID(device)] &&
        setMute(device, muted, false) && mk_read(device) == muted;
}

bool mk_write(uint32_t device, uint32_t value) {
    if (preview) {
        if (readOnly || device != previewDevice || device != 77 || value > 1) return false;
        previewValue = (int32_t)value;
        return true;
    }
    return setMute(device, value, true);
}

// This entry point cannot unmute or target a device outside the inventory.
bool mk_silence(uint32_t device) {
    if (![inputs containsObject:@(device)] || readOnly) return false;
    if (preview) {
        if (previewReject) return false;
        if (device == 77) previewValue = 1;
        else if (device == 78) secondValue = 1;
        else return false;
        return true;
    }
    return setMute(device, 1, false);
}

void mk_recheck(void) {
    if (preview) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        sendEventToBlood(2, 0);
    });
}
