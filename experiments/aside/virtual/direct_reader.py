"""Synthetic fixture only. Use the SDK over a test-local socket."""
from pathlib import Path
import struct
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'SDK'))
from raz_direct import blocks, listen

with listen('receiver.sock') as server:
    print('LISTENING', flush=True)
    conn, _ = server.accept()
    with conn, open('received.raw','xb',buffering=0) as raw, open('received.times','xb') as times:
        count = 0
        for packet in blocks(conn):
            arrival = time.clock_gettime_ns(time.CLOCK_MONOTONIC_RAW)
            raw.write(packet)
            count += 1
            times.write(struct.pack('<QQ',count*480,arrival))
            if count == 1:
                print('RECEIVING rate=48000 blocks=1', flush=True)
            if count > 3000:
                raise RuntimeError('Unexpected stream duration')
        print(f'RECEIVED blocks={count} samples={count*480}')
