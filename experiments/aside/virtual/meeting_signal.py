"""Transmit a fixed synthetic check to a specifically chosen meeting receiver."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
from test import ROOT, state, speech, ZERO, DOWN, UP, RESET, TICK, tone

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--pid',type=int,required=True)
parser.add_argument('--rounds',type=int,choices=range(1,10),default=1)
args=parser.parse_args()
if not __debug__ or args.pid<=0 or state()[0]:
    raise RuntimeError('Need a specific receiver and an idle virtual mic')
first = speech('Blue sky. One, two, three. The ocean is blue.')
last = speech('Green grass. Four, five, six. The garden is green.')
aside = tone(1700)*5
for i in range(args.rounds):
    with tempfile.TemporaryDirectory() as d:
        tmp=Path(d)
        events=[]
        def add(key, audio):
            events.extend(zip([key]+[TICK]*(len(audio)-1),audio))
        add(RESET,[ZERO]*20)
        add(DOWN,[ZERO]*10)
        add(UP,[ZERO]*30)
        add(TICK,first+[ZERO]*20+tone(1700)[:3])
        add(DOWN,aside)
        add(UP,[ZERO]*50)
        add(DOWN,[ZERO]*10)
        add(UP,[ZERO]*30)
        add(TICK,last+[ZERO]*25)
        (tmp/'events').write_bytes(b''.join(bytes([k])+p for k,p in events))
        (tmp/'reader.ready').touch()
        env=dict(os.environ,RAZ_TEST_RECEIVER=str(args.pid))
        subprocess.run([ROOT/'.build/compare-raz','--virtual-fixture','--meeting'],
                       env=env,cwd=tmp,timeout=22,check=True)
        assert (tmp/'local.raw').read_bytes()==b''.join(aside)
        print('PASS local retention and receiver continuity',flush=True)
