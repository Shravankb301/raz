"""Fail-closed tests of the app's synthetic-only RAZ Direct entry point."""
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

from test import BIN, ROOT
sys.path.insert(0, str(ROOT / 'SDK'))
from raz_direct import BLOCK, listen


def test(case):
    args = [BIN, '--virtual-fixture', '--direct']
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        endpoint = tmp/'receiver.sock'
        (tmp/'events').write_bytes(bytes([4])+bytes(320)+bytes(321*100))
        if case == 'missing':
            result = subprocess.run(args, cwd=tmp, timeout=4)
            assert result.returncode == 1
            return
        with listen(endpoint) as server:
            server.settimeout(4)
            if case == 'unsafe permissions':
                endpoint.chmod(0o666)
            if case == 'unguarded':
                args.append('--low-latency')
            with subprocess.Popen(args, cwd=tmp, stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE) as p:
                try:
                    if case in ('disconnect','backpressure','unexpected input'):
                        client, _ = server.accept()
                        with client:
                            client.settimeout(2)
                            assert client.recv(BLOCK, socket.MSG_WAITALL) == bytes(BLOCK)
                            if case == 'disconnect':
                                client.close()
                            if case == 'unexpected input':
                                client.sendall(b'hello')
                            assert p.wait(timeout=4) == 1
                    out, err = p.communicate(timeout=4)
                    assert p.returncode == 1, (out,err)
                    if case in ('unsafe permissions','unguarded'):
                        assert b'READY' not in out
                    else:
                        assert b'Route stopped' in err, (out,err)
                    assert not (tmp/'local.raw').exists()
                finally:
                    if p.poll() is None:
                        p.kill()


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError('Enable assertions')
    for scenario in ('missing', 'unsafe permissions', 'unguarded', 'disconnect',
                     'unexpected input', 'backpressure'):
        test(scenario)
        print('PASS', scenario)
