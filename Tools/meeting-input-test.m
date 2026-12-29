#import "meeting_device.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    AudioDeviceID direct=17, physical=24;
    assert(sourceRouteMatches(physical,direct,direct,direct));
    assert(sourceRouteMatches(physical,physical,physical,0));
    assert(!sourceRouteMatches(physical,direct,direct,0));
    assert(!sourceRouteMatches(physical,direct,physical,direct));
    assert(!sourceRouteMatches(physical,42,42,direct));
    assert(!sourceRouteMatches(physical,0,0,0));
    const AudioDeviceID mixed[]={direct,physical};
    const AudioDeviceID reversed[]={physical,direct};
    assert(onlyMeetingInput(direct,&direct,sizeof direct));
    assert(!onlyMeetingInput(direct,&physical,sizeof physical));
    assert(!onlyMeetingInput(direct,mixed,sizeof mixed));
    assert(!onlyMeetingInput(direct,reversed,sizeof reversed));
    assert(!onlyMeetingInput(direct,NULL,0));
    assert(!onlyMeetingInput(direct,&direct,0));
    assert(!onlyMeetingInput(0,&direct,sizeof direct));
    assert(!meetingInputVerified(direct,0));
    puts("PASS meeting input rejects extra, wrong and unverifiable devices");
    return 0;
}
