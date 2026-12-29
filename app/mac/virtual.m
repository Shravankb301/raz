#import "platform.h"
#import "virtual_device.h"
#import "room_clock.h"
#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <AVFoundation/AVFoundation.h>
#import <Carbon/Carbon.h>
#import <Speech/Speech.h>
#include <mach/mach_time.h>

static volatile sig_atomic_t done;
static void stop(int sig) { (void)sig; done=1; }
static void waitms(int ms) {
    @autoreleasepool {
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:ms/1000.0]];
    }
}
extern uint64_t mk_vm_begin(bool lowLatency);
extern void mk_vm_end(uint64_t handle);
extern uint32_t mk_vm_route(uint64_t handle,uint32_t action,const void *src,size_t bytes,
                          void *room,size_t roomBytes,void *local,size_t localBytes);

enum { Samples=160, Bytes=320, Capacity=32768 };
enum { Tick, Down, Up, Fault, Reset, HeldUp };
static AudioDeviceID outputDevice,aggregate;
static AudioDeviceIOProcID sender;
static AudioObjectID tapID;
static NSUUID *tapUUID;
static uint32_t outputRate;
static AudioObjectID senderID;
static _Atomic bool failed;
static _Atomic unsigned produced,consumed;
static float fifo[Capacity];
static _Atomic unsigned generation;
static unsigned tags[Capacity];
static uint64_t deadlines[Capacity];
static RoomClock roomClock;
static bool guarded;
static _Atomic unsigned mode;

static uint64_t bridge;

static bool fixtureRun;
static _Atomic unsigned openGeneration;
static _Atomic unsigned callbackCount;
static double nsPerTick;

static uint64_t nanos(void) { return (uint64_t)(mach_absolute_time()*nsPerTick); }
static void stopAt(const char *file,int line) {
    if(!atomic_load(&failed)) fprintf(stderr,"Route stopped: %s:%d mode=%u\n",file,line,atomic_load(&mode));
    atomic_store(&failed,true);
    atomic_store(&mode,0);
}
#define halt() stopAt(__FILE__,__LINE__)
static bool roomOpen(unsigned token) {
    return token && token==atomic_load(&openGeneration) && !atomic_load(&failed) &&
           token==atomic_load(&generation);
}
#import "direct.h"
#ifdef RAZ_COMPARE
#import "bench-route.h"
static NSString *benchRoute;
#endif
static bool verified(void) {
    if(callDevice) return guarded && meetingCurrent();
    if(directFD>=0) return guarded && connected(directFD);
#ifdef RAZ_COMPARE
    if(benchRoute) return fixtureRun && outputDevice && outputDevice==benchmarkDevice(benchRoute) &&
        fmt(outputDevice,OUTPUT).mSampleRate==outputRate;
#endif
    if(!aggregate || aggregate!=findMic() ||
       number(SYS,kAudioHardwarePropertyDefaultOutputDevice)!=outputDevice ||
       fmt(outputDevice,OUTPUT).mSampleRate!=outputRate) return false;
    CATapDescription * __unsafe_unretained raw=nil;
    if(get(tapID,kAudioTapPropertyDescription,GLOBAL,&raw,sizeof raw) || !raw) return false;
    CATapDescription *d=CFBridgingRelease((__bridge CFTypeRef)raw);
    return [d.UUID isEqual:tapUUID] && !d.isExclusive && d.isMuted==CATapMuted &&
           [d.processes isEqual:@[@(senderID)]] && fmt(aggregate,INPUT).mChannelsPerFrame==1;
}

