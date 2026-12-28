// Test process only. No fallback to the system microphone.
#import <AVFoundation/AVFoundation.h>
#import "../app/mac/virtual_device.h"
#import "bench-route.h"
#import "meeting_device.h"
enum { MaxCapture=48000*30 };
static float captured[MaxCapture];
// Pair each callback's exclusive end sample with its arrival time. The
// test process reads this bounded array only after stopping the IOProc.
static uint64_t arrivals[65536][2];
static _Atomic unsigned capturedCount, callbackCount;
static volatile sig_atomic_t done;
static void stop(int sig) { (void)sig; done=1; }
static void waitms(int ms) {
    @autoreleasepool {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:ms/1000.0]];
    }
}
static OSStatus inputIO(AudioDeviceID dev,const AudioTimeStamp *now,const AudioBufferList *in,
    const AudioTimeStamp *it,AudioBufferList *out,const AudioTimeStamp *ot,void *ctx) {
    (void)dev;(void)now;(void)out;(void)it;(void)ot;(void)ctx;
    if(in->mNumberBuffers && in->mBuffers[0].mData && in->mBuffers[0].mNumberChannels) {
        uint64_t t=clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
        unsigned stride=in->mBuffers[0].mNumberChannels;
        const float *pcm=in->mBuffers[0].mData;
        unsigned n=MIN(MaxCapture-capturedCount,(unsigned)(in->mBuffers[0].mDataByteSize/sizeof(float)/stride));
        for(unsigned i=0;i<n;i++) captured[capturedCount+i]=pcm[i*stride];
        capturedCount+=n;
        unsigned index=atomic_fetch_add(&callbackCount,1);
        if(index<65536) {
            arrivals[index][0]=capturedCount;
            arrivals[index][1]=t;
        }
    }
    return noErr;
}
// No fallback to any physical or default input.
static bool receive(NSString *dest,NSString *route) {
    bool meeting=[route isEqual:@"meeting"];
    AudioDeviceID dev=meeting?meetingDevice():route?benchmarkDevice(route):findMic();
    if(meeting && meetingStatus(dev).readers)return false;
    if(!dev) return false;
    AVCaptureDevice *av=[AVCaptureDevice deviceWithUniqueID:stringProperty(dev,kAudioDevicePropertyDeviceUID)];
    if(!av.connected || ![av hasMediaType:AVMediaTypeAudio] ||
       (!route && ![stringProperty(dev,kAudioObjectPropertyName) isEqual:MICNAME])) return false;
    AudioStreamBasicDescription f=fmt(dev,INPUT);
    if(f.mChannelsPerFrame!=(route&&!meeting?2:1) || f.mBitsPerChannel!=32 ||
       f.mFormatID!=kAudioFormatLinearPCM || !(f.mFormatFlags&kAudioFormatFlagIsFloat)) return false;
    AudioDeviceIOProcID client=NULL;
    if(!check(AudioDeviceCreateIOProcID(dev,inputIO,NULL,&client),"receiver create")) return false;
    UInt32 previous=number(dev,kAudioDevicePropertyBufferFrameSize);
    AudioObjectPropertyAddress size={kAudioDevicePropertyBufferFrameSize,GLOBAL,0};
    UInt32 shortBuffer=32;
    bool tune=[NSProcessInfo.processInfo.environment[@"RAZ_READER_FRAMES"] isEqual:@"32"];
    if(tune && (!previous || dev==number(SYS,kAudioHardwarePropertyDefaultInputDevice) ||
        AudioObjectSetPropertyData(dev,&size,0,NULL,sizeof shortBuffer,&shortBuffer))) {
        AudioDeviceDestroyIOProcID(dev,client);
        return false;
    }
    bool ok=check(AudioDeviceStart(dev,client),"receiver start");
    for(int i=0;ok && !atomic_load(&callbackCount) && !done && i<300;i++) waitms(10);
    printf("RECEIVING pid=%d rate=%u blocks=%u avfoundation=connected inputFrames=%u outputFrames=%u\n",getpid(),
           (unsigned)f.mSampleRate,atomic_load(&callbackCount),
           number(dev,kAudioDevicePropertyBufferFrameSize),
           number(number(SYS,kAudioHardwarePropertyDefaultOutputDevice),kAudioDevicePropertyBufferFrameSize));
    unsigned sent=0;
    FILE *file=fopen(dest.fileSystemRepresentation,"wbx");
    for(int i=0;file && ok && !done && i<5000;i++) {
        unsigned n=atomic_load(&capturedCount);
        if(n>sent) {
            ok=fwrite(captured+sent,sizeof(float),n-sent,file)==n-sent && !fflush(file);
            sent=n;
        }
        waitms(5);
    }
    AudioDeviceStop(dev,client);
    if(tune && number(dev,kAudioDevicePropertyBufferFrameSize)==shortBuffer)
        ok=check(AudioObjectSetPropertyData(dev,&size,0,NULL,sizeof previous,&previous),"restore frames") && ok;
    AudioDeviceDestroyIOProcID(dev,client);
    if([[NSFileManager defaultManager] fileExistsAtPath:@"benchmark"] && callbackCount<=65536)
        ok=ok && [[NSData dataWithBytes:arrivals length:callbackCount*sizeof(arrivals[0])]
                  writeToFile:@"received.times" atomically:YES];
    printf("RECEIVED blocks=%u samples=%u\n",atomic_load(&callbackCount),capturedCount);
    return file && fclose(file)==0 && ok && sent;
}
int main(int argc,const char **argv) {
    @autoreleasepool {
        signal(SIGTERM,stop); signal(SIGINT,stop);
        setbuf(stdout,NULL);
        if(argc==2 && !strcmp(argv[1],"--status")) {
            printf("device=%u default=%s name=%s\n",findMic(),stringProperty(number(SYS,kAudioHardwarePropertyDefaultInputDevice),kAudioDevicePropertyDeviceUID).UTF8String ?: "-",stringProperty(findMic(),kAudioObjectPropertyName).UTF8String ?: "-");
            return 0;
        }
        return (argc==3 || argc==4) && !strcmp(argv[1],"--receive") &&
               receive(@(argv[2]),argc==4?@(argv[3]):nil) ? 0 : 1;
    }
}
