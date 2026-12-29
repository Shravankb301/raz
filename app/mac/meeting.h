#pragma once
#import "meeting_device.h"

static AudioDeviceID callDevice;
static RAZStatus approvedCall,callSession;
static AudioDeviceID approvedMic;
static NSString *approvedUID;
static bool approvedUnmute;

bool mk_direct_default(uint32_t device) {
    if (preview) {
        extern uint32_t previewDevice;
        return device == 79 && previewDevice == device;
    }
    return device && device == meetingDevice() &&
        device == number(SYS,kAudioHardwarePropertyDefaultInputDevice);
}

// Only offer a unique built-in input. Never pick an external or virtual
// device on the user's behalf, even if it has a working mute control.
static AudioDeviceID builtInMic(void) {
    UInt32 count = mk_scan();
    if (!mk_complete()) return 0;
    AudioDeviceID mic = 0;
    for (UInt32 i = 0; i < count; i++) {
        AudioDeviceID candidate = mk_at(i);
        if (number(candidate,kAudioDevicePropertyTransportType) != kAudioDeviceTransportTypeBuiltIn) continue;
        if (mic) return 0;
        mic = candidate;
    }
    return mic;
}
bool mk_direct_toggle(uint32_t direct, uint32_t mic, uint64_t epoch, bool muted) {
    if (preview) {
        extern int32_t previewValue;
        if (!mk_direct_default(direct) || mic!=77 || epoch!=77 || previewValue!=muted || readOnly) return false;
        previewValue=!muted;
        return true;
    }
    if (!mk_direct_default(direct) || builtInMic()!=mic || !mic ||
        mk_read(mic)!=muted || !epoch || mk_epoch(mic)!=epoch) return false;
    NSString *identity=watchedInputUID(mic);
    return mk_direct_default(direct) && setMeetingMute(mic,identity,!muted);
}

static bool meetingMatches(RAZStatus s,RAZStatus ticket) {
    return s.readers==1 && s.client && s.callback==s.client && s.pid &&
        s.client==ticket.client && s.pid==ticket.pid && s.epoch==ticket.epoch;
}
static bool driverReady(void) {
    // Older developmental builds used shared input buffers. Never send
    // room data to those builds, even if the device happens to be listed.
    NSDictionary *info=[NSDictionary dictionaryWithContentsOfFile:
        @"/Library/Audio/Plug-Ins/HAL/RAZDirect.driver/Contents/Info.plist"];
    return [info[@"CFBundleIdentifier"] isEqual:@"com.shravankb301.raz.direct.driver"] &&
           [info[@"CFBundleVersion"] isEqual:@"3"];
}
void mk_vm_meeting(void) {
    if(pairing || preview || readOnly || fixtureRun || bridge)return;
    pairing=true;
    dispatch_async(dispatch_get_main_queue(),^{
        AudioDeviceID d=meetingDevice();
        RAZStatus s=meetingStatus(d);
        char path[PROC_PIDPATHINFO_MAXSIZE]={0};
        NSAlert *a=[NSAlert new];
        bool ready=d && driverReady() && s.version;
        bool identified=ready && meetingMatches(s,s) && proc_pidpath(s.pid,path,sizeof path)>0;
        bool valid=identified && meetingInputVerified(d,s.pid);
        bool fallback=valid && mk_direct_default(d);
        AudioDeviceID mic=fallback ? builtInMic() : 0;
        int32_t state=mic ? mk_read(mic) : -1;
        NSString *uid=mic ? watchedInputUID(mic) : nil;
        NSString *name=mic ? stringProperty(mic,kAudioObjectPropertyName) : nil;
        if(fallback && (!uid.length || !name.length || state<0)) {
            valid=false;
            a.messageText=@"Built-in microphone unavailable";
            a.informativeText=@"RAZ Direct needs one built-in microphone with a verified mute control. You can also select an unmuted physical microphone in Sound settings.";
        } else if(valid) {
            a.messageText=@"Allow this app to receive room audio?";
            a.informativeText=[NSString stringWithFormat:
                @"%@\nProcess %u\n\nCheck the app and close other microphone tabs. Browsers can share a single audio process across tabs. This app can record or send audio. RAZ starts muted and reads your mic until stopped.",@(path),s.pid];
            if(fallback) {
                NSString *detail=state==1 ? @"RAZ will unmute this mic until the session ends. Other apps can hear it." : @"RAZ will read this mic throughout the session.";
                a.informativeText=[a.informativeText stringByAppendingFormat:@"\n\nSource: %@. %@",name,detail];
            }
            [a addButtonWithTitle:@"Cancel"];
            [a addButtonWithTitle:state==1 ? @"Unmute mic and start room muted" : @"Start muted"];
        } else if(identified) {
            a.messageText=@"Check the other microphone inputs";
            a.informativeText=@"RAZ could not verify that this app uses only RAZ Direct. Mute your call, close other microphone tabs and reselect RAZ Direct in the call. A physical input bypasses F5.";
        } else {
            a.messageText=!ready?@"RAZ Direct driver required":
                s.readers>1?@"More than one mic client":@"Select RAZ Direct in your call first";
            a.informativeText=!ready?@"Install the RAZ Direct driver included with this build.":
                @"Close other apps and tabs using the mic. Disconnect and rejoin computer audio with RAZ Direct selected in Zoom or Meet, then click Connect again.";
        }
        [a beginSheetModalForWindow:settings completionHandler:^(NSModalResponse result) {
            pairing=false;
            if(!valid || result!=NSAlertSecondButtonReturn || bridge)return;
            approvedCall=s;
            approvedMic=mic;
            approvedUID=uid;
            approvedUnmute=state==1;
            sendEventToBlood(207,0);
            approvedMic=0;
            approvedUID=nil;
            approvedUnmute=false;
            approvedCall=(RAZStatus){0};
        }];
    });
}
static bool meetingCurrent(void) {
    return callDevice && meetingMatches(meetingStatus(callDevice),callSession) &&
           meetingInputVerified(callDevice,callSession.pid);
}
static bool startMeeting(void) {
    AudioDeviceID d=meetingDevice();
    RAZStatus s=meetingStatus(d);
    if(!driverReady() || !meetingMatches(s,approvedCall) || !meetingInputVerified(d,s.pid))return false;
    callDevice=d;
    callSession=s;
    return true;
}
static bool meetingPacket(const float *samples) {
    RAZPacket packet={.client=callSession.client,.epoch=callSession.epoch};
    if(samples) {
        packet.frames=RAZFrames;
        memcpy(packet.pcm,samples,sizeof packet.pcm);
    }
    return meetingWrite(callDevice,&packet);
}