// Single producer and single consumer. Never lock, allocate, wait or
// enter Blood from this IOProc. Old packets expire on each press.
static OSStatus outputIO(AudioDeviceID dev,const AudioTimeStamp *now,const AudioBufferList *in,
    const AudioTimeStamp *it,AudioBufferList *out,const AudioTimeStamp *ot,void *ctx) {
    (void)dev;(void)now;(void)in;(void)it;(void)ot;(void)ctx;
    unsigned rd=atomic_load_explicit(&consumed,memory_order_relaxed);
    unsigned wr=atomic_load_explicit(&produced,memory_order_acquire);
    unsigned ready=0;
    uint64_t time=guarded ? nanos() : 0;
    for(UInt32 i=0;i<out->mNumberBuffers;i++){
        AudioBuffer b=out->mBuffers[i];
        if(!b.mData || !b.mNumberChannels) continue;
        float *p=b.mData;
        unsigned n=b.mDataByteSize/(sizeof(float)*b.mNumberChannels);
        ready=MIN(n,wr-rd);
        if(guarded) ready=readyFrames(rd,ready,Capacity,tags,deadlines,atomic_load(&generation),time);
        for(unsigned j=0;j<n;j++){
            unsigned k=(rd+j)%Capacity;
            float value= j<ready && roomOpen(tags[k]) ? fifo[k] : 0;
            for(unsigned c=0;c<b.mNumberChannels;c++) *p++=value;
        }
    }
    atomic_store_explicit(&consumed,rd+ready,memory_order_release);
    atomic_fetch_add(&callbackCount,1);
    return noErr;
}
static bool pushFrame(const int16_t *pcm,unsigned token,uint64_t deadline) {
    unsigned wr=atomic_load_explicit(&produced,memory_order_relaxed);
    unsigned rd=atomic_load_explicit(&consumed,memory_order_acquire);
    unsigned count=outputRate/100;
    if(wr-rd+count > MIN(Capacity,outputRate/10)) { halt(); return false; }
    for(unsigned j=0;j<count;j++){
        unsigned k=(wr+j)%Capacity;
        double pos=(double)j*Samples/count;
        unsigned left=(unsigned)pos, right=MIN(left+1,Samples-1);
        fifo[k]=(float)((pcm[left]+(pcm[right]-pcm[left])*(pos-left))/32768.);
        tags[k]=token;
        deadlines[k]=deadline;
    }
    atomic_store_explicit(&produced,wr+count,memory_order_release);
    return true;
}

// Request a shorter render cycle for the RAZ IOProc. Leave the caller's
// input buffers alone. Keep the negotiated default on unsupported devices.
static const AudioObjectPropertyAddress frameSize={kAudioDevicePropertyBufferFrameSize,GLOBAL,0};
static UInt32 originalFrames,requestedFrames;
static void tuneRenderCycle(void) {
    // Bound the wakeup rate on 88.2/96/192 kHz outputs. Never increase
    // an already short cycle or request a size outside the device range.
    UInt32 frames=32;
    for(UInt32 rate=48000;rate<outputRate;rate*=2) frames*=2;
    UInt32 current=number(outputDevice,frameSize.mSelector);
    AudioValueRange range={0};
    Boolean writable=false;
    if(current<=frames || AudioObjectIsPropertySettable(outputDevice,&frameSize,&writable) || !writable ||
       get(outputDevice,kAudioDevicePropertyBufferFrameSizeRange,GLOBAL,&range,sizeof range)) return;
    UInt32 target=MAX(frames,range.mMinimum);
    if(target>=current || target>range.mMaximum) return;
    if(!AudioObjectSetPropertyData(outputDevice,&frameSize,0,NULL,sizeof target,&target)) {
        originalFrames=current;
        requestedFrames=target;
    }
}

static void restoreRenderCycle(void) {
    if(originalFrames && number(outputDevice,frameSize.mSelector)==requestedFrames)
        AudioObjectSetPropertyData(outputDevice,&frameSize,0,NULL,sizeof originalFrames,&originalFrames);
    originalFrames=requestedFrames=0;
}

