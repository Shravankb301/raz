"""Single-session local RAZ Direct receiver for macOS. Standard library only."""
from contextlib import contextmanager
from pathlib import Path
import os
import socket
import stat

BLOCK = 480 * 4  # mono little-endian float32, 48 kHz, 10 ms
ENDPOINT = Path.home() / 'Library/Caches/RAZDirect/v1.sock'


@contextmanager
def listen(path=ENDPOINT):
    """Own the rendezvous only for this call. Never replace someone else's socket."""
    path = Path(path)
    path.parent.mkdir(mode=0o700, exist_ok=True)
    info = path.parent.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid() or info.st_mode & 0o077:
        raise PermissionError('RAZ Direct requires a private directory owned by the current user')
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        server.bind(str(path))
        identity = path.lstat()
        try:
            path.chmod(0o600)
            server.listen(1)
            yield server
        finally:
            try:
                if os.path.samestat(identity, path.lstat()):
                    path.unlink()
            except FileNotFoundError:
                pass


def blocks(connection):
    """Yield whole blocks only. Stop on disconnect. Never open a fallback mic."""
    while True:
        packet = connection.recv(BLOCK, socket.MSG_WAITALL)
        if not packet:
            return
        if len(packet) != BLOCK:
            raise ConnectionError('Truncated RAZ Direct packet')
        yield packet


def main():
    import argparse
    import sys
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stdout', action='store_true',
                        help='send protected f32le audio to a local pipe instead of showing levels')
    args = parser.parse_args()
    if args.stdout and not stat.S_ISFIFO(os.fstat(sys.stdout.fileno()).st_mode):
        parser.error('--stdout requires a pipe')
    with listen() as server:
        print(f'RAZ Direct receiver PID {os.getpid()}. Choose Relay → RAZ Direct → Connect…',
              file=sys.stderr, flush=True)
        connection, _ = server.accept()
        with connection:
            for index, packet in enumerate(blocks(connection)):
                if args.stdout:
                    sys.stdout.buffer.write(packet)
                    sys.stdout.buffer.flush()
                elif index % 10 == 0:
                    peak = max(abs(x) for x in memoryview(packet).cast("f"))
                    print(f'\rRoom level  {"█" * min(40, round(peak*80)):<40}', end='', flush=True)
    print('\nDisconnected.', file=sys.stderr)


if __name__ == '__main__':
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
