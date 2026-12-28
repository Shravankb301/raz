// A single, user-approved local receiver. No network listener, automatic
// reconnection, file output or sharing of the raw mic or local note buffer.
#pragma once
#import <libproc.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <errno.h>

enum { DirectFrames=480, DirectBytes=DirectFrames*sizeof(float) };
static int directFD=-1, approvedFD=-1;
static dispatch_queue_t delivery;
static _Atomic unsigned pendingPackets;
static bool pairing;
#import "meeting.h"

static bool connected(int fd) {
    // This protocol is strictly one-way. Reject EOF and unexpected input.
    char byte;
    return fd>=0 && recv(fd,&byte,1,MSG_PEEK|MSG_DONTWAIT)<0 &&
        (errno==EAGAIN || errno==EWOULDBLOCK);
}

static int connectReceiver(bool synthetic,pid_t *peer) {
    NSString *path=synthetic ? @"receiver.sock" :
        [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/RAZDirect/v1.sock"];
    struct sockaddr_un addr={.sun_len=sizeof addr,.sun_family=AF_UNIX};
    struct stat st;
    if(![path getFileSystemRepresentation:addr.sun_path maxLength:sizeof addr.sun_path] ||
       lstat(addr.sun_path,&st) || !S_ISSOCK(st.st_mode) || st.st_uid!=geteuid() ||
       (st.st_mode&0077)) return -1;
    int fd=socket(AF_UNIX,SOCK_STREAM,0);
    if(fd<0) return -1;
    int one=1, size=DirectBytes*4;
    uid_t uid; gid_t gid;
    socklen_t len=sizeof *peer;
    if(fcntl(fd,F_SETFD,FD_CLOEXEC) || fcntl(fd,F_SETFL,O_NONBLOCK) ||
       setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof one) ||
       setsockopt(fd,SOL_SOCKET,SO_SNDBUF,&size,sizeof size) ||
       connect(fd,(const struct sockaddr *)&addr,sizeof addr) ||
       getpeereid(fd,&uid,&gid) || uid!=geteuid() ||
       getsockopt(fd,SOL_LOCAL,LOCAL_PEERPID,peer,&len) || *peer<=0 || !connected(fd)) {
        if(synthetic) perror("Direct connection");
        close(fd);
        return -1;
    }
    return fd;
}

// Show the kernel-reported peer, never a name supplied over the socket.
// Approval belongs to this open connection and expires on any failure.
void mk_vm_pair(void) {
    if(pairing || preview || readOnly || fixtureRun || bridge) return;
    pairing=true;
    dispatch_async(dispatch_get_main_queue(),^{
        pid_t peer=0;
        int fd=connectReceiver(false,&peer);
        char path[PROC_PIDPATHINFO_MAXSIZE]={0};
        NSAlert *alert=[NSAlert new];
        bool found=fd>=0 && proc_pidpath(peer,path,sizeof path)>0;
        if(found) {
            alert.messageText=@"Share room audio with this local process?";
            alert.informativeText=[NSString stringWithFormat:
                @"%@\nProcess %d\n\nOnly approve a receiver you started and trust. It can record or forward audio. RAZ reads the mic continuously until stopped. Starts muted with 40 ms protection.",@(path),peer];
            [alert addButtonWithTitle:@"Cancel"];
            [alert addButtonWithTitle:@"Connect and start muted"];
        } else {
            alert.messageText=@"No RAZ Direct receiver ready";
            alert.informativeText=@"Start a compatible local receiver first. For Zoom or Meet, use the meeting option in Relay.";
        }
        [alert beginSheetModalForWindow:settings completionHandler:^(NSModalResponse result) {
            pairing=false;
            if(found && result==NSAlertSecondButtonReturn && !bridge && connected(fd)) {
                approvedFD=fd;
                sendEventToBlood(205,0);
                if(approvedFD<0) return; // Ownership transferred to this session.
                approvedFD=-1;
            }
            if(fd>=0) close(fd);
        }];
    });
}

static bool startDirect(bool meeting) {
    if(meeting) {
        if(!startMeeting()) return false;
    } else {
        pid_t peer=0;
        directFD=fixtureRun ? connectReceiver(true,&peer) : approvedFD;
        approvedFD=-1;
        if(!connected(directFD)) return false;
    }
    delivery=dispatch_queue_create("local.raz.direct",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL,QOS_CLASS_USER_INTERACTIVE,0));
    if(fixtureRun) printf("READY route=%s outputRate=48000\n",meeting?"meeting":"direct");
    return true;
}

static void closeDirect(void) {
    if(directFD>=0) shutdown(directFD,SHUT_RDWR);
    if(delivery) dispatch_sync(delivery,^{});
    if(callDevice) {
        meetingPacket(NULL);
        callDevice=0;
        callSession=(RAZStatus){0};
    }
    if(directFD>=0)close(directFD);
    directFD=-1;
    delivery=nil;
}

// Only already-delayed Blood room blocks enter this queue. No socket I/O
// or sleeping on the input worker. Fail closed on backpressure or short writes.
typedef struct { int16_t samples[Samples]; } DirectPacket;
static bool deliver(const int16_t *room,unsigned token,uint64_t deadline) {
    if(atomic_fetch_add(&pendingPackets,1)>=6) {
        atomic_fetch_sub(&pendingPackets,1);
        halt();
        return false;
    }
    DirectPacket packet={0};
    if(room && deadline) memcpy(packet.samples,room,sizeof packet.samples);
    dispatch_async(delivery,^{
        float out[DirectFrames]={0};
        if(deadline) {
            for(unsigned j=0;j<DirectFrames;j++){
                unsigned i=j/3;
                float a=packet.samples[i],b=packet.samples[MIN(i+1,Samples-1)];
                out[j]=(a+(b-a)*(j%3)/3.f)/32768.f;
            }
            while(!failed && nanos()<deadline)
                mach_wait_until((uint64_t)ceil(deadline/nsPerTick));
            if(!roomOpen(token) || mode!=2) memset(out,0,sizeof out);
        }
        if(!failed) {
            if(callDevice ? !meetingPacket(out) :
               send(directFD,out,sizeof out,MSG_DONTWAIT)!=sizeof out) halt();
            else atomic_fetch_add(&callbackCount,1);
        }
        atomic_fetch_sub(&pendingPackets,1);
    });
    return true;
}