static bool publish(bool lowLatency,bool link,bool meeting) {
    guarded=!lowLatency;
    roomClock=(RoomClock){0};
    if(link) {
        if(lowLatency || (!fixtureRun && findMic()) || !startDirect(meeting)) return false;
        bridge=mk_vm_begin(false);
        return bridge!=0;
    }
    if(findMic()) { fprintf(stderr,"RAZ device already present. Quit other instances first.\n"); return false; }
    outputDevice=number(SYS,kAudioHardwarePropertyDefaultOutputDevice);
#ifdef RAZ_COMPARE
    // Only the disposable benchmark build can send synthetic blocks to
    // the two allowlisted virtual drivers. Neither is owned by RAZ.
    if(!fixtureRun) return false;
    benchRoute=NSProcessInfo.processInfo.environment[@"RAZ_BENCH_ROUTE"];
    if(benchRoute) outputDevice=benchmarkDevice(benchRoute);
#endif
    AudioStreamBasicDescription f=fmt(outputDevice,OUTPUT);
    outputRate=(unsigned)f.mSampleRate;
    if(!outputDevice || f.mBitsPerChannel!=32 || !(f.mFormatFlags&kAudioFormatFlagIsFloat) ||
       f.mFormatID!=kAudioFormatLinearPCM || outputRate<16000 || outputRate>192000 || outputRate%100)
        return false;
    tuneRenderCycle();
    if(!check(AudioDeviceCreateIOProcID(outputDevice,outputIO,NULL,&sender),"sender create") ||
       !check(AudioDeviceStart(outputDevice,sender),"sender start")) return false;
#ifdef RAZ_COMPARE
    if(benchRoute) {
        if(outputRate!=48000 || !verified()) return false;
        bridge=mk_vm_begin(lowLatency);
        printf("READY route=%s outputRate=%u\n",benchRoute.UTF8String,outputRate);
        return bridge!=0;
    }
#endif
    pid_t pid=getpid();
    for(int i=0;i<100 && !senderID;i++){
        senderID=translate(kAudioHardwarePropertyTranslatePIDToProcessObject,&pid,sizeof pid);
        if(!senderID) usleep(10000);
    }
    if(!senderID) return false;
    tapUUID=NSUUID.UUID;
    CATapDescription *d=[[CATapDescription alloc] initMonoMixdownOfProcesses:@[@(senderID)]];
    d.UUID=tapUUID; d.name=@"RAZ Room Output"; d.privateTap=NO; d.muteBehavior=CATapMuted;
    if(@available(macOS 26.0,*)) d.processRestoreEnabled=NO;
    if(!check(AudioHardwareCreateProcessTap(d,&tapID),"create self tap")) return false;
    NSDictionary *spec=@{@kAudioAggregateDeviceNameKey:MICNAME,@kAudioAggregateDeviceUIDKey:RAZ_UID,
           @kAudioAggregateDeviceIsPrivateKey:@NO,
           @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:tapUUID.UUIDString}]};
    if(!check(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)spec,&aggregate),"publish")) return false;
    // Device enumeration and the tap description can settle after the
    // first stream format arrives. No input is open while waiting.
    for(int i=0;i<100 && !verified();i++) usleep(20000);
    if(!verified()) {
        fprintf(stderr,"Route readback failed (published=%d channels=%u output=%d rate=%d)\n",
            aggregate==findMic(),fmt(aggregate,INPUT).mChannelsPerFrame,
            number(SYS,kAudioHardwarePropertyDefaultOutputDevice)==outputDevice,
            fmt(outputDevice,OUTPUT).mSampleRate==outputRate);
        return false;
    }
    bridge=mk_vm_begin(lowLatency);
    if(fixtureRun) printf("READY pid=%d source=%u outputRate=%u inputRate=%g uid=%s\n",
           pid,senderID,outputRate,fmt(aggregate,INPUT).mSampleRate,RAZ_UID.UTF8String);
    return bridge!=0;
}
static void unpublish(void) {
    atomic_store(&failed,true);
    if(sender) {
        AudioDeviceStop(outputDevice,sender);
        AudioDeviceDestroyIOProcID(outputDevice,sender);
        sender=NULL;
    }
    restoreRenderCycle();
    if(bridge) { mk_vm_end(bridge); bridge=0; }
    if(aggregate) { check(AudioHardwareDestroyAggregateDevice(aggregate),"destroy input"); aggregate=0; }
    if(tapID) { check(AudioHardwareDestroyProcessTap(tapID),"destroy self tap"); tapID=0; }
}

