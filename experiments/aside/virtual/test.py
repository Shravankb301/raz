"""Exercise a genuine public macOS input. No physical microphone is opened."""
import array
import math
import os
from pathlib import Path
import re
import select
import subprocess
import sys
import tempfile
import time
import wave

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent))
from demo import DOWN, RESET, TICK, UP, ZERO, speech

BIN = ROOT / os.environ.get('RAZ_TEST_BIN', '.build/verification/RAZ.bundle/Contents/MacOS/RAZ')
READER = ROOT / '.build/virtual-reader'
OUT = ROOT / '.build/virtual'


def state():
    raw = subprocess.check_output([READER, '--status'], text=True)
    device, uid = re.search(r'device=(\d+) default=(.*?) name=',raw).groups()
    return int(device), uid


def tone(hz):
    samples = array.array('h', (int(5000*math.sin(i*math.tau*hz/16000)) for i in range(4800)))
    return [samples[i:i+160].tobytes() for i in range(0, len(samples), 160)]


def write_wav(name, samples, rate):
    with wave.open(str(OUT / (name+'.wav')), 'wb') as f:
        f.setparams((1, 2, rate, 0, 'NONE', ''))
        f.writeframes(samples)


def stimulus(tmp):
    first = tone(700) + [ZERO]*8 + speech('Friday works for me.')
    aside = tone(1700) + [ZERO]*8 + speech('Remind me to check with Maya first.')
    last = tone(2500) + [ZERO]*8 + speech('Any questions?')
    records = []

    def add(key, audio):
        records.extend(zip([key] + [TICK]*(len(audio)-1), audio))

    add(RESET, [ZERO]*10)
    add(DOWN, [ZERO]*10)
    add(UP, [ZERO]*40)
    a = len(records)
    add(TICK, first + [ZERO]*25)
    if os.environ.get('RAZ_TEST_LATE') == '1':
        # A private onset three blocks before F5 must be withdrawn.
        # Keep it out of the local transcript as well as both public sinks.
        assert os.environ.get('RAZ_LOW_LATENCY') != '1'
        (tmp/'benchmark').touch()
        add(TICK, tone(1700)[:3])
    b = len(records)
    add(DOWN, aside)
    add(UP, [ZERO]*45)
    add(DOWN, [ZERO]*10)
    add(UP, [ZERO]*25)
    c = len(records)
    add(TICK, last+[ZERO]*35)
    (tmp/'events').write_bytes(b''.join(bytes([k])+pcm for k,pcm in records))
    write_wav('source', b''.join(p for k,p in records), 16000)
    return a, b, c, aside, first, last


def ready(p, marker):
    if not select.select([p.stdout], [], [], 12)[0]:
        raise TimeoutError(marker)
    line = p.stdout.readline().strip()
    print(line, flush=True)
    if not line.startswith(marker):
        raise RuntimeError(f'{marker} missing, check macOS permissions')
    return line


def run_pair(tmp, default, call=None):
    args = [BIN, '--virtual-fixture']
    if os.environ.get('RAZ_LOW_LATENCY') == '1':
        args.append('--low-latency')
    direct = os.environ.get('RAZ_DIRECT') == '1'
    route = os.environ.get('RAZ_BENCH_ROUTE')
    meeting = route == "meeting"
    env = os.environ.copy()
    publisher = receiver = None
    try:
        if direct:
            assert not route and '--low-latency' not in args
            args.append('--direct')
            receiver = subprocess.Popen([sys.executable,'-B',HERE/'direct_reader.py'],
                                        cwd=tmp, stdout=subprocess.PIPE, text=True)
            ready(receiver, 'LISTENING')
        if meeting:
            assert '--low-latency' not in args
            args.append('--meeting')
            receiver = subprocess.Popen([READER, '--receive', 'received.raw', 'meeting'], cwd=tmp,
                                        stdout=subprocess.PIPE, text=True)
            line = ready(receiver, 'RECEIVING')
            env['RAZ_TEST_RECEIVER'] = str(receiver.pid)
        publisher = subprocess.Popen(args, cwd=tmp, stdout=subprocess.PIPE, text=True, env=env)
        ready_line=ready(publisher, 'READY')
        if direct:
            assert 'route=direct ' in ready_line
        elif meeting:
            assert 'route=meeting ' in ready_line
        elif route:
            assert route in ('blackhole','loopback') and 'route='+route+' ' in ready_line
        active, original = state()
        assert (direct or bool(active)==(not route)) and original == default, (active,original,default)
        if not direct and not meeting:
            report = subprocess.check_output(['system_profiler', 'SPAudioDataType'], text=True,timeout=8)
            name={None:'RAZ Virtual Microphone','blackhole':'BlackHole 2ch','loopback':'RAZ Test Pass-Thru'}[route]
            assert name in report
            receiver = subprocess.Popen([READER, '--receive', 'received.raw']+([route] if route else []), cwd=tmp,
                                        stdout=subprocess.PIPE, text=True)
        if not meeting:
            line = ready(receiver, 'RECEIVING')
        if not direct and os.environ.get('RAZ_READER_FRAMES')=='32':
            assert 'inputFrames=32 ' in line, line
        rate = int(re.search(r'rate=(\d+)', line).group(1))
        assert int(re.search(r'blocks=(\d+)', line).group(1)) > 0
        if call:
            call(tmp, rate, publisher)
        else:
            (tmp/'reader.ready').touch()
        exit_code = publisher.wait(timeout=25)
        assert exit_code==0, (exit_code, publisher.stdout.read())
        if direct:
            receiver.wait(timeout=4)
        log=publisher.stdout.read().strip()
        (tmp/'publisher.log').write_text(log)
        print(log)
        states=re.findall(r'^NOTCH (.*)$',log,re.M)
        assert states==['1 Room muted','3 Room paused','2 Room live','3 Room paused',
                        '4 Local note','1 Room muted','3 Room paused','2 Room live'], states
    finally:
        for child in (receiver,publisher):
            if child is not None and child.poll() is None:
                child.terminate()
                child.wait(timeout=6)
        time.sleep(.3)
        device, after = state()
        assert (direct or device == 0) and after == default, 'Input inventory or default changed after cleanup'
    assert receiver.returncode==0
    print(receiver.stdout.read().strip())
    return rate


