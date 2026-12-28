#import "meeting_device.h"
#import <libproc.h>
static _Atomic unsigned count,loud;
static OSStatus readIO(AudioDeviceID d,const AudioTimeStamp *now,const AudioBufferList *in,
    const AudioTimeStamp *it,AudioBufferList *out,const AudioTimeStamp *ot,void *ctx) {
    if(in->mNumberBuffers && in->mBuffers[0].mData) {
        float *p=in->mBuffers[0].mData;
        unsigned n=in->mBuffers[0].mDataByteSize/4;
        unsigned m=0;
        for(unsigned i=0;i<n;i++) if(fabsf(p[i])>.001f)m++;
        count+=n;loud+=m;
    }
    return noErr;
}
static void printStatus(AudioDeviceID d) {
    RAZStatus s=meetingStatus(d);
    char path[PROC_PIDPATHINFO_MAXSIZE]={0};
    if(s.pid)proc_pidpath(s.pid,path,sizeof path);
    printf("dev=%u v%u n=%u pid=%u client=%u callback=%u epoch=%llu writes=%u drops=%u delivered=%u samples=%u loud=%u %s\n",d,s.version,s.readers,s.pid,s.client,s.callback,s.epoch,s.writes,s.overruns,s.delivered,count,loud,path);
}
int main(int argc,char **argv) { @autoreleasepool {
    setbuf(stdout,NULL);
    AudioDeviceID d=meetingDevice();
    printStatus(d);
    if(!d || !meetingStatus(d).version)return 1;
    if(argc<2)return 0;
    AudioDeviceIOProcID io=NULL;
    if(!check(AudioDeviceCreateIOProcID(d,readIO,NULL,&io),"create") || !check(AudioDeviceStart(d,io),"start"))return 1;
    for(int i=0;i<atoi(argv[1]);i++){
        usleep(100000);
        if(i%5==0)printStatus(d);
        RAZStatus s=meetingStatus(d);
        if(argc>2 && s.pid==getpid() && s.readers==1) {
            RAZPacket p={.client=s.client,.epoch=s.epoch,.frames=RAZFrames};
            for(unsigned j=0;j<RAZFrames;j++)p.pcm[j]=.1f;
            if(!meetingWrite(d,&p))printf("write failed\n");
        }
    }
    printStatus(d);AudioDeviceStop(d,io);AudioDeviceDestroyIOProcID(d,io);
    printStatus(d);return 0;
}}
