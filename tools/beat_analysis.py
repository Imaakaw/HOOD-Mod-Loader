"""Finds the tempo and the kick/snare onsets of a song, to time the loader splash (splash/splash.json).

Usage: pip install miniaudio numpy ; python beat_analysis.py song.mp3
"""
import sys, miniaudio, numpy as np
d = miniaudio.decode_file(sys.argv[1], output_format=miniaudio.SampleFormat.FLOAT32, nchannels=1, sample_rate=22050)
x = np.frombuffer(d.samples, dtype=np.float32); sr = 22050
hop, win = 256, 1024
frames = np.lib.stride_tricks.sliding_window_view(x, win)[::hop]
S = np.log1p(10*np.abs(np.fft.rfft(frames*np.hanning(win), axis=1)))
fps = sr/hop
freqs = np.fft.rfftfreq(win, 1/sr)
def flux(mask): return np.concatenate([[0], np.maximum(0, np.diff(S[:, mask], axis=0)).sum(axis=1)])
full = flux(freqs > 0); low = flux(freqs < 120); snare = flux((freqs > 1500) & (freqs < 6000))
env = full - np.convolve(full, np.ones(32)/32, 'same')
ac = np.correlate(env[:int(60*fps)], env[:int(60*fps)], 'full')[int(60*fps)-1:]
cands = []
for lag in range(int(fps*60/220), int(fps*60/60)):
    if ac[lag] > ac[lag-1] and ac[lag] > ac[lag+1]: cands.append((ac[lag], 60*fps/lag))
print("tempo peaks:", [(round(b,1)) for a,b in sorted(cands, reverse=True)[:6]])
def peaks(sig, t0, t1, k):
    a, b = int(t0*fps), int(t1*fps); s = sig[a:b]; thr = s.mean() + k*s.std(); out=[]
    for i in range(1, len(s)-1):
        if s[i] > thr and s[i] >= s[i-1] and s[i] >= s[i+1]:
            t = (a+i)/fps
            if not out or t - out[-1] > 0.1: out.append(round(t,3))
    return out
print("low onsets 2-14s:", peaks(low, 2, 14, 1.5))
print("snare onsets 2-14s:", peaks(snare, 2, 14, 1.8))
