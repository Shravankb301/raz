// For the synthetic benchmark build and its independent HAL reader only.
// Refuse physical inputs, unidentified devices, active system defaults,
// ambiguous matches and Loopback devices other than our isolated pass-thru.
#pragma once
#import "virtual_device.h"

static AudioDeviceID benchmarkDevice(NSString *route) {
    bool blackhole=[route isEqual:@"blackhole"];
    if(!blackhole && ![route isEqual:@"loopback"]) return 0;
    AudioDeviceID ids[512], match=0;
    UInt32 size=sizeof ids;
    AudioObjectPropertyAddress prop={kAudioHardwarePropertyDevices,GLOBAL,0};
    if(AudioObjectGetPropertyData(SYS,&prop,0,NULL,&size,ids)) return 0;
    for(unsigned i=0;i<size/sizeof(ids[0]);i++) {
        AudioDeviceID d=ids[i];
        if(number(d,kAudioDevicePropertyTransportType)!=kAudioDeviceTransportTypeVirtual) continue;
        NSString *uid=stringProperty(d,kAudioDevicePropertyDeviceUID);
        NSString *vendor=stringProperty(d,kAudioObjectPropertyManufacturer);
        NSString *name=stringProperty(d,kAudioObjectPropertyName);
        if(blackhole) {
            if(![uid isEqual:@"BlackHole2ch_UID"] || ![name isEqual:@"BlackHole 2ch"] ||
               ![vendor isEqual:@"Existential Audio Inc."]) continue;
        } else if(![uid hasPrefix:@"com.rogueamoeba.Loopback::"] ||
                  ![vendor isEqual:@"Rogue Amoeba Software, Inc."] ||
                  ![name isEqual:@"RAZ Test Pass-Thru"]) continue;
        if(match || d==number(SYS,kAudioHardwarePropertyDefaultInputDevice) ||
           d==number(SYS,kAudioHardwarePropertyDefaultOutputDevice) ||
           d==number(SYS,kAudioHardwarePropertyDefaultSystemOutputDevice)) return 0;
        if(fmt(d,INPUT).mChannelsPerFrame!=2 || fmt(d,OUTPUT).mChannelsPerFrame!=2) return 0;
        match=d;
    }
    return match;
}