def rms(seq):
    return math.sqrt(sum(x*x for x in seq)/len(seq))


def analyze(tmp, rate, a, b, c, aside, first, last, name='receiver'):
    local = (tmp/'local.raw').read_bytes()
    assert local==b''.join(aside), 'Local phrase did not survive bit-exactly'
    write_wav('local', local, 16000)
    x = array.array('f', (tmp/('received.raw' if name=='receiver' else name+'.raw')).read_bytes())
    write_wav(name, array.array('h',(int(max(-1,min(1,v))*32767) for v in x)).tobytes(), rate)
    n = rate//100
    energy = [rms(x[i:i+n]) for i in range(0,len(x)-n,n)]
    def bins(hz):
        co = [math.cos(math.tau*i*hz/rate) for i in range(n)]
        si = [math.sin(math.tau*i*hz/rate) for i in range(n)]
        def mag(y):
            return 2*math.hypot(sum(v*w for v,w in zip(y,co)),sum(v*w for v,w in zip(y,si)))/n
        return [mag(x[i*n:(i+1)*n]) if e>0.00001 else 0 for i,e in enumerate(energy)]
    def locate(hz):
        levels = bins(hz)
        hits = [i for i,v in enumerate(levels) if v>.035 and v>1.32*energy[i]]
        print(f'{hz} Hz marker: {len(hits)} blocks, peak {max(levels):.5f}')
        assert 25 <= len(hits) <= 36 and hits[-1]-hits[0] <= 36
        return hits[0]
    start, finish = locate(700), locate(2500)
    shift = start-a
    assert abs((finish-c)-shift)<=4, 'Unexpected gap or audio loss'
    lead = 12 if os.environ.get('RAZ_TEST_LATE') == '1' else 5
    private = energy[shift+b-lead:shift+b+len(aside)+5]
    peak = max(private)
    print(f'Private interval: {len(private)*10} ms, max 10 ms RMS {peak:.9f}')
    assert peak < .0001 and max(bins(1700)[shift+b:shift+b+30])<.0001
    for src,begin in [(first,start), (last,finish)]:
        ref = [rms(memoryview(p).cast('h'))/32768 for p in src[38:]]
        def score(lag):
            y=energy[begin+38+lag:begin+len(src)+lag]
            return sum(a*b for a,b in zip(y,ref))/(len(ref)*rms(y)*rms(ref)) if y and rms(y) else 0
        best=max(score(k) for k in range(-5,6))
        print(f'Public speech envelope similarity: {best:.3f}')
        assert best>.85
    print(f'PASS {name}: public speech, exact local audio, virtual input removed, default unchanged')


def run(call=None):
    OUT.mkdir(exist_ok=True)
    if not __debug__:
        raise RuntimeError("Use Python with assertions enabled")
    active, default=state()
    if active and os.environ.get('RAZ_DIRECT') != '1':
        raise RuntimeError('RAZ input already active. Stop Virtual Mic in Relay before testing.')
    with tempfile.TemporaryDirectory() as d:
        tmp=Path(d)
        params=stimulus(tmp)
        rate=run_pair(tmp, default, call)
        if os.environ.get('RAZ_TEST_LATE') == '1':
            arrivals = array.array('Q', (tmp/'source.times').read_bytes())
            presses = re.findall(r'^KEY 1 (\d+)', (tmp/'publisher.log').read_text(), re.M)
            delay = (int(presses[1])-arrivals[params[1]-3])/1e6
            print(f'Private tone preceded F5 by {delay:.2f} ms')
            assert 25 < delay < 40, 'Late press fell outside the test interval'
        analyze(tmp, rate, *params)
        if call:
            analyze(tmp, 48000, *params, name='far-end')


if __name__=='__main__':
    run()
