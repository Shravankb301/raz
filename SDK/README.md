# RAZ Direct for macOS

Receive the protected room mix from RAZ 5.5 or later in one local app. The receiver gets no private-note audio, transcript, or keyboard events. RAZ uses a local Unix socket and opens no network port. The receiving application controls what happens to the audio it receives. Only connect a receiver you trust.

## Try the level meter

With Python 3 installed, run this command from the SDK directory.

```sh
python3 -B raz_direct.py
```

1. Set up F5 in RAZ. Open **Relay → RAZ Direct → Local SDK receiver → Connect…** in RAZ 5.6. The meter shows the process ID to expect. Verify the path and ID in the approval sheet. For a Python receiver, the path identifies the interpreter. Inspect the script before running it.
2. Choose **Connect and start muted**. RAZ reads the physical mic continuously while active. The meter starts at silence. Tap F5 to open the room. Hold F5 and wait for **Local note** before speaking privately. Releasing leaves the room muted.
3. Click **Stop** in RAZ to end the session. A disconnect or blocked receiver stops delivery. Start the receiver again to request a fresh connection.

The meter does not save or forward audio. For another local program that accepts raw PCM on standard input, pipe `python3 -B raz_direct.py --stdout` into that program. The switch requires an actual pipe. Check the downstream program's recording and network settings first. The protocol carries live audio, including zeros when muted.

Zoom and Google Meet can use the optional RAZ Direct driver in 5.6 without this SDK. Neither route can protect a call that uses the physical mic. Do not run another physical mic capture in parallel.

## Integrate an app

Place the Python modules on your import path. The basic receiver uses only the standard library. Run the blocking loop on a dedicated thread and process the blocks promptly. The consumer must never fall back to a physical microphone.

```python
from raz_direct import listen, blocks

with listen() as server:
    connection, _ = server.accept()
    with connection:
        for block in blocks(connection):
            handle_room_pcm(block)
```

For aiortc, use the optional adapter with NumPy, PyAV and aiortc. See `experiments/aside/virtual/requirements.txt` in the RAZ project for tested versions. Accept the connection before starting a call and keep the receiver running while the call is active.

```python
import asyncio
from raz_direct import listen
from raz_webrtc import RAZDirectTrack

async def connect_raz():
    with listen() as server:
        server.setblocking(False)
        connection, _ = await asyncio.get_running_loop().sock_accept(server)
    return RAZDirectTrack(connection)
```

Add the returned track to the peer connection. Use its `stop()` method at teardown. It reads two blocks per Opus frame and ends on EOF, a socket error or a one-second timeout. It allows up to 60 seconds for initial approval. A receiver must treat an unexpected connection as untrusted. The example listener checks directory ownership and access, but does not authenticate a sender's code signature.

## Wire format

- Bind an AF_UNIX stream socket at `~/Library/Caches/RAZDirect/v1.sock` inside a private directory (0700). Set the socket mode to 0600 before listening. Never replace a live socket. If a previous receiver was killed unexpectedly, verify it has exited before removing its stale socket.
- RAZ initiates one connection on user request. It checks the socket type, owner, permissions and peer credentials, then shows the peer's executable path and PID for approval. An accepted connection alone does not imply consent. Do not send anything back. No header, metadata, reconnection or replay.
- After approval, read exactly 1,920 bytes per block. Each contains 480 mono little-endian float32 samples at 48 kHz derived from 16 kHz speech. The first blocks are silent. Read across short socket reads. Drop incomplete blocks at EOF. Close on stop. Never reuse consent across connections.
- The sender keeps the four-block gate and 40 ms minimum hold. It cancels unsent room blocks on a key press and stops on a short write or overflow. Already delivered audio cannot be retracted.
