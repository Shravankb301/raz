#pragma once
#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#include <stdatomic.h>
#include <unistd.h>
#include <signal.h>
#include <math.h>

#define SYS kAudioObjectSystemObject
#define GLOBAL kAudioObjectPropertyScopeGlobal
#define INPUT kAudioObjectPropertyScopeInput
#define OUTPUT kAudioObjectPropertyScopeOutput
#define RAZ_UID @"com.shravankb301.raz.virtual.mic.v1"
#define MICNAME @"RAZ Virtual Microphone"
static bool check(OSStatus status, const char *label) {
    if (!status) return true;
    fprintf(stderr,"%s: %d (%c%c%c%c)\n",label,status,(status>>24)&255,(status>>16)&255,(status>>8)&255,status&255);
    return false;
}
static OSStatus get(AudioObjectID obj, UInt32 prop, UInt32 scope, void *data, UInt32 size) {
    return AudioObjectGetPropertyData(obj,&(AudioObjectPropertyAddress){prop,scope,0},0,NULL,&size,data);
}
static UInt32 number(AudioObjectID obj, UInt32 prop) {
    UInt32 value=0;
    get(obj,prop,GLOBAL,&value,sizeof value);
    return value;
}
static AudioObjectID translate(UInt32 prop, const void *key, UInt32 size) {
    AudioObjectID idn=0; UInt32 bytes=sizeof idn;
    AudioObjectGetPropertyData(SYS,&(AudioObjectPropertyAddress){prop,GLOBAL,0},size,key,&bytes,&idn);
    return idn;
}
static AudioDeviceID findMic(void) {
    CFStringRef key=(__bridge CFStringRef)RAZ_UID;
    return translate(kAudioHardwarePropertyTranslateUIDToDevice,&key,sizeof key);
}
static AudioStreamBasicDescription fmt(AudioDeviceID dev, UInt32 scope) {
    AudioStreamBasicDescription f={0};
    if (dev) get(dev,kAudioDevicePropertyStreamFormat,scope,&f,sizeof f);
    return f;
}
static NSString *stringProperty(AudioObjectID obj,UInt32 sel) {
    CFStringRef s=NULL;
    if(!obj || get(obj,sel,GLOBAL,&s,sizeof s)) return nil;
    return CFBridgingRelease(s);
}