static _Atomic uint64_t session;
static void reportMode(void);
static void localAudio(const int16_t *pcm,unsigned bytes,unsigned state);
static NSMutableData *localFixture;
// Source blocks arrive every 10 ms. Only the room buffer goes to Core Audio.
static bool routeBlock(unsigned action,const void *pcm,unsigned token) {
    if(atomic_load(&failed)) return false;
    uint64_t arrival=guarded ? nanos() : 0;
    int16_t room[Samples]={0},local[Samples*33]={0};
    uint32_t r=mk_vm_route(bridge,action==HeldUp?Up:action,pcm,Bytes,room,sizeof room,local,sizeof local);
    unsigned state=r&255, bytes=r>>8;
    if(!state || (action==HeldUp && state==2) || bytes>sizeof local || bytes%Bytes) { halt(); return false; }
    // Wake the notch on transitions only. The watchdog is a backup,
    // never a prerequisite for a tap, hold or audio frame.
    if(atomic_exchange(&mode,state)!=state) {
        uint64_t stamp=session;
        dispatch_async(dispatch_get_main_queue(),^{
            if(stamp==session && !failed) reportMode();
        });
    }
    if(!fixtureRun && !failed) localAudio(local,bytes,state);
    else if(fixtureRun && bytes) [localFixture appendBytes:local length:bytes];
    // In live mode the HAL itself fills underruns with zero. Avoid
    // building a backlog of silence during warm-up and long muted holds.
    if(state!=2 || action!=Tick) {
        roomClock=(RoomClock){0};
        return !delivery || deliver(NULL,0,0);
    }
    uint64_t deadline=guarded ? roomDeadline(&roomClock,arrival) : 0;
    return delivery ? deliver(room,token,deadline) : pushFrame(room,token,deadline);
}


// Only an explicit session start opens physical input.
static AudioDeviceID physical;
static NSString *physicalUID;
static AudioDeviceID sessionDefault;
static bool restoreMute;
static AudioQueueRef sourceQueue;
static dispatch_queue_t worker;
static _Atomic unsigned edge;
static _Atomic uint64_t heartbeat, lastInput;
static _Atomic int level;
static int16_t partial[Samples];
static unsigned filled;
static bool needReset=true;
static uint64_t lastChange;
static bool pressed;
void mk_vm_key(bool down) {
    if((!sourceQueue && !fixtureRun) || !atomic_load(&mode) || atomic_load(&failed)) return;
    uint64_t now=nanos();
    uint64_t stamp=mk_key_time();
    if(stamp && now>stamp+40000000ull) { halt(); return; }
    if(pressed==down) return;
    if(down) {
        // Prevent packets already queued for the HAL from crossing a new press.
        atomic_store(&openGeneration,0);
        atomic_fetch_add(&generation,1);
        if(callDevice) dispatch_async(delivery,^{
            if(!failed && !meetingPacket(NULL))halt();
        });
    }
    // A stalled source can count fewer than 32 blocks during a physical
    // hold. Do not permit such a release to reopen a muted room.
    unsigned event=down?Down:(now-lastChange>=320000000?HeldUp:Up);
    if((down && lastChange && now-lastChange<300000000) ||
       (!down && now-lastChange<20000000) || atomic_exchange(&edge,event)!=Tick) {
        halt();
        return;
    }
    pressed=down;
    lastChange=now;
}
static bool sourceAllowed(AudioDeviceID device) {
    switch(number(device,kAudioDevicePropertyTransportType)) {
        case kAudioDeviceTransportTypeBuiltIn:
        case kAudioDeviceTransportTypeUSB:
        case kAudioDeviceTransportTypeBluetooth:
        case kAudioDeviceTransportTypeBluetoothLE:
        case kAudioDeviceTransportTypeThunderbolt:
        case kAudioDeviceTransportTypePCI:
            return number(device,kAudioDevicePropertyDeviceIsAlive) && fmt(device,INPUT).mChannelsPerFrame>0;
        default: return false;
    }
}
static bool boundToPhysical(AudioQueueRef q) {
    CFStringRef actual=NULL;
    UInt32 size=sizeof actual;
    if(AudioQueueGetProperty(q,kAudioQueueProperty_CurrentDevice,&actual,&size)!=0 || !actual) return false;
    bool matches=[(__bridge NSString*)actual isEqual:physicalUID];
    CFRelease(actual);
    return matches;
}
static void acceptSamples(const int16_t *data,unsigned count) {
    uint64_t now=nanos();
    uint64_t health=atomic_load(&heartbeat);
    uint64_t prev=atomic_exchange(&lastInput,now);
    // Hardware initialization can block the main thread before a single
    // frame has arrived. A cold or muted gate has nothing to release.
    // Only an active path or pending press can suffer a stale authorization.
    if((atomic_load(&mode)>=2 || atomic_load(&edge)!=Tick) &&
       (!health || (now>health && now-health>95000000) || (prev && now-prev>150000000))) {
        halt(); return;
    }
    while(count && !atomic_load(&failed)) {
        unsigned n=MIN(count,Samples-filled);
        memcpy(partial+filled,data,n*2); count-=n; data+=n; filled+=n;
        if(filled==Samples) {
            int peak=0;
            for(unsigned i=0;i<Samples;i++) peak=MAX(peak,abs((int)partial[i]));
            atomic_store(&level,peak);
            unsigned token=atomic_load(&generation);
            unsigned action=needReset?Reset:atomic_exchange(&edge,Tick);
            needReset=false;
            bool ok=routeBlock(action,partial,token);
            if(ok && action==Up && atomic_load(&mode)==2 && token==atomic_load(&generation))
                atomic_store(&openGeneration,token);
            memset(partial,0,sizeof partial); filled=0;
            if(!ok) halt();
        }
    }
}
static bool sourceRouteCurrent(AudioDeviceID device) {
    AudioDeviceID current=number(SYS,kAudioHardwarePropertyDefaultInputDevice);
    return sourceRouteMatches(device,sessionDefault,current,callDevice);
}

