"""Live duplex WebRTC call. Both peers stay on loopback, with no STUN service."""
import asyncio
import time
from fractions import Fraction
from unittest.mock import patch

import av
import numpy as np
from aiortc import AudioStreamTrack, RTCConfiguration, RTCPeerConnection, RTCRtpSender

import test as harness


class Audio(AudioStreamTrack):
    def __init__(self, path=None):
        super().__init__()
        self.path = path
        self.offset = 0
        self.start = None

    async def recv(self):
        if self.path:
            # Tail the independent Core Audio receiver in real time. It writes
            # only complete float samples pulled from the public virtual UID.
            end = self.offset + 960
            while not self.path.exists() or self.path.stat().st_size < end * 4:
                await asyncio.sleep(.003)
            samples = np.fromfile(self.path, dtype='<f4', count=960, offset=self.offset * 4)
            samples = np.clip(samples, -1, 1) * 32767
        else:
            loop = asyncio.get_running_loop()
            if self.start is None:
                self.start = loop.time()
            await asyncio.sleep(max(0, self.start + self.offset/48000 - loop.time()))
            samples = 4000 * np.sin(2*np.pi*440*(np.arange(960)+self.offset)/48000)
        frame = av.AudioFrame.from_ndarray(samples.astype('int16')[None, :], format='s16', layout='mono')
        frame.pts = self.offset
        frame.sample_rate = 48000
        frame.time_base = Fraction(1, 48000)
        self.offset += 960
        return frame


async def record(track, sink, arrivals):
    converter = av.AudioResampler(format='flt', layout='mono', rate=48000)
    while True:
        for frame in converter.resample(await track.recv()):
            timestamp = time.clock_gettime_ns(time.CLOCK_MONOTONIC_RAW)
            sink.extend(frame.to_ndarray().tobytes())
            arrivals.append((len(sink)//4, timestamp))


async def connect(tmp, publisher, source=None):
    local, remote = [RTCPeerConnection(RTCConfiguration(iceServers=[])) for _ in range(2)]
    sinks = [bytearray(), bytearray()]
    tasks = []
    times = [[], []]
    opus = [c for c in RTCRtpSender.getCapabilities('audio').codecs if c.mimeType.lower() == 'audio/opus']
    assert opus
    for pc, audio, sink, stamps in zip((local, remote), (source if source is not None else Audio(tmp/'received.raw'), Audio()), sinks, times):
        transceiver = pc.addTransceiver(audio, direction='sendrecv')
        transceiver.setCodecPreferences(opus)

        @pc.on('track')
        def on_track(track, dest=sink, arrivals=stamps):
            tasks.append(asyncio.create_task(record(track, dest, arrivals)))

    try:
        await local.setLocalDescription(await local.createOffer())
        await remote.setRemoteDescription(local.localDescription)
        await remote.setLocalDescription(await remote.createAnswer())
        await local.setRemoteDescription(remote.localDescription)
        for pc in (local, remote):
            assert 'opus/48000' in pc.localDescription.sdp.lower()
            assert '127.0.0.1' in pc.localDescription.sdp
        while not all(len(sink) >= 4800*4 for sink in sinks):
            await asyncio.sleep(.01)
        assert all(pc.connectionState == 'connected' for pc in (local, remote))
        print('Connected both WebRTC participants over loopback. Receiving Opus in both directions.', flush=True)
        (tmp/'reader.ready').touch()
        while publisher.poll() is None:
            await asyncio.sleep(.02)
        assert publisher.returncode == 0
        for name, pc in [('caller', local), ('far end', remote)]:
            stats = (await pc.getStats()).values()
            inbound = next(s for s in stats if s.type=='inbound-rtp')
            transport = next(s for s in stats if s.type=='transport')
            print(f'{name}: DTLS {transport.dtlsState}, received {inbound.packetsReceived}, lost {inbound.packetsLost}')
            assert transport.dtlsState=='connected' and inbound.packetsReceived>300 and inbound.packetsLost==0
        back = np.frombuffer(bytes(sinks[0]), dtype='<f4')[-48000:]
        assert np.abs(np.fft.rfft(back)).argmax() == 440, 'Return voice channel missing'
        (tmp/'far-end.raw').write_bytes(sinks[1])
        if (tmp/'benchmark').exists():
            np.asarray(times[1], dtype='<u8').tofile(tmp/'far-end.times')
    finally:
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        await asyncio.gather(local.close(), remote.close())


def call(tmp, rate, publisher):
    assert rate == 48000, 'This WebRTC check requires a 48 kHz virtual input'
    with patch('aioice.ice.get_host_addresses', return_value=['127.0.0.1']):
        asyncio.run(asyncio.wait_for(connect(tmp, publisher), 18))


if __name__ == '__main__':
    harness.run(call)
