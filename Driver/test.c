#include "RAZDirect.c"
#include <assert.h>
#include <stdio.h>
static float readOne(uint32_t reader) {
    float frame[480]={0};
    assert(!io(&ptr,Device,Stream,reader,kAudioServerPlugInIOOperationProcessInput,480,NULL,frame,NULL));
    return frame[0];
}
int main(void){
    Ref r=&ptr;
    initialize(r,NULL);
    AudioServerPlugInClientInfo a={.mClientID=20,.mProcessID=123},b={.mClientID=31,.mProcessID=456};
    assert(!add(r,Device,&a) && !add(r,Device,&b));
    assert(readOne(20)==0);
    assert(!startIO(r,Device,20));
    RAZPacket block={.client=20,.epoch=status().epoch,.frames=480,.pcm={.25f}};
    assert(!push(&block));
    float blank[480]={.3f};
    assert(!io(r,Device,Stream,20,kAudioServerPlugInIOOperationReadInput,480,NULL,blank,NULL));
    assert(blank[0]==0 && readOne(20)==.25f && readOne(20)==0);
    assert(readOne(31)==0 && push(&block));
    stopIO(r,Device,20);startIO(r,Device,20);
    block.epoch=status().epoch;
    assert(!push(&block));
    assert(!startIO(r,Device,31));
    assert(readOne(20)==0 && readOne(31)==0 && push(&block));
    assert(!stopIO(r,Device,31) && push(&block) && readOne(20)==0);
    block.epoch=status().epoch;
    assert(!push(&block));
    RAZPacket stop=block;stop.frames=0;
    assert(!push(&stop) && readOne(20)==0);
    assert(!push(&block));
    assert(!stopIO(r,Device,20) && !startIO(r,Device,20));
    assert(readOne(20)==0 && push(&block));
    block.epoch=status().epoch;
    for(int i=0;i<Slots;i++)assert(!push(&block));
    assert(push(&block));
    CFDataRef reply=NULL;
    UInt32 n;
    assert(!prop(Device,&(Addr){RAZPush,0,0},0,NULL,sizeof reply,&n,&reply));
    assert(reply && !CFDataGetLength(reply)); CFRelease(reply);
    puts("PASS driver silence, client isolation, revocation, cancellation, stale approvals, overflow, no readback");
}
