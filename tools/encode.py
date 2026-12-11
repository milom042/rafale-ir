"""Reference encoder (Python) for the ElkSmart/Ocrustar dongle transmit frame.
Used to produce the golden bytes that the Swift app checks at startup."""
import sys

def nec_timings(d, s, f, gap=40000):
    t = [9000, 4500]
    for b in (d, s, f, (~f) & 0xFF):
        for i in range(8):
            t += [560, 1690 if (b >> i) & 1 else 560]
    t += [560, gap]
    return t

def enc_small(v):
    return int(v / 16.0 + 0.5) & 0xFF

def leb(v, fix_ff):
    out = []
    while True:
        b = v & 0x7F; v >>= 7
        if v: b |= 0x80
        if fix_ff and b == 0xFF: b = 0xFE
        out.append(b)
        if not v: return out

def enc_stream(v):
    if v > 2032: return leb(v, False)
    if v in (0, 1): return [v]
    return [enc_small(v)]

def enc_pairdef(v):
    if v > 2032: return leb(v, True)
    if v in (0, 1): return [v]
    return [enc_small(v)]

def wavzip(t):
    pairs = [(t[i], t[i + 1]) for i in range(0, len(t) - 1, 2)]
    order, counts = [], {}
    for p in pairs:
        if p not in counts: order.append(p)
        counts[p] = counts.get(p, 0) + 1
    if len(order) >= 2:
        srt = sorted(order, key=lambda p: -counts[p])  # stable, like Kotlin sortedWith
        d2, d3 = srt[0], srt[1]
        if (d2[0] & 0xFFFF) + (d2[1] & 0xFFFF) > (d3[0] & 0xFFFF) + (d3[1] & 0xFFFF):
            d2, d3 = d3, d2
        stream = []
        for p in pairs:
            stream += [0] if p == d2 else [1] if p == d3 else [p[0], p[1]]
    else:
        d2 = d3 = (0, 0)
        stream = [x for p in pairs for x in p]
    out = enc_pairdef(d3[0]) + enc_pairdef(d3[1]) + enc_pairdef(d2[0]) + enc_pairdef(d2[1]) + [0xFF] * 3
    for v in stream: out += enc_stream(v)
    return out

def mangle(b):
    b &= 0xFF
    r = int('{:08b}'.format(b)[::-1], 2)
    return (~r) & 0xFF

def frame(payload, freq=38000):
    fa = freq + 524287
    n = len(payload)
    return [0xFF] * 4 + [mangle(fa >> 8), mangle(fa >> 16), mangle(fa), mangle(n >> 8), mangle(n)] + payload

# Checks against the published vectors
assert mangle(0x94) == 0xD6
assert frame([0xAA, 0xBB]) == [0xFF, 0xFF, 0xFF, 0xFF, 0xD6, 0xEF, 0x09, 0xFF, 0xBF, 0xAA, 0xBB]
assert wavzip([560, 560, 560, 560]) == [0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0x23, 0x23, 0x23, 0x23]
assert wavzip([608, 1648, 608, 512, 608, 512])[:4] == [0x26, 0x67, 0x26, 0x20]

if __name__ == '__main__':
    args = [int(x) for x in sys.argv[1:]] or [131, 85, 144]
    d, s, f = args[:3]
    repeats = args[3] if len(args) > 3 else 1  # >1 = one held press, like the app's burst
    fr = frame(wavzip(nec_timings(d, s, f) * repeats))
    print(len(fr), ' '.join('%02X' % b for b in fr))