static bool startSource(AudioDeviceID device,NSString *uid) {
    if(!sourceAllowed(device) || !uid.length || ![uid isEqual:stringProperty(device,kAudioDevicePropertyDeviceUID)] ||
       !sourceRouteCurrent(device) || !verified() ||
       [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]!=AVAuthorizationStatusAuthorized) return false;
    physical=device; physicalUID=uid;
    if(approvedUnmute) {
        if(mk_read(device)!=1) return false;
        restoreMute=true;
        if(!setMeetingMute(device,uid,false)) return false;
    }
    if(mk_read(device)!=0) return false;
    worker=dispatch_queue_create("com.shravankb301.raz.voice",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INITIATED,0));
    AudioStreamBasicDescription format={.mSampleRate=16000,.mFormatID=kAudioFormatLinearPCM,
        .mFormatFlags=kLinearPCMFormatFlagIsSignedInteger|kLinearPCMFormatFlagIsPacked,
        .mBytesPerPacket=2,.mFramesPerPacket=1,.mBytesPerFrame=2,.mChannelsPerFrame=1,.mBitsPerChannel=16};
    atomic_store(&openGeneration,0);
    OSStatus err=AudioQueueNewInputWithDispatchQueue(&sourceQueue,&format,0,worker,
        ^(AudioQueueRef q,AudioQueueBufferRef b,const AudioTimeStamp *ts,UInt32 n,const AudioStreamPacketDescription *pd) {
            (void)n;(void)pd;(void)ts;
            @autoreleasepool {
                if(!atomic_load(&failed) && b->mAudioDataByteSize<=b->mAudioDataBytesCapacity)
                    acceptSamples(b->mAudioData,b->mAudioDataByteSize/2);
                memset(b->mAudioData,0,b->mAudioDataBytesCapacity);
                if(!atomic_load(&failed) && AudioQueueEnqueueBuffer(q,b,0,NULL)!=noErr) halt();
            }
        });
    if(!check(err,"audio input")) return false;
    CFStringRef key=(__bridge CFStringRef)uid;
    if(!check(AudioQueueSetProperty(sourceQueue,kAudioQueueProperty_CurrentDevice,&key,sizeof key),"bind input") ||
       !boundToPhysical(sourceQueue)) return false;
    for(int i=0;i<8;i++) {
        AudioQueueBufferRef b=NULL;
        if(AudioQueueAllocateBuffer(sourceQueue,Bytes,&b)!=noErr ||
           AudioQueueEnqueueBuffer(sourceQueue,b,0,NULL)!=noErr) return false;
    }
    atomic_store(&heartbeat,nanos());
    bool ok=check(AudioQueueStart(sourceQueue,NULL),"start microphone");
    atomic_store(&heartbeat,nanos());
    return ok;
}
static void closeSource(void) {
    atomic_store(&failed,true);
    if(sourceQueue) {
        AudioQueueStop(sourceQueue,true);
        AudioQueueDispose(sourceQueue,true);
        dispatch_sync(worker,^{});
        sourceQueue=NULL;
    }
    memset(partial,0,sizeof partial);
}

