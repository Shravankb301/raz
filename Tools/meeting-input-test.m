#import "meeting_device.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    AudioDeviceID direct=17, physical=24;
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
