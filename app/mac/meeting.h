#pragma once
#import "meeting_device.h"

static AudioDeviceID callDevice;
static RAZStatus approvedCall,callSession;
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
        if(valid) {
            a.messageText=@"Allow this app to receive room audio?";
            a.informativeText=[NSString stringWithFormat:
                @"%@\nProcess %u\n\nCheck the app and close other microphone tabs. Browsers can share a single audio process across tabs. This app can record or send audio. RAZ starts muted and reads your mic until stopped.",@(path),s.pid];
            [a addButtonWithTitle:@"Cancel"];
            [a addButtonWithTitle:@"Start muted"];
        } else if(identified) {
            a.messageText=@"Check the other microphone inputs";
            a.informativeText=@"RAZ could not verify that this app uses only RAZ Direct. Mute your call, close other microphone tabs and reselect RAZ Direct in the call. A physical input bypasses F5.";
        } else {
            a.messageText=!ready?@"RAZ Direct driver required":
                s.readers>1?@"More than one mic client":@"Select RAZ Direct in your call first";
            a.informativeText=!ready?@"Install the RAZ Direct driver included with this build. Keep your physical microphone selected in Mac Sound settings.":
                @"Close other apps and tabs using the mic. Choose RAZ Direct in Zoom or Meet, join computer audio, then click Connect again. Leave your Mac input on your physical mic.";
        }
        [a beginSheetModalForWindow:settings completionHandler:^(NSModalResponse result) {
            pairing=false;
            if(!valid || result!=NSAlertSecondButtonReturn || bridge)return;
            approvedCall=s;
            sendEventToBlood(207,0);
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