// Only committed hold samples reach this on-device recognizer. Never start a
// second capture session or add a speech recognizer to the room stream.
static SFSpeechAudioBufferRecognitionRequest *request;
static SFSpeechRecognitionTask *task;
static SFSpeechRecognizer *recognizer;
static uint64_t noteID;
static bool noteOpen, noteFailed;
static NSTimer *watch;
static uint64_t startAt, lastCheck;
static unsigned reported;

double virtualPower(void) {
    int peak=atomic_load(&level);
    return peak && mode==4 ? 20*log10(peak/32768.) : -100;
}

static void localAudio(const int16_t *pcm,unsigned bytes,unsigned state) {
    if(!bytes && !noteOpen) return;
    bool begin=!noteOpen, finish=state!=4;
    noteOpen=!finish;
    uint64_t stamp=atomic_load(&session);
    NSData *copy=[NSData dataWithBytes:pcm length:bytes];
    dispatch_async(dispatch_get_main_queue(),^{
        if(stamp!=session || failed) return;
        if(begin) {
            uint64_t current=++noteID;
            [task cancel];
            request=[SFSpeechAudioBufferRecognitionRequest new];
            request.requiresOnDeviceRecognition=YES;
            request.shouldReportPartialResults=NO;
            request.taskHint=SFSpeechRecognitionTaskHintDictation;
            task=[recognizer recognitionTaskWithRequest:request resultHandler:^(SFSpeechRecognitionResult *result,NSError *error){
                if(!result.isFinal && !error) return;
                dispatch_async(dispatch_get_main_queue(),^{
                    if(current!=noteID || stamp!=session || failed) return;
                    ++noteID;
                    NSString *text=[result.bestTranscription.formattedString
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    bool valid=!request && !error && result.isFinal && text.length;
                    task=nil; request=nil;
                    virtualTranscript(valid ? text : nil);
                });
            }];
            noteFailed=!task;
        }
        if(bytes && request) {
            AVAudioFormat *format=[[AVAudioFormat alloc] initWithCommonFormat:AVAudioPCMFormatInt16
                sampleRate:16000 channels:1 interleaved:YES];
            AVAudioPCMBuffer *buffer=[[AVAudioPCMBuffer alloc] initWithPCMFormat:format frameCapacity:bytes/2];
            if(buffer.int16ChannelData) {
                buffer.frameLength=bytes/2;
                memcpy(buffer.int16ChannelData[0],copy.bytes,bytes);
                [request appendAudioPCMBuffer:buffer];
            } else noteFailed=true;
        }
        if(finish) {
            if(noteFailed) { ++noteID; [task cancel]; task=nil; virtualTranscript(nil); }
            else [request endAudio];
            request=nil;
        }
    });
}

// On a fault, keep the silent public input so a call has less reason to
// fall back to the physical microphone. Only Stop or quit removes it.
void mk_vm_stop(bool keep) {
    [watch invalidate]; watch=nil;
    openGeneration=0;
    closeSource();
    if(restoreMute) {
        restoreMute=false;
        if(mk_read(physical)!=1 && !setMeetingMute(physical,physicalUID,true)) {
            NSAlert *alert=[NSAlert new];
            alert.messageText=@"Check the built-in microphone";
            alert.informativeText=@"RAZ couldn’t confirm that the microphone was muted again. Check its state in Inputs.";
            [alert beginSheetModalForWindow:settings completionHandler:nil];
        }
    }
    closeDirect();
    ++session; ++noteID;
    [task cancel]; task=nil; request=nil; recognizer=nil;
    noteOpen=false;
    mode=0;
    if(!keep) {
        unpublish();
        memset(fifo,0,sizeof fifo);
        physical=0; physicalUID=nil; worker=nil; sessionDefault=0;
    }
}

bool hasVirtualInput(void) { return bridge!=0; }

static void reportMode(void) {
    unsigned state=atomic_load(&mode);
    if(state==reported) return;
    reported=state;
    sendEventToBlood(201,state);
    if(fixtureRun) printf("HUD %u %llu\n",state,clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW));
    if(fixtureRun) printf("NOTCH %u %s\n",state,visibleNotchTitle().UTF8String ?: "missing");
}

