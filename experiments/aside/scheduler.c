// No input hooks or microphone. Replay a synthetic clock on two actual
// macOS dispatch queues, stalling the main queue at known source frames.
#include <dispatch/dispatch.h>
#include <mach/mach_time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <errno.h>

enum { frames = 500, period = 10000000 };
static uint64_t starts[frames], on_main[frames], on_control[frames];
static mach_timebase_info_data_t rate;

static uint64_t ns(void) {
    return (uint64_t)((__uint128_t)mach_absolute_time() * rate.numer / rate.denom);
}

static void sleep_ns(uint64_t n) {
    struct timespec t = {(time_t)(n/1000000000), (long)(n%1000000000)};
    while (nanosleep(&t, &t) == -1 && errno == EINTR) {}
}

int main(void) {
    mach_timebase_info(&rate);
    dispatch_queue_t ui = dispatch_get_main_queue();
    dispatch_queue_t control = dispatch_queue_create("raz.aside.control",
        dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    dispatch_queue_t producer = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    dispatch_group_t pending = dispatch_group_create();
    dispatch_async(producer, ^{
        uint64_t next = ns();
        for (int i = 0; i < frames; ++i, next += period) {
            uint64_t now = ns();
            if (next > now) sleep_ns(next-now);
            starts[i] = ns();
            // Deliberately freeze only this command's main dispatch queue.
            if (i == 55 || i == 140 || i == 300 || i == 385)
                dispatch_group_async(pending, ui, ^{ sleep_ns(180000000); });
            dispatch_group_async(pending, ui, ^{ on_main[i] = ns(); });
            dispatch_group_async(pending, control, ^{ on_control[i] = ns(); });
        }
        dispatch_group_wait(pending, DISPATCH_TIME_FOREVER);
        for (int i = 0; i < frames; ++i)
            printf("%llu,%llu,%llu\n", starts[i]-starts[0], on_main[i]-starts[0], on_control[i]-starts[0]);
        exit(0);
    });
    dispatch_main();
}
