#include "../app/mac/room_clock.h"
#include <assert.h>
#include <limits.h>

int main(void) {
    RoomClock clock={0};
    // Simulate four callbacks delivered together, then a fifth 1 ms later.
    uint64_t start=1000000000;
    for(unsigned i=0;i<RoomBlocks;i++) assert(!roomDeadline(&clock,start));
    uint64_t first=roomDeadline(&clock,start+1000000);
    assert(first==start+40000000);
    for(unsigned i=1;i<RoomBlocks;i++) assert(roomDeadline(&clock,start+2000000)==first);
    assert(roomDeadline(&clock,start+3000000)==first+1000000);

    // Consumer starts just before both the ring and unsigned counter wrap.
    unsigned tags[]={8,8,7,8};
    uint64_t due[]={first,first+1,first+10,first};
    assert(readyFrames(UINT_MAX-1,4,4,tags,due,8,first-1)==1);
    assert(readyFrames(UINT_MAX-1,4,4,tags,due,8,first)==3);
    assert(readyFrames(UINT_MAX-1,4,4,tags,due,8,first+1)==4);
    assert(readyFrames(UINT_MAX-1,4,4,tags,due,9,start)==4);
    assert(!readyFrames(0,2,4,tags,due,8,first-1));
    assert(!readyFrames(0,0,4,tags,due,8,first));
}
