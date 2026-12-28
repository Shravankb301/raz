// Input-only Core Audio plug-in. All mic capture, key handling and speech
// recognition stay in RAZ. No network, files or external services here.
#include <CoreAudio/AudioServerPlugIn.h>
#include <CoreFoundation/CFPlugInCOM.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <string.h>
#include <pthread.h>
#include "meeting_protocol.h"

typedef AudioServerPlugInDriverRef Ref;
typedef AudioObjectID ID;
typedef AudioObjectPropertyAddress Addr;
enum { Plug=1, Device=2, Stream=3, Clients=128, Slots=16, Period=480 };
#define bad kAudioHardwareIllegalOperationError
#define unknown kAudioHardwareUnknownPropertyError
#define small kAudioHardwareBadPropertySizeError
static AudioServerPlugInDriverInterface api;
static AudioServerPlugInDriverInterface *ptr=&api;
static _Atomic UInt32 refs=1;
static pthread_mutex_t control=PTHREAD_MUTEX_INITIALIZER;
static struct Client { UInt32 id; pid_t pid; bool active; } clients[Clients];
static _Atomic UInt32 active, target, lastCallback, sent, dropped, received;
static _Atomic uint64_t epoch, cut, contested;
static _Atomic unsigned lastRead;
static uint64_t origin;
static double ticks;
static _Atomic unsigned head,tail;
static atomic_flag reading=ATOMIC_FLAG_INIT;
static unsigned offset;
static struct Block { uint64_t session, flush, expires; float samples[RAZFrames]; } ring[Slots];