static void monitor(void) {
    uint64_t now=nanos();
    if(mode>=2 && now>heartbeat+95000000ull) halt();
    heartbeat=now;
    if(now>lastCheck+100000000ull) {
        lastCheck=now;
        uint64_t stamp=lastInput;
        if(!verified() || (!fixtureRun &&
            (!sourceRouteCurrent(physical) ||
             ![physicalUID isEqual:stringProperty(physical,kAudioDevicePropertyDeviceUID)] ||
             mk_read(physical)!=0 || !boundToPhysical(sourceQueue) ||
             now>(stamp?stamp:startAt)+(stamp?500000000ull:3000000000ull)))) halt();
    }
    if(failed) {
        mk_vm_stop(true);
        sendEventToBlood(201,0);
    } else reportMode();
}

bool mk_vm_start(uint32_t device,bool lowLatency,bool link,bool meeting) {
    if(meeting && (!link || lowLatency))return false;
    if(readOnly || bridge || aggregate || sourceQueue || sender || pairing) return false;
    if(preview) return true;
    NSString *uid=nil;
    if(!fixtureRun) {
        sessionDefault=device;
        if(meeting && approvedMic) {
            if(!mk_direct_default(device) || builtInMic()!=approvedMic) return false;
            device=approvedMic;
            if(mk_read(device)!=approvedUnmute || ![approvedUID isEqual:watchedInputUID(device)]) return false;
            uid=approvedUID;
        } else {
            if(mk_read(device)!=0) return false;
            uid=relayInputUID(device);
        }
        if(!uid || !sourceAllowed(device) ||
           SFSpeechRecognizer.authorizationStatus!=SFSpeechRecognizerAuthorizationStatusAuthorized) return false;
        recognizer=[SFSpeechRecognizer new];
        if(!recognizer.supportsOnDeviceRecognition) return false;
    }
    mach_timebase_info_data_t tb; mach_timebase_info(&tb); nsPerTick=(double)tb.numer/tb.denom;
    senderID=0; produced=0; consumed=0; callbackCount=0;
    pressed=false; lastChange=0; lastInput=0; lastCheck=0;
    generation=1; failed=false; openGeneration=0; edge=Tick; needReset=true;
    filled=0; level=0; mode=0; reported=0;
    if(!publish(lowLatency,link,meeting) || (!fixtureRun && !startSource(device,uid))) {
        mk_vm_stop(false);
        return false;
    }
    heartbeat=startAt=nanos();
    if(fixtureRun) worker=dispatch_queue_create("local.raz.fixture",DISPATCH_QUEUE_SERIAL);
    watch=[NSTimer timerWithTimeInterval:.015 repeats:YES block:^(NSTimer *timer) {
        if(timer==watch) monitor();
    }];
    [NSRunLoop.mainRunLoop addTimer:watch forMode:NSRunLoopCommonModes];
    return true;
}

