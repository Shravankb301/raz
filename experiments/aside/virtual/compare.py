"""Compare dedicated virtual devices. Run Tools/bench-build first."""
import argparse
import csv
import json
import os
from pathlib import Path
import subprocess
import sys

import numpy as np

from test import HERE, OUT, ROOT

ROUTES = ('raz', 'blackhole', 'loopback')
MODES = ('protected', 'direct')
SINKS = ('received', 'far-end', 'key-to-hud')


def trial(folder, route, mode, run):
    env = dict(os.environ, RAZ_TEST_BIN=str(ROOT/'.build/compare-raz'),
               RAZ_LOW_LATENCY=str(int(mode == 'direct')))
    env.pop('RAZ_BENCH_ROUTE', None)
    env['RAZ_DIRECT'] = '1' if route == 'raz-link' else '0'
    if route not in ('raz', 'raz-link'):
        env['RAZ_BENCH_ROUTE'] = route
    name = f'{route}-{run}-{mode}'
    path = folder/(name+'.json')
    print(name, flush=True)
    subprocess.run([sys.executable, '-B', HERE/'latency.py', '--runs', '1', '--out', path],
                   env=env, check=True)
    result, = json.loads(path.read_text())
    if mode == 'protected':
        assert min(result['received']) >= 40
    return result


def report(results, dest):
    with dest.open('w', newline='') as out:
        writer = csv.writer(out)
        writer.writerow(['route','mode','run','sink','marker','ms'])
        for (route, mode), runs in results.items():
            for sink in SINKS:
                values = []
                for run, data in enumerate(runs, 1):
                    assert len(data[sink]) == (6 if sink == 'key-to-hud' else 48)
                    for i, ms in enumerate(data[sink], 1):
                        writer.writerow([route, mode, run, sink, i, ms])
                    values.extend(data[sink])
                print(f'{route:10} {mode:10} {sink:10} n={len(values):3} '
                      f'median={np.median(values):6.2f} p95={np.percentile(values,95):6.2f} ms')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runs', type=int, choices=range(1,11), default=3)
    parser.add_argument('--mode', choices=MODES, help='only run this mode')
    parser.add_argument('--include-link', action='store_true', help='add the protected RAZ Direct SDK receiver')
    parser.add_argument('--out', type=Path, default=OUT/'comparison')
    args = parser.parse_args()
    if not __debug__:
        raise RuntimeError('Enable assertions')
    args.out.mkdir(exist_ok=True, parents=True)
    modes = (args.mode,) if args.mode else MODES
    if args.include_link and args.mode != 'protected':
        parser.error('RAZ Direct always requires --mode protected')
    routes = ROUTES + (('raz-link',) if args.include_link else ())
    results = {(r,m): [] for m in modes for r in routes}
    for i in range(args.runs):
        for mode in modes:
            for j in range(len(routes)):
                route = routes[(j-i) % len(routes)]
                results[route,mode].append(trial(args.out, route, mode, i+1))
    report(results, args.out/'measurements.csv')


if __name__ == '__main__':
    main()
