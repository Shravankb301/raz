#pragma once
#include <stdint.h>
#define RAZ_CALL_UID "com.shravankb301.raz.direct.meeting.1"
#define RAZ_CALL_NAME "RAZ Direct"
enum { RAZInfo='RzIn', RAZPush='RzAu', RAZVersion=1, RAZFrames=480 };
typedef struct {
    uint32_t version, readers, client, pid;
    uint64_t epoch;
    uint32_t callback, writes, overruns, delivered;
} RAZStatus;
typedef struct {
    uint64_t epoch;
    uint32_t client, frames;
    float pcm[RAZFrames];
} RAZPacket;
