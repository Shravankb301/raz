#import "platform.h"
#import <CoreAudio/CoreAudio.h>

static const AudioObjectID systemID = kAudioObjectSystemObject;
static const AudioObjectPropertyAddress restarted = {kAudioHardwarePropertyServiceRestarted, kAudioObjectPropertyScopeGlobal, 0};
static const AudioObjectPropertyAddress current = {kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeGlobal, 0};
static const AudioObjectPropertyAddress mute = {kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput, 0};
static const AudioObjectPropertyAddress alive = {kAudioDevicePropertyDeviceIsAlive, kAudioObjectPropertyScopeGlobal, 0};
static const AudioObjectPropertyAddress name = {kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, 0};
static AudioObjectID watching;
static bool systemWatch;
NSString *deviceName;

static AudioObjectPropertyListenerBlock const changed = ^(UInt32 count, const AudioObjectPropertyAddress *addresses) {
    for (UInt32 i = 0; i < count; i++) {
        if (addresses[i].mSelector == kAudioHardwarePropertyServiceRestarted) {
            stopAudio();
            break;
        }
    }
    sendEventToBlood(2, 0);
};

static bool read32(AudioObjectID id, const AudioObjectPropertyAddress *p, UInt32 *v) {
    UInt32 size = sizeof(*v);
    return AudioObjectGetPropertyData(id, p, 0, NULL, &size, v) == noErr && size == sizeof(*v);
}

static void detach(void) {
    if (!watching) return;
    AudioObjectRemovePropertyListenerBlock(watching, &mute, dispatch_get_main_queue(), changed);
    AudioObjectRemovePropertyListenerBlock(watching, &alive, dispatch_get_main_queue(), changed);
    AudioObjectRemovePropertyListenerBlock(watching, &name, dispatch_get_main_queue(), changed);
    watching = 0;
}

void stopAudio(void) {
    detach();
    if (systemWatch) {
        AudioObjectRemovePropertyListenerBlock(systemID, &current, dispatch_get_main_queue(), changed);
        AudioObjectRemovePropertyListenerBlock(systemID, &restarted, dispatch_get_main_queue(), changed);
    }
    systemWatch = false;
}

uint32_t mk_device(void) {
    if (preview) return 77;
    if (!systemWatch) {
        systemWatch = !AudioObjectAddPropertyListenerBlock(systemID, &current, dispatch_get_main_queue(), changed);
        if (systemWatch && AudioObjectAddPropertyListenerBlock(systemID, &restarted, dispatch_get_main_queue(), changed))
            stopAudio();
    }
    UInt32 id = 0;
    return systemWatch && read32(systemID, &current, &id) ? id : UINT32_MAX;
}

static bool writable(AudioObjectID device) {
    Boolean canSet = false;
    return AudioObjectHasProperty(device, &mute) &&
        !AudioObjectIsPropertySettable(device, &mute, &canSet) && canSet;
}

int32_t previewValue;
int32_t mk_read(uint32_t device) {
    if (preview) { deviceName = @"MacBook Pro Microphone"; return previewValue; }
    if (watching != device) detach();
    deviceName = device == 0 ? @"No input selected" : @"Unknown input";
    if (!device || device == UINT32_MAX) return -1;
    CFStringRef label = NULL;
    UInt32 size = sizeof(label);
    if (!AudioObjectGetPropertyData(device, &name, 0, NULL, &size, &label) && label)
        deviceName = CFBridgingRelease(label);
    if (!writable(device)) { detach(); return -2; }
    if (!watching) {
        watching = device;
        if (AudioObjectAddPropertyListenerBlock(device, &mute, dispatch_get_main_queue(), changed) ||
            AudioObjectAddPropertyListenerBlock(device, &alive, dispatch_get_main_queue(), changed)) {
            detach();
            return -1;
        }
        AudioObjectAddPropertyListenerBlock(device, &name, dispatch_get_main_queue(), changed);
    }
    UInt32 live = 0, value = 0;
    if (!read32(device, &alive, &live) || !live || !read32(device, &mute, &value) || value > 1)
        return -1;
    return (int32_t)value;
}

bool mk_write(uint32_t device, uint32_t value) {
    UInt32 old = 0;
    if (preview || readOnly || !device || device != watching || value > 1 || !writable(device) ||
        !read32(device, &mute, &old) || old != (1 - value) || mk_device() != device) return false;
    return !AudioObjectSetPropertyData(device, &mute, 0, NULL, sizeof(value), &value);
}

void mk_recheck(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        sendEventToBlood(2, 0);
    });
}
