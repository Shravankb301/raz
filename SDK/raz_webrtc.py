"""Feed an approved RAZ Direct connection straight to an aiortc call."""
import asyncio
from fractions import Fraction

import av
import numpy as np
from aiortc import AudioStreamTrack, MediaStreamError
from raz_direct import BLOCK


class RAZDirectTrack(AudioStreamTrack):
    """One connection per track. Stop the track to close the session."""

    def __init__(self, connection):
        super().__init__()
        self.connection = connection
        self.connection.setblocking(False)
        self.offset = 0

    async def recv(self):
        if self.readyState != 'live':
            raise MediaStreamError
        loop = asyncio.get_running_loop()
        pcm = bytearray()
        try:
            # Opus consumes two 10 ms packets. No files or polling.
            while len(pcm) < 2 * BLOCK:
                part = await asyncio.wait_for(
                    loop.sock_recv(self.connection, 2 * BLOCK - len(pcm)),
                    timeout=60 if not self.offset and not pcm else 1)
                if not part:
                    raise ConnectionError('RAZ disconnected')
                pcm.extend(part)
        except (OSError, asyncio.TimeoutError) as error:
            self.stop()
            raise MediaStreamError from error
        samples = np.frombuffer(pcm, dtype='<f4')
        voice = (np.clip(samples, -1, 1) * 32767).astype('int16')
        frame = av.AudioFrame.from_ndarray(voice[None, :], format='s16', layout='mono')
        frame.pts = self.offset
        frame.sample_rate = 48000
        frame.time_base = Fraction(1, 48000)
        self.offset += len(voice)
        return frame

    def stop(self):
        self.connection.close()
        super().stop()
