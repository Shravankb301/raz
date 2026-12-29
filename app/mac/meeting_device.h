#pragma once
#import "virtual_device.h"
#import "meeting_protocol.h"

// Core Audio may expose a single browser client for several tabs. Reject a
// second input on that process, even if the Direct driver has just one reader.
// Called on the control path only, never in a render callback.
static inline bool sourceRouteMatches(AudioDeviceID source, AudioDeviceID initialDefault,
                                      AudioDeviceID currentDefault, AudioDeviceID direct) {
    return source && initialDefault && currentDefault == initialDefault &&
        (source == initialDefault || initialDefault == direct);
}

static inline bool onlyMeetingInput(AudioDeviceID device,const AudioDeviceID *inputs,UInt32 bytes) {
    return device && inputs && bytes==sizeof(*inputs) && inputs[0]==device;
}
static inline bool meetingInputVerified(AudioDeviceID device,pid_t pid) {
    if(!device || pid<=0)return false;
    AudioObjectID process=translate(kAudioHardwarePropertyTranslatePIDToProcessObject,&pid,sizeof pid);
    if(!process || !number(process,kAudioProcessPropertyIsRunningInput))return false;
    AudioObjectPropertyAddress address={kAudioProcessPropertyDevices,INPUT,0};
    AudioDeviceID inputs[2]={0};
    UInt32 bytes=sizeof inputs;
    return AudioObjectGetPropertyData(process,&address,0,NULL,&bytes,inputs)==noErr &&
           onlyMeetingInput(device,inputs,bytes);
}
static AudioDeviceID meetingDevice(void) {
    CFStringRef key=CFSTR(RAZ_CALL_UID);
    AudioDeviceID d=translate(kAudioHardwarePropertyTranslateUIDToDevice,&key,sizeof key);
    if(!d || number(d,kAudioDevicePropertyTransportType)!=kAudioDeviceTransportTypeVirtual ||
       ![stringProperty(d,kAudioObjectPropertyName) isEqual:@RAZ_CALL_NAME] ||
       ![stringProperty(d,kAudioObjectPropertyManufacturer) isEqual:@"RAZ"])return 0;
    return d;
}
static RAZStatus meetingStatus(AudioDeviceID d) {
    RAZStatus s={0};
    CFDataRef bytes=NULL;
    if(!d || get(d,RAZInfo,GLOBAL,&bytes,sizeof bytes) || !bytes)return s;
    if(CFGetTypeID(bytes)==CFDataGetTypeID() && CFDataGetLength(bytes)==sizeof s)
        memcpy(&s,CFDataGetBytePtr(bytes),sizeof s);
    CFRelease(bytes);
    return s.version==RAZVersion?s:(RAZStatus){0};
}
static inline bool meetingWrite(AudioDeviceID d,const RAZPacket *packet) {
    CFDataRef bytes=CFDataCreate(NULL,(const UInt8 *)packet,sizeof *packet);
    if(!bytes)return false;
    OSStatus err=AudioObjectSetPropertyData(d,&(AudioObjectPropertyAddress){RAZPush,GLOBAL,0},
                                              0,NULL,sizeof bytes,&bytes);
    CFRelease(bytes);
    return err==noErr;
}
