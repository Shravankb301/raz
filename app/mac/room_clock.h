#pragma once
#include <stdint.h>
#include <stdbool.h>

// Mirror the four 10 ms slots in the Blood room delay line. Counting
// blocks alone cannot enforce 40 ms when Core Audio catches up in bursts.
enum { RoomBlocks=4, RoomWindowNS=40000000 };
typedef struct {
    uint64_t due[RoomBlocks];
    unsigned head;
} RoomClock;

static inline uint64_t roomDeadline(RoomClock *clock,uint64_t arrival) {
    unsigned slot=clock->head;
    uint64_t release=clock->due[slot];
    clock->due[slot]=arrival+RoomWindowNS;
    clock->head=(slot+1)%RoomBlocks;
    return release; // Zero only during the silent priming blocks.
}

// Expired generations are discarded, never allowed to stall a new one.
static inline unsigned readyFrames(unsigned rd,unsigned count,unsigned capacity,
        const unsigned *tags,const uint64_t *deadlines,unsigned generation,uint64_t now) {
    for(unsigned j=0;j<count;j++) {
        unsigned k=(rd+j)%capacity;
        if(tags[k]==generation && deadlines[k]>now) return j;
    }
    return count;
}