void *RAZFactory(CFAllocatorRef allocator,CFUUIDRef type) {
    if(type && CFEqual(type,kAudioServerPlugInTypeUUID)) return &ptr;
    return NULL;
}
static ULONG retain(void *p) { return ++refs; }
static ULONG release(void *p) { return --refs; }
static HRESULT query(void *p,REFIID uuid,LPVOID *result) {
    if(!result) return E_POINTER;
    CFUUIDRef u=CFUUIDCreateFromUUIDBytes(NULL,uuid);
    bool match=CFEqual(u,IUnknownUUID) || CFEqual(u,kAudioServerPlugInDriverInterfaceUUID);
    CFRelease(u);
    *result=match?&ptr:NULL;
    if(match) retain(p);
    return match?S_OK:E_NOINTERFACE;
}
static OSStatus initialize(Ref ref,AudioServerPlugInHostRef host) {
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    ticks=1e9*tb.denom/tb.numer/48000.;
    origin=mach_absolute_time();
    epoch=origin;
    return 0;
}
static OSStatus create(Ref r,CFDictionaryRef d,const AudioServerPlugInClientInfo *i,ID *id) {return kAudioHardwareUnsupportedOperationError;}
static OSStatus destroy(Ref r,ID id) {return kAudioHardwareUnsupportedOperationError;}
static OSStatus configure(Ref r,ID id,UInt64 action,void *data) {return kAudioHardwareUnsupportedOperationError;}
static struct Client *find(UInt32 client) {
    for(int i=0;i<Clients;i++) if(clients[i].pid && clients[i].id==client) return clients+i;
    return NULL;
}
// Every change of active clients invalidates every issued session. An
// additional reader can only silence the device. No automatic resumption.
static void invalidate(void) {
    UInt32 n=0, sole=0;
    target=0;
    epoch++;
    for(int i=0;i<Clients;i++) if(clients[i].active) { n++; sole=clients[i].id; }
    active=n;
    target=n==1?sole:0;
}
static OSStatus add(Ref r,ID d,const AudioServerPlugInClientInfo *i) {
    if(d!=Device || !i || i->mProcessID<=0) return bad;
    pthread_mutex_lock(&control);
    struct Client *c=find(i->mClientID);
    if(!c) for(int j=0;j<Clients;j++) if(!clients[j].pid) {
        c=clients+j;
        *c=(struct Client){i->mClientID,i->mProcessID,false};
        break;
    }
    bool ok=c && c->pid==i->mProcessID;
    pthread_mutex_unlock(&control);
    return ok?0:bad;
}
static OSStatus removeClient(Ref r,ID d,const AudioServerPlugInClientInfo *i) {
    if(!i || d!=Device) return bad;
    pthread_mutex_lock(&control);
    struct Client *c=find(i->mClientID);
    if(c) {
        bool was=c->active;
        *c=(struct Client){0};
        if(was) invalidate();
    }
    pthread_mutex_unlock(&control);
    return 0;
}
static OSStatus change(ID d,UInt32 client,bool start) {
    if(d!=Device) return bad;
    pthread_mutex_lock(&control);
    struct Client *c=find(client);
    if(c && c->active!=start) { c->active=start; invalidate(); }
    pthread_mutex_unlock(&control);
    return c?0:bad;
}
static OSStatus startIO(Ref r,ID d,UInt32 c) {return change(d,c,true);}
static OSStatus stopIO(Ref r,ID d,UInt32 c) {return change(d,c,false);}
static RAZStatus status(void) {
    pthread_mutex_lock(&control);
    struct Client *c=find(target);
    UInt32 readers=active==1 && contested==epoch?2:active;
    RAZStatus s={RAZVersion,readers,target,readers==1 && c?(uint32_t)c->pid:0,
                 epoch,lastCallback,sent,dropped,received};
    pthread_mutex_unlock(&control);
    return s;
}
static OSStatus push(const RAZPacket *p) {
    if(p->frames && p->frames!=RAZFrames) return bad;
    pthread_mutex_lock(&control);
    OSStatus err=bad;
    if(active==1 && target==p->client && epoch==p->epoch && contested!=p->epoch) {
        unsigned w=head;
        if(!p->frames) { cut++; err=0; }
        else if(w-tail>=Slots) dropped++;
        else {
            struct Block *b=&ring[w%Slots];
            b->session=p->epoch;
            b->flush=cut;
            b->expires=mach_absolute_time()+(uint64_t)(ticks*4800);
            memcpy(b->samples,p->pcm,sizeof b->samples);
            head=w+1;
            sent++;
            err=0;
        }
    }
    pthread_mutex_unlock(&control);
    return err;
}
static AudioStreamBasicDescription format(void) {
    return (AudioStreamBasicDescription){48000,kAudioFormatLinearPCM,kAudioFormatFlagsNativeFloatPacked,4,1,4,1,32,0};
}
static OSStatus prop(ID obj,const Addr *a,UInt32 qn,const void *q,UInt32 cap,UInt32 *n,void *out) {
    if(!a || !n || obj<Plug || obj>Stream) return unknown;
    const UInt32 sel=a->mSelector;
    bool input=a->mScope!=kAudioObjectPropertyScopeOutput;
    *n=0;
#define sendBytes(src,len) do { *n=(len); if(out && *n) {if(cap<*n) return small; memcpy(out,(src),*n);} return 0; } while(0)
#define value(type,...) do { if(!out){*n=sizeof(type);return 0;} type t=(__VA_ARGS__); sendBytes(&t,sizeof t); } while(0)
#define num(x) value(UInt32,x)
#define text(x) do {if(!out){*n=sizeof(CFStringRef);return 0;} if(cap<sizeof(CFStringRef))return small; value(CFStringRef,CFRetain(CFSTR(x)));}while(0)
    switch(sel) {
        case kAudioObjectPropertyBaseClass: num(kAudioObjectClassID);
        case kAudioObjectPropertyClass: num(obj==Plug?kAudioPlugInClassID:obj==Device?kAudioDeviceClassID:kAudioStreamClassID);
        case kAudioObjectPropertyOwner: num(obj-1);
        case kAudioObjectPropertyName: text(RAZ_CALL_NAME);
        case kAudioObjectPropertyManufacturer: text("RAZ");
        case kAudioObjectPropertyOwnedObjects:
            if(obj==Stream || (obj==Device && !input))return 0;
            num(obj+1);
    }
    if(obj==Plug) switch(sel) {
        case kAudioPlugInPropertyBundleID: text("com.shravankb301.raz.direct.driver");
        case kAudioPlugInPropertyDeviceList: num(Device);
        case kAudioPlugInPropertyTranslateUIDToDevice: {
            if(!out){*n=4;return 0;}
            if(qn!=sizeof(CFStringRef) || !q)return bad;
            CFStringRef uid=*(const CFStringRef *)q;
            num(uid && CFEqual(uid,CFSTR(RAZ_CALL_UID))?Device:kAudioObjectUnknown);
        }
        case kAudioPlugInPropertyResourceBundle: text("");
        case kAudioPlugInPropertyBoxList: case kAudioPlugInPropertyClockDeviceList:return 0;
    }
    if(obj==Device) switch(sel) {
        case kAudioObjectPropertyCustomPropertyInfoList: {
            const AudioServerPlugInCustomPropertyInfo info[]={{RAZInfo,kAudioServerPlugInCustomPropertyDataTypeCFPropertyList,0},{RAZPush,kAudioServerPlugInCustomPropertyDataTypeCFPropertyList,0}};
            sendBytes(info,sizeof info);
        }
        case RAZInfo: case RAZPush: {
            *n=sizeof(CFPropertyListRef);
            if(!out)return 0;
            if(cap<*n)return small;
            RAZStatus s=status();
            CFDataRef payload=CFDataCreate(NULL,(const UInt8 *)&s,sel==RAZInfo?sizeof s:0);
            if(!payload)return bad;
            memcpy(out,&payload,sizeof payload);
            return 0;
        }
        case kAudioDevicePropertyDeviceUID: text(RAZ_CALL_UID);
        case kAudioDevicePropertyModelUID: text("RAZDirect1");
        case kAudioDevicePropertyTransportType: num(kAudioDeviceTransportTypeVirtual);
        case kAudioDevicePropertyRelatedDevices:num(Device);
        case kAudioDevicePropertyClockDomain:
        case kAudioDevicePropertyIsHidden:
        case kAudioDevicePropertyLatency:
        case kAudioDevicePropertySafetyOffset:
        case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice:num(0);
        case kAudioDevicePropertyDeviceCanBeDefaultDevice:num(input);
        case kAudioDevicePropertyDeviceIsAlive:num(1);
        case kAudioDevicePropertyDeviceIsRunning:num(active>0);
        case kAudioDevicePropertyStreams: if(input){ num(Stream); } return 0;
        case kAudioObjectPropertyControlList:return 0;
        case kAudioDevicePropertyNominalSampleRate:value(Float64,48000);
        case kAudioDevicePropertyAvailableNominalSampleRates:value(AudioValueRange,(AudioValueRange){48000,48000});
        case kAudioDevicePropertyZeroTimeStampPeriod:num(Period);
        case kAudioDevicePropertyClockAlgorithm:num(kAudioDeviceClockAlgorithmRaw);
    }
    if(obj==Stream) switch(sel) {
        case kAudioStreamPropertyDirection:
        case kAudioStreamPropertyIsActive:
        case kAudioStreamPropertyStartingChannel:num(1);
        case kAudioStreamPropertyTerminalType:num(kAudioStreamTerminalTypeMicrophone);
        case kAudioStreamPropertyLatency:num(0);
        case kAudioStreamPropertyPhysicalFormat:
        case kAudioStreamPropertyVirtualFormat:value(AudioStreamBasicDescription,format());
        case kAudioStreamPropertyAvailablePhysicalFormats:
        case kAudioStreamPropertyAvailableVirtualFormats:value(AudioStreamRangedDescription,(AudioStreamRangedDescription){format(),{48000,48000}});
    }
    return unknown;
}
static Boolean has(Ref r,ID obj,pid_t pid,const Addr *a) {UInt32 n; return !prop(obj,a,0,NULL,0,&n,NULL);}
static OSStatus writable(Ref r,ID obj,pid_t pid,const Addr *a,Boolean *can) {
    if(!can || !has(r,obj,pid,a)) return unknown;
    *can=obj==Device && a->mSelector==RAZPush;
    return 0;
}
static OSStatus sizeOf(Ref r,ID obj,pid_t pid,const Addr *a,UInt32 qn,const void *q,UInt32 *n){return prop(obj,a,qn,q,0,n,NULL);}
static OSStatus get(Ref r,ID obj,pid_t pid,const Addr *a,UInt32 qn,const void *q,UInt32 cap,UInt32 *n,void *out){return prop(obj,a,qn,q,cap,n,out);}
static OSStatus set(Ref r,ID obj,pid_t pid,const Addr *a,UInt32 qn,const void *q,UInt32 n,const void *data) {
    if(!a || obj!=Device || a->mSelector!=RAZPush || !data || n!=sizeof(CFPropertyListRef))return bad;
    CFDataRef bytes=*(CFDataRef const *)data;
    if(!bytes || CFGetTypeID(bytes)!=CFDataGetTypeID() || CFDataGetLength(bytes)!=sizeof(RAZPacket))return bad;
    RAZPacket p;
    memcpy(&p,CFDataGetBytePtr(bytes),sizeof p);
    return push(&p);
}
static OSStatus timestamp(Ref r,ID d,UInt32 client,Float64 *sample,UInt64 *host,UInt64 *seed) {
    uint64_t frames=(uint64_t)((mach_absolute_time()-origin)/(ticks*Period))*Period;
    *sample=frames; *host=origin+(uint64_t)(frames*ticks); *seed=1; return 0;
}
static OSStatus will(Ref r,ID d,UInt32 client,UInt32 op,Boolean *yes,Boolean *place) {
    *yes=op==kAudioServerPlugInIOOperationReadInput || op==kAudioServerPlugInIOOperationProcessInput;
    *place=true; return 0;
}
static OSStatus boundary(Ref r,ID d,UInt32 client,UInt32 op,UInt32 n,const AudioServerPlugInIOCycleInfo *info) {return 0;}
static OSStatus io(Ref r,ID d,ID stream,UInt32 client,UInt32 op,UInt32 n,const AudioServerPlugInIOCycleInfo *info,void *main,void *secondary) {
    if(!main || d!=Device || stream!=Stream)return bad;
    float *audio=main;
    memset(audio,0,n*sizeof(float));
    // ReadInput feeds a shared cache. It must contain only zeros.
    // Render private data only into a per-client ProcessInput buffer.
    if(op==kAudioServerPlugInIOOperationReadInput) {
        lastRead=client;
        return 0;
    }
    if(op!=kAudioServerPlugInIOOperationProcessInput)return bad;
    lastCallback=client;
    uint64_t session=epoch;
    if(active!=1 || !client || client!=target) {
        if(active==1)contested=session;
        return 0;
    }
    if(contested==session)return 0;
    if(atomic_flag_test_and_set(&reading))return 0;
    uint64_t flush=cut, now=mach_absolute_time();
    unsigned read=tail, end=head, written=0;
    while(read!=end && written<n) {
        struct Block *b=ring+read%Slots;
        if(b->session!=session || b->flush!=flush || b->expires<=now) {offset=0;read++;continue;}
        if(active!=1 || client!=target || contested==session)break;
        unsigned count=RAZFrames-offset;
        if(count>n-written)count=n-written;
        memcpy(audio+written,b->samples+offset,count*sizeof(float));
        offset+=count;
        written+=count;
        if(offset==RAZFrames){offset=0;read++;}
    }
    tail=read;
    if(session!=epoch || flush!=cut || active!=1 || client!=target || contested==session)memset(audio,0,n*sizeof(float));
    else if(written)received+=written;
    atomic_flag_clear(&reading);
    return 0;
}
static AudioServerPlugInDriverInterface api={NULL,query,retain,release,initialize,create,destroy,add,removeClient,
    configure,configure,has,writable,sizeOf,get,set,startIO,stopIO,timestamp,will,boundary,io,boundary};
