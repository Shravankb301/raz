"""Exercise the SDK track end to end using only synthetic speech and local peers."""
import asyncio
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

import test as harness
from call import connect
sys.path.insert(0, str(harness.ROOT / 'SDK'))
from raz_direct import listen
from raz_webrtc import RAZDirectTrack


def run():
    if not __debug__:
        raise RuntimeError('Enable assertions')
    harness.OUT.mkdir(parents=True, exist_ok=True)
    os.environ['RAZ_TEST_LATE'] = '1'
    os.environ['RAZ_LOW_LATENCY'] = '0'
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        params = harness.stimulus(tmp)
        with listen(tmp/'receiver.sock') as server:
            server.settimeout(5)
            args = [harness.BIN, '--virtual-fixture', '--direct']
            publisher = subprocess.Popen(args, cwd=tmp, stdout=subprocess.PIPE, text=True)
            try:
                assert 'route=direct' in harness.ready(publisher, 'READY')
                conn, _ = server.accept()
                track = RAZDirectTrack(conn)
                with conn, patch('aioice.ice.get_host_addresses', return_value=['127.0.0.1']):
                    asyncio.run(asyncio.wait_for(connect(tmp, publisher, track), 18))
                assert publisher.wait(timeout=2) == 0
                harness.analyze(tmp, 48000, *params, name='far-end')
            finally:
                if publisher.poll() is None:
                    publisher.terminate()
                    publisher.wait(timeout=3)


if __name__ == '__main__':
    run()
