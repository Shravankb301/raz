"""Measure synthetic block submission to public input and remote Opus decode."""
import argparse
import json
import os
from pathlib import Path
import re
import tempfile

import numpy as np

from call import call
import test as harness
from demo import DOWN, UP, RESET, TICK, ZERO


def markers(tmp):
    records = []
    offsets = []

    def add(event, frames):
        records.extend(zip([event] + [TICK]*(len(frames)-1), frames))

    def burst():
        pulse = harness.tone(1000)[:3]
        for i in range(24):
            offsets.append(len(records))
            add(TICK, pulse+[ZERO]*(12+i%5))

    add(RESET, [ZERO]*20)
    add(DOWN, [ZERO]*10)
    add(UP, [ZERO]*35)
    burst()
    private = harness.tone(1700)*4
    add(DOWN, private)
    add(UP, [ZERO]*60)
    add(DOWN, [ZERO]*10)
    add(UP, [ZERO]*35)
    burst()
    add(TICK, [ZERO]*20)
    (tmp/'events').write_bytes(b''.join(bytes([k])+pcm for k,pcm in records))
    (tmp/'benchmark').touch()
    return offsets, b''.join(private)


def timings(tmp, name, source):
    samples = np.fromfile(tmp/(name+'.raw'), dtype='<f4')
    timestamps = np.fromfile(tmp/(name+'.times'), dtype='<u8').reshape(-1, 2)
    # Require strong pulse onsets with silent gaps. Every public marker
    # must arrive and any extra signal in the held interval fails the run.
    loud = np.flatnonzero(abs(samples) > .035)
    starts = loud[np.r_[True, np.diff(loud) > 2400]]
    assert len(starts) == len(source), (name, len(starts), len(source))
    assert np.max(abs(samples[starts[23]+4800:starts[24]-4800])) < .0001
    arrivals = timestamps[np.searchsorted(timestamps[:,0], starts, side='right'),1]
    ms = (arrivals.astype('int64')-source.astype('int64'))/1e6
    assert np.min(ms) > 0 and np.max(ms) < 600, ms
    return ms.tolist()


def measure():
    active, default = harness.state()
    if active and os.environ.get('RAZ_DIRECT') != '1':
        raise RuntimeError('Stop Virtual Mic before measuring')
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        offsets, private = markers(tmp)
        rate = harness.run_pair(tmp, default, call)
        assert rate == 48000 and (tmp/'local.raw').read_bytes() == private
        submitted = np.fromfile(tmp/'source.times', dtype='<u8')[offsets]
        data = {name: timings(tmp, name, submitted) for name in ('received','far-end')}
        log = (tmp/'publisher.log').read_text()
        keys = [int(t) for t in re.findall(r'^KEY \d+ (\d+)', log, re.M)]
        hud = [int(t) for t in re.findall(r'^HUD [123] (\d+)', log, re.M)][1:]
        assert len(keys) == len(hud) == 6
        data['key-to-hud'] = [(h-k)/1e6 for h,k in zip(hud,keys)]
        assert min(data['key-to-hud']) >= 0
        data['buffers'] = re.search(r'^BUFFERS (.*)', log, re.M).group(1)
        return data


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError('Enable assertions')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runs', type=int, choices=range(1,11), default=1)
    parser.add_argument('--out', type=Path, default=harness.OUT/'latency.json')
    args = parser.parse_args()
    results = []
    for _ in range(args.runs):
        results.append(measure())
        args.out.parent.mkdir(exist_ok=True,parents=True)
        args.out.write_text(json.dumps(results, indent=2)+'\n')
        for name in ('received', 'far-end', 'key-to-hud'):
            values = np.concatenate([r[name] for r in results])
            print(f'{name} n={len(values)} median={np.median(values):.2f} ms p95={np.percentile(values,95):.2f} ms', flush=True)
