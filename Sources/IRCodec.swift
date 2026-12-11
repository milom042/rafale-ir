import Foundation

/// Encodes IR signals in the format the ElkSmart / Ocrustar USB-C dongle expects
/// over its iPhone accessory channel ("com.OCRUSTAR.protocol").
/// Frame: FF FF FF FF, 3 bytes carrier frequency, 2 bytes length, then the
/// pulse list compressed with the vendor's "WAVZip" scheme.
enum IRCodec {
    static let defaultFrequency = 38_000

    /// NEC / NECext timings in microseconds: mark, space, mark, space...
    static func necTimings(device: Int, subdevice: Int, function: Int, gap: Int = 40_000) -> [Int] {
        var t = [9000, 4500]
        for byte in [device, subdevice, function, ~function & 0xFF] {
            for bit in 0..<8 {
                t.append(560)
                t.append((byte >> bit) & 1 == 1 ? 1690 : 560)
            }
        }
        t.append(560)
        t.append(gap)
        return t
    }

    /// Complete transmit frame for one NEC code.
    static func necFrame(device: Int, subdevice: Int, function: Int) -> [UInt8] {
        necHeld(device: device, subdevice: subdevice, function: function, repeats: 1)
    }

    /// One message holding the code `repeats` times, 40 ms apart: this is exactly what a
    /// real Epson remote emits while the button is held down, so the projector sees
    /// ONE long press (it never reads it as "power on" then "power off").
    static func necHeld(device: Int, subdevice: Int, function: Int, repeats: Int) -> [UInt8] {
        let one = necTimings(device: device, subdevice: subdevice, function: function)
        let all = Array([[Int]](repeating: one, count: max(1, repeats)).joined())
        return frame(payload: wavzip(all))
    }

    // MARK: - pieces

    /// Bit-reverse a byte, then invert it.
    static func mangle(_ value: Int) -> UInt8 {
        let b = UInt8(value & 0xFF)
        var r: UInt8 = 0
        for i in 0..<8 where (b >> i) & 1 == 1 { r |= 1 << (7 - i) }
        return ~r
    }

    static func frame(payload: [UInt8], frequency: Int = defaultFrequency) -> [UInt8] {
        let f = frequency + 524_287
        let n = payload.count
        return [0xFF, 0xFF, 0xFF, 0xFF,
                mangle(f >> 8), mangle(f >> 16), mangle(f),
                mangle(n >> 8), mangle(n)] + payload
    }

    private static func leb128(_ value: Int, fixFF: Bool) -> [UInt8] {
        var v = value
        var out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 { b |= 0x80 }
            if fixFF && b == 0xFF { b = 0xFE }
            out.append(b)
        } while v != 0
        return out
    }

    private static func encode(_ v: Int, fixFF: Bool) -> [UInt8] {
        if v > 2032 { return leb128(v, fixFF: fixFF) }
        if v == 0 || v == 1 { return [UInt8(v)] }
        return [UInt8(Int(Double(v) / 16.0 + 0.5) & 0xFF)]
    }

    private struct Pair: Hashable { let mark: Int; let space: Int; var sum: Int { (mark & 0xFFFF) + (space & 0xFFFF) } }

    static func wavzip(_ timings: [Int]) -> [UInt8] {
        var pairs: [Pair] = []
        var i = 0
        while i + 1 < timings.count {
            pairs.append(Pair(mark: timings[i], space: timings[i + 1]))
            i += 2
        }
        var counts: [Pair: Int] = [:]
        var order: [Pair] = []
        for p in pairs {
            if counts[p] == nil { order.append(p) }
            counts[p, default: 0] += 1
        }

        var zero = Pair(mark: 0, space: 0), one = Pair(mark: 0, space: 0)
        var stream: [Int] = []
        if order.count >= 2 {
            // Most frequent first; ties keep first-seen order (stable sort).
            let ranked = order.enumerated().sorted {
                let a = counts[$0.element]!, b = counts[$1.element]!
                return a != b ? a > b : $0.offset < $1.offset
            }.map(\.element)
            zero = ranked[0]
            one = ranked[1]
            if zero.sum > one.sum { swap(&zero, &one) }
            for p in pairs {
                if p == zero { stream.append(0) }
                else if p == one { stream.append(1) }
                else { stream += [p.mark, p.space] }
            }
        } else {
            for p in pairs { stream += [p.mark, p.space] }
        }

        var out: [UInt8] = []
        out += encode(one.mark, fixFF: true)
        out += encode(one.space, fixFF: true)
        out += encode(zero.mark, fixFF: true)
        out += encode(zero.space, fixFF: true)
        out += [0xFF, 0xFF, 0xFF]
        for v in stream { out += encode(v, fixFF: false) }
        return out
    }

    /// Known-good bytes (computed with tools/encode.py, checked against published vectors).
    static let epsonPowerGolden: [UInt8] = [
        0xFF, 0xFF, 0xFF, 0xFF, 0xD6, 0xEF, 0x09, 0xFF, 0x0B, 0x23, 0x6A, 0x23, 0x23, 0xFF, 0xFF, 0xFF,
        0xA8, 0x46, 0x94, 0x23, 0x01, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x01, 0x00, 0x01, 0x00,
        0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x01, 0x01, 0x01, 0x01, 0x01,
        0x00, 0x01, 0x01, 0x00, 0x23, 0xC0, 0xB8, 0x02,
    ]

    static var selfTestPassed: Bool {
        necFrame(device: 131, subdevice: 85, function: 144) == epsonPowerGolden
            && frame(payload: [0xAA, 0xBB]) == [0xFF, 0xFF, 0xFF, 0xFF, 0xD6, 0xEF, 0x09, 0xFF, 0xBF, 0xAA, 0xBB]
    }
}
