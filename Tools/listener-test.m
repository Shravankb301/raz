// Run beside a virtual call. Exercise real listener removal as devices
// appear/disappear. Never open an input or set any device property.
#import "../app/mac/platform.h"
#include <assert.h>
bool preview=false,readOnly=true;
extern uint32_t mk_scan(void);
extern uint32_t mk_at(uint32_t);
static unsigned changes;
void sendEventToBlood(uint32_t action,uint32_t value) {
    assert([NSThread isMainThread] && action==2 && !value);
    changes++;
}
int main(void) {
    @autoreleasepool {
        unsigned cycles=0;
        NSDate *end=[NSDate dateWithTimeIntervalSinceNow:15];
        while(end.timeIntervalSinceNow>0) @autoreleasepool {
            unsigned n=mk_scan();
            for(unsigned i=0;i<n;i++) mk_read(mk_at(i));
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.03]];
            stopAudio();
            cycles++;
        }
        printf("Listener cycles=%u inventory events=%u\n",cycles,changes);
        return cycles>20 && changes>=2 ? 0 : 1;
    }
}