// Test entry point has no physical input, speech session or global key.
// The app controller, Carbon parser, audio worker, HAL and notch are real.
static bool fixture(void) {
    NSData *data=[NSData dataWithContentsOfFile:@"events"];
    if(!data.length || data.length%(Bytes+1) || data.length>321*1500) return false;
    localFixture=[NSMutableData data];
    fixtureRun=true;
    if([NSProcessInfo.processInfo.arguments containsObject:@"--low-latency"])
        sendEventToBlood(203,0);
    bool link=[NSProcessInfo.processInfo.arguments containsObject:@"--direct"];
    bool meeting=false;
#ifdef RAZ_COMPARE
    if([NSProcessInfo.processInfo.arguments containsObject:@"--meeting"]) {
        approvedCall=meetingStatus(meetingDevice());
        int pid=[NSProcessInfo.processInfo.environment[@"RAZ_TEST_RECEIVER"] intValue];
        if(pid<=0 || approvedCall.pid!=(unsigned)pid)return false;
        meeting=link=true;
    }
#endif
    if(link && [NSProcessInfo.processInfo.arguments containsObject:@"--low-latency"]) return false;
    sendEventToBlood(meeting?207:link?205:200,0);
    if(!bridge) return false;
    for(int i=0;!done && ![[NSFileManager defaultManager] fileExistsAtPath:@"reader.ready"];i++){
        if(i>1500 || failed || (link && !deliver(NULL,0,0))) return false;
        waitms(10);
    }
    const uint8_t *b=data.bytes;
    uint64_t times[1500]={0};
    uint64_t *arrivals=times;
    uint64_t next=nanos();
    for(size_t pos=0;pos<data.length && !done;pos+=Bytes+1) {
        while(!done && nanos()<next) waitms(1);
        if(done || failed) return false;
        next+=10000000;
        if(b[pos]==Down || b[pos]==Up) {
            printf("KEY %u %llu\n",b[pos],clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW));
            if(!virtualTestKey(b[pos]==Down)) return false;
        } else if(b[pos]!=Tick && !(pos==0 && b[pos]==Reset)) return false;
        dispatch_semaphore_t finished=dispatch_semaphore_create(0);
        dispatch_async(worker,^{
            int16_t samples[Samples];
            memcpy(samples,b+pos+1,Bytes);
            arrivals[pos/(Bytes+1)]=clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW);
            acceptSamples(samples,73);
            acceptSamples(samples+73,Samples-73);
            dispatch_semaphore_signal(finished);
        });
        dispatch_semaphore_wait(finished,DISPATCH_TIME_FOREVER);
    }
    if(link) {
        for(int i=0;i<60;i++) {
            if(failed || !deliver(NULL,0,0)) return false;
            waitms(10);
        }
    } else waitms(600);
    if([[NSFileManager defaultManager] fileExistsAtPath:@"benchmark"]) {
        if(![[NSData dataWithBytes:times length:data.length/(Bytes+1)*sizeof(uint64_t)]
             writeToFile:@"source.times" atomically:YES]) return false;
        if(link) printf("BUFFERS direct=480\n");
        else printf("BUFFERS output=%u virtual=%u\n",number(outputDevice,kAudioDevicePropertyBufferFrameSize),
               number(aggregate ?: outputDevice,kAudioDevicePropertyBufferFrameSize));
    }
    if(meeting) {
        RAZStatus end=meetingStatus(callDevice);
        printf("DRIVER pid=%u frames=%u drops=%u\n",end.pid,end.delivered-callSession.delivered,end.overruns-callSession.overruns);
        if(end.delivered==callSession.delivered || end.overruns!=callSession.overruns)return false;
    }
    printf("SENT local=%lu callbacks=%u\n",(unsigned long)localFixture.length,atomic_load(&callbackCount));
    return !done && !failed && verified() && [localFixture writeToFile:@"local.raw" atomically:YES];
}

uint8_t runVirtualFixture(void) {
    signal(SIGTERM,stop); signal(SIGINT,stop);
    setbuf(stdout,NULL);
    bool ok=fixture();
    if(bridge) sendEventToBlood(200,0);
    mk_vm_stop(false);
    return ok?0:1;
}
