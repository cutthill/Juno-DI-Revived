import Foundation

/// The 9 addressable SysEx sub-blocks of a JUNO-Di Patch (MIDI Implementation p. 10, pp. 15–19).
public enum PatchSubBlock: Int, CaseIterable, Codable, Sendable {
    case common = 0
    case mfx = 1
    case chorus = 2
    case reverb = 3
    case tmt = 4
    case tone1 = 5
    case tone2 = 6
    case tone3 = 7
    case tone4 = 8

    public static func tone(_ index: Int) -> PatchSubBlock {
        switch max(0, min(3, index)) {
        case 0: return .tone1
        case 1: return .tone2
        case 2: return .tone3
        default: return .tone4
        }
    }

    /// 3-byte 7-bit sub-block offset relative to the Patch base address (`1F 00 00 00` or `30 xx 00 00`).
    public var subBlockOffsetBytes: (UInt8, UInt8, UInt8) {
        switch self {
        case .common: return (0x00, 0x00, 0x00)
        case .mfx:    return (0x00, 0x02, 0x00)
        case .chorus: return (0x00, 0x04, 0x00)
        case .reverb: return (0x00, 0x06, 0x00)
        case .tmt:    return (0x00, 0x10, 0x00)
        case .tone1:  return (0x00, 0x20, 0x00)
        case .tone2:  return (0x00, 0x22, 0x00)
        case .tone3:  return (0x00, 0x24, 0x00)
        case .tone4:  return (0x00, 0x26, 0x00)
        }
    }

    /// Exact byte count of each block using 7-bit Roland size definitions:
    /// - Common: `00 50` = 80
    /// - MFX:    `01 11` = 128 + 17 = 145
    /// - Chorus: `00 54` = 84
    /// - Reverb: `00 53` = 83
    /// - TMT:    `00 29` = 41
    /// - Tone:   `01 1A` = 128 + 26 = 154
    public var byteCount: Int {
        switch self {
        case .common: return 80
        case .mfx:    return 145
        case .chorus: return 84
        case .reverb: return 83
        case .tmt:    return 41
        case .tone1, .tone2, .tone3, .tone4: return 154
        }
    }

    public func address(fromPatchBase base: RolandAddress) -> RolandAddress {
        let (o1, o2, o3) = subBlockOffsetBytes
        return base.addingSubBlock(o1, o2, o3)
    }
}

/// Minimal byte slice representing a single parameter change ready to transmit via `DT1`.
public struct PatchWriteSlice: Equatable, Sendable {
    public let subBlock: PatchSubBlock
    public let byteOffset: Int
    public let bytes: [UInt8]

    public init(subBlock: PatchSubBlock, byteOffset: Int, bytes: [UInt8]) {
        self.subBlock = subBlock
        self.byteOffset = byteOffset
        self.bytes = bytes
    }

    public func absoluteAddress(patchBase: RolandAddress) -> RolandAddress {
        subBlock.address(fromPatchBase: patchBase).addingByteOffset(byteOffset)
    }
}

// MARK: - Setup Block (`01 00 00 00`, 52 bytes)

public struct JunoSetupState: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 52 {
            self.rawBytes = Array(rawBytes.prefix(52))
        } else {
            var b = Array(repeating: UInt8(0), count: 52)
            b[0x00] = 0 // PATCH mode
            b[0x01] = 85; b[0x02] = 64; b[0x03] = 0
            b[0x04] = 87; b[0x05] = 0;  b[0x06] = 0
            b[0x0A] = 1;  b[0x0D] = 1;  b[0x0E] = 1
            b[0x12] = 64; b[0x13] = 64
            self.rawBytes = b
        }
    }

    public var soundMode: Int {
        get { Int(rawBytes[0x00] & 0x07) }
        set { rawBytes[0x00] = UInt8(max(0, min(4, newValue))) }
    }

    public var soundModeName: String {
        let idx = soundMode
        return idx < JunoCatalogs.soundModes.count ? JunoCatalogs.soundModes[idx] : "MODE \(idx)"
    }

    public var performanceBankMSB: UInt8 { rawBytes[0x01] }
    public var performanceBankLSB: UInt8 { rawBytes[0x02] }
    public var performanceProgram: UInt8 { rawBytes[0x03] }

    public var patchBankMSB: UInt8 { rawBytes[0x04] }
    public var patchBankLSB: UInt8 { rawBytes[0x05] }
    public var patchProgram: UInt8 { rawBytes[0x06] }

    public var mfx1Switch: Bool {
        get { rawBytes[0x0A] != 0 }
        set { rawBytes[0x0A] = newValue ? 1 : 0 }
    }
    public var chorusSwitch: Bool {
        get { rawBytes[0x0D] != 0 }
        set { rawBytes[0x0D] = newValue ? 1 : 0 }
    }
    public var reverbSwitch: Bool {
        get { rawBytes[0x0E] != 0 }
        set { rawBytes[0x0E] = newValue ? 1 : 0 }
    }
    public var transpose: Int {
        get { Int(rawBytes[0x12]) - 64 }
        set { rawBytes[0x12] = UInt8(max(59, min(70, newValue + 64))) }
    }
    public var octaveShift: Int {
        get { Int(rawBytes[0x13]) - 64 }
        set { rawBytes[0x13] = UInt8(max(61, min(67, newValue + 64))) }
    }
    public var arpeggioSwitch: Bool {
        get { rawBytes[0x19] != 0 }
        set { rawBytes[0x19] = newValue ? 1 : 0 }
    }
}

// MARK: - Patch Common (`+00 00 00`, 80 bytes)

public struct JunoPatchCommon: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 80 {
            self.rawBytes = Array(rawBytes.prefix(80))
        } else {
            var b = Array(repeating: UInt8(0), count: 80)
            let defaultName = Array("INIT PATCH  ".utf8)
            for i in 0..<12 { b[i] = defaultName[i] }
            b[0x0C] = 1   // Ac.Piano / default category
            b[0x0E] = 120 // Patch Level
            b[0x0F] = 64  // Pan Center
            b[0x10] = 0   // Priority LAST
            b[0x11] = 64  // Coarse Tune 0
            b[0x12] = 64  // Fine Tune 0
            b[0x13] = 64  // Octave Shift 0
            b[0x16] = 1   // POLY
            b[0x22] = 64  // Cutoff Offset 0
            b[0x23] = 64  // Resonance Offset 0
            b[0x24] = 64  // Attack Offset 0
            b[0x25] = 64  // Release Offset 0
            b[0x26] = 64  // Velocity Sens Offset 0
            b[0x27] = 0   // Output MFX
            b[0x29] = 2   // Bend Up 2
            b[0x2A] = 2   // Bend Down 2
            // Matrix sens defaults = 64 (0)
            for bus in 0..<4 {
                let base = 0x2B + bus * 9
                for dest in 0..<4 {
                    b[base + 2 + dest * 2] = 64
                }
            }
            b[0x4F] = 1
            self.rawBytes = b
        }
    }

    public var name: String {
        get {
            let chars = rawBytes[0..<12].map { b -> Character in
                let clamped = (b >= 32 && b <= 125) ? b : 32
                return Character(UnicodeScalar(clamped))
            }
            return String(chars).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        }
        set {
            let ascii = newValue.prefix(12).map { ch -> UInt8 in
                if let val = ch.asciiValue, val >= 32 && val <= 125 {
                    return val
                }
                return 32
            }
            for i in 0..<12 {
                rawBytes[i] = i < ascii.count ? ascii[i] : 32
            }
        }
    }

    public var paddedNameBytes: [UInt8] {
        Array(rawBytes[0..<12])
    }

    public var categoryID: Int {
        get { Int(rawBytes[0x0C]) }
        set { rawBytes[0x0C] = UInt8(max(0, min(127, newValue))) }
    }

    public var level: Int {
        get { Int(rawBytes[0x0E]) }
        set { rawBytes[0x0E] = UInt8(max(0, min(127, newValue))) }
    }

    public var pan: Int {
        get { Int(rawBytes[0x0F]) }
        set { rawBytes[0x0F] = UInt8(max(0, min(127, newValue))) }
    }

    public var priority: Int {
        get { Int(rawBytes[0x10] & 0x01) }
        set { rawBytes[0x10] = UInt8(max(0, min(1, newValue))) }
    }

    public var coarseTune: Int {
        get { Int(rawBytes[0x11]) - 64 }
        set { rawBytes[0x11] = UInt8(max(16, min(112, newValue + 64))) }
    }

    public var fineTune: Int {
        get { Int(rawBytes[0x12]) - 64 }
        set { rawBytes[0x12] = UInt8(max(14, min(114, newValue + 64))) }
    }

    public var octaveShift: Int {
        get { Int(rawBytes[0x13]) - 64 }
        set { rawBytes[0x13] = UInt8(max(61, min(67, newValue + 64))) }
    }

    public var stretchTuneDepth: Int {
        get { Int(rawBytes[0x14] & 0x03) }
        set { rawBytes[0x14] = UInt8(max(0, min(3, newValue))) }
    }

    public var analogFeel: Int {
        get { Int(rawBytes[0x15]) }
        set { rawBytes[0x15] = UInt8(max(0, min(127, newValue))) }
    }

    public var isPoly: Bool {
        get { rawBytes[0x16] != 0 }
        set { rawBytes[0x16] = newValue ? 1 : 0 }
    }

    public var legatoSwitch: Bool {
        get { rawBytes[0x17] != 0 }
        set { rawBytes[0x17] = newValue ? 1 : 0 }
    }

    public var legatoRetrigger: Bool {
        get { rawBytes[0x18] != 0 }
        set { rawBytes[0x18] = newValue ? 1 : 0 }
    }

    public var portamentoSwitch: Bool {
        get { rawBytes[0x19] != 0 }
        set { rawBytes[0x19] = newValue ? 1 : 0 }
    }

    public var portamentoMode: Int {
        get { Int(rawBytes[0x1A] & 0x01) }
        set { rawBytes[0x1A] = UInt8(max(0, min(1, newValue))) }
    }

    public var portamentoType: Int {
        get { Int(rawBytes[0x1B] & 0x01) }
        set { rawBytes[0x1B] = UInt8(max(0, min(1, newValue))) }
    }

    public var portamentoStart: Int {
        get { Int(rawBytes[0x1C] & 0x01) }
        set { rawBytes[0x1C] = UInt8(max(0, min(1, newValue))) }
    }

    public var portamentoTime: Int {
        get { Int(rawBytes[0x1D]) }
        set { rawBytes[0x1D] = UInt8(max(0, min(127, newValue))) }
    }

    public var cutoffOffset: Int {
        get { Int(rawBytes[0x22]) - 64 }
        set { rawBytes[0x22] = UInt8(max(1, min(127, newValue + 64))) }
    }

    public var resonanceOffset: Int {
        get { Int(rawBytes[0x23]) - 64 }
        set { rawBytes[0x23] = UInt8(max(1, min(127, newValue + 64))) }
    }

    public var attackTimeOffset: Int {
        get { Int(rawBytes[0x24]) - 64 }
        set { rawBytes[0x24] = UInt8(max(1, min(127, newValue + 64))) }
    }

    public var releaseTimeOffset: Int {
        get { Int(rawBytes[0x25]) - 64 }
        set { rawBytes[0x25] = UInt8(max(1, min(127, newValue + 64))) }
    }

    public var velocitySensOffset: Int {
        get { Int(rawBytes[0x26]) - 64 }
        set { rawBytes[0x26] = UInt8(max(1, min(127, newValue + 64))) }
    }

    public var outputAssign: Int {
        get { Int(rawBytes[0x27] & 0x0F) }
        set { rawBytes[0x27] = UInt8(max(0, min(13, newValue))) }
    }

    public var tmtControlSwitch: Bool {
        get { rawBytes[0x28] != 0 }
        set { rawBytes[0x28] = newValue ? 1 : 0 }
    }

    public var pitchBendRangeUp: Int {
        get { Int(rawBytes[0x29]) }
        set { rawBytes[0x29] = UInt8(max(0, min(48, newValue))) }
    }

    public var pitchBendRangeDown: Int {
        get { Int(rawBytes[0x2A]) }
        set { rawBytes[0x2A] = UInt8(max(0, min(48, newValue))) }
    }

    // Matrix Control 1...4 (`bus` 0...3, `slot` 0...3)
    public func matrixSource(bus: Int) -> Int {
        let idx = 0x2B + max(0, min(3, bus)) * 9
        return Int(rawBytes[idx])
    }

    public mutating func setMatrixSource(bus: Int, source: Int) -> PatchWriteSlice {
        let idx = 0x2B + max(0, min(3, bus)) * 9
        let v = UInt8(max(0, min(109, source)))
        rawBytes[idx] = v
        return PatchWriteSlice(subBlock: .common, byteOffset: idx, bytes: [v])
    }

    public func matrixDestination(bus: Int, slot: Int) -> Int {
        let idx = 0x2B + max(0, min(3, bus)) * 9 + 1 + max(0, min(3, slot)) * 2
        return Int(rawBytes[idx])
    }

    public mutating func setMatrixDestination(bus: Int, slot: Int, destination: Int) -> PatchWriteSlice {
        let idx = 0x2B + max(0, min(3, bus)) * 9 + 1 + max(0, min(3, slot)) * 2
        let v = UInt8(max(0, min(33, destination)))
        rawBytes[idx] = v
        return PatchWriteSlice(subBlock: .common, byteOffset: idx, bytes: [v])
    }

    public func matrixSens(bus: Int, slot: Int) -> Int {
        let idx = 0x2B + max(0, min(3, bus)) * 9 + 2 + max(0, min(3, slot)) * 2
        return Int(rawBytes[idx]) - 64
    }

    public mutating func setMatrixSens(bus: Int, slot: Int, sens: Int) -> PatchWriteSlice {
        let idx = 0x2B + max(0, min(3, bus)) * 9 + 2 + max(0, min(3, slot)) * 2
        let v = UInt8(max(1, min(127, sens + 64)))
        rawBytes[idx] = v
        return PatchWriteSlice(subBlock: .common, byteOffset: idx, bytes: [v])
    }
}

// MARK: - Patch TMT / Tone Mix Table (`+00 10 00`, 41 bytes)

public struct JunoPatchTMT: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 41 {
            self.rawBytes = Array(rawBytes.prefix(41))
        } else {
            var b = Array(repeating: UInt8(0), count: 41)
            for t in 0..<4 {
                let base = 0x05 + t * 9
                b[base + 0] = (t == 0) ? 1 : 0 // Tone 1 ON by default
                b[base + 1] = 0                // Key Lower C-1
                b[base + 2] = 127              // Key Upper G9
                b[base + 3] = 0
                b[base + 4] = 0
                b[base + 5] = 1                // Vel Lower 1
                b[base + 6] = 127              // Vel Upper 127
                b[base + 7] = 0
                b[base + 8] = 0
            }
            self.rawBytes = b
        }
    }

    public var structure12: Int {
        get { Int(rawBytes[0x00] & 0x0F) }
        set { rawBytes[0x00] = UInt8(max(0, min(9, newValue))) }
    }
    public var booster12: Int {
        get { Int(rawBytes[0x01] & 0x03) }
        set { rawBytes[0x01] = UInt8(max(0, min(3, newValue))) }
    }
    public var structure34: Int {
        get { Int(rawBytes[0x02] & 0x0F) }
        set { rawBytes[0x02] = UInt8(max(0, min(9, newValue))) }
    }
    public var booster34: Int {
        get { Int(rawBytes[0x03] & 0x03) }
        set { rawBytes[0x03] = UInt8(max(0, min(3, newValue))) }
    }
    public var velocityControl: Int {
        get { Int(rawBytes[0x04] & 0x03) }
        set { rawBytes[0x04] = UInt8(max(0, min(3, newValue))) }
    }

    private func baseOffset(for tone: Int) -> Int {
        0x05 + max(0, min(3, tone)) * 9
    }

    public func toneSwitch(_ tone: Int) -> Bool { rawBytes[baseOffset(for: tone) + 0] != 0 }
    public func keyRangeLower(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 1]) }
    public func keyRangeUpper(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 2]) }
    public func keyFadeLower(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 3]) }
    public func keyFadeUpper(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 4]) }
    public func velocityRangeLower(_ tone: Int) -> Int { max(1, Int(rawBytes[baseOffset(for: tone) + 5])) }
    public func velocityRangeUpper(_ tone: Int) -> Int { max(1, Int(rawBytes[baseOffset(for: tone) + 6])) }
    public func velocityFadeLower(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 7]) }
    public func velocityFadeUpper(_ tone: Int) -> Int { Int(rawBytes[baseOffset(for: tone) + 8]) }

    public mutating func setToneField(tone: Int, fieldOffset: Int, value: UInt8) -> PatchWriteSlice {
        let idx = baseOffset(for: tone) + fieldOffset
        rawBytes[idx] = value & 0x7F
        return PatchWriteSlice(subBlock: .tmt, byteOffset: idx, bytes: [rawBytes[idx]])
    }
}

// MARK: - Patch Tone (`+00 20 00` / `22 00` / `24 00` / `26 00`, 154 bytes each)

public struct JunoPatchTone: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 154 {
            self.rawBytes = Array(rawBytes.prefix(154))
        } else {
            var b = Array(repeating: UInt8(0), count: 154)
            b[0x00] = 120 // Tone Level
            b[0x01] = 64  // Coarse Tune 0
            b[0x02] = 64  // Fine Tune 0
            b[0x04] = 64  // Pan Center
            b[0x05] = 64  // Pan Keyfollow 0
            b[0x07] = 64  // Alt Pan 0
            b[0x08] = 1   // SUSTAIN
            b[0x0C] = 127 // Dry Send
            b[0x12] = 1   // Rcv Bender
            b[0x13] = 1   // Rcv Expression
            b[0x14] = 1   // Rcv Hold-1
            // Control 1..4 switch 1..4 -> ON for Ctrl 1 Switch 1
            b[0x17] = 1
            // Wave L = 1 (Acoustic Grand wave 1)
            let wave1 = JunoSysEx.encodeNibble4(1)
            for i in 0..<4 { b[0x2C + i] = wave1[i] }
            b[0x34] = 1   // Wave Gain 0dB
            b[0x39] = 64 + 10 // Pitch Keyfollow +100% (value 74 -> +100)
            // Pitch Env
            b[0x3A] = 64  // Depth 0
            b[0x3B] = 64; b[0x3C] = 64; b[0x3D] = 64; b[0x3E] = 64
            for i in 0x43...0x47 { b[i] = 64 } // Pitch Env Levels = 0
            // TVF
            b[0x48] = 1   // LPF
            b[0x49] = 127 // Cutoff open
            b[0x4A] = 64  // Keyfollow 0
            b[0x4B] = 1   // Curve 1
            b[0x4C] = 64  // Vel Sens 0
            b[0x4D] = 0   // Resonance 0
            b[0x4E] = 64; b[0x4F] = 64; b[0x50] = 1
            b[0x51] = 64; b[0x52] = 64; b[0x53] = 64; b[0x54] = 64
            b[0x5A] = 127; b[0x5B] = 100; b[0x5C] = 100 // TVF Env levels
            // Bias & TVA
            b[0x5E] = 64; b[0x5F] = 60
            b[0x61] = 1   // TVA Vel Curve 1
            b[0x62] = 64 + 32
            b[0x63] = 64; b[0x64] = 64; b[0x65] = 64
            b[0x66] = 0;  b[0x67] = 50; b[0x68] = 50; b[0x69] = 40
            b[0x6A] = 127; b[0x6B] = 110; b[0x6C] = 100 // TVA Env L1..L3
            // LFO 1 (0x6D..0x7A)
            let lfoRate = JunoSysEx.encodeNibble2(60)
            b[0x6E] = lfoRate[0]; b[0x6F] = lfoRate[1]
            b[0x70] = 2 // Offset 0
            b[0x73] = 64
            b[0x76] = 1
            b[0x77] = 64; b[0x78] = 64; b[0x79] = 64; b[0x7A] = 64
            // LFO 2 (0x7B..0x88; note 0x80 == Roland offset 01 00!)
            b[0x7C] = lfoRate[0]; b[0x7D] = lfoRate[1]
            b[0x7E] = 2
            b[0x81] = 64
            b[0x84] = 1
            b[0x85] = 64; b[0x86] = 64; b[0x87] = 64; b[0x88] = 64
            // Step LFO (0x8A..0x99; Roland 01 0A..01 19)
            for step in 0..<16 {
                b[0x8A + step] = 64 // 0
            }
            self.rawBytes = b
        }
    }

    // WG / Pitch / Basic Tone
    public var level: Int { Int(rawBytes[0x00]) }
    public var coarseTune: Int { Int(rawBytes[0x01]) - 64 }
    public var fineTune: Int { Int(rawBytes[0x02]) - 64 }
    public var randomPitchDepth: Int { Int(rawBytes[0x03]) }
    public var pan: Int { Int(rawBytes[0x04]) }
    public var panKeyfollow: Int { (Int(rawBytes[0x05]) - 64) * 10 }
    public var randomPanDepth: Int { Int(rawBytes[0x06]) }
    public var alternatePanDepth: Int { Int(rawBytes[0x07]) - 64 }
    public var envMode: Int { Int(rawBytes[0x08] & 0x01) }
    public var delayMode: Int { Int(rawBytes[0x09] & 0x03) }
    public var delayTime: Int { JunoSysEx.decodeNibble2(rawBytes[0x0A], rawBytes[0x0B]) }

    // Routing & Sends
    public var drySendLevel: Int { Int(rawBytes[0x0C]) }
    public var chorusSendMFX: Int { Int(rawBytes[0x0D]) }
    public var reverbSendMFX: Int { Int(rawBytes[0x0E]) }
    public var chorusSendNonMFX: Int { Int(rawBytes[0x0F]) }
    public var reverbSendNonMFX: Int { Int(rawBytes[0x10]) }
    public var outputAssign: Int { Int(rawBytes[0x11] & 0x0F) }

    public var receiveBender: Bool { rawBytes[0x12] != 0 }
    public var receiveExpression: Bool { rawBytes[0x13] != 0 }
    public var receiveHold1: Bool { rawBytes[0x14] != 0 }
    public var receivePanMode: Int { Int(rawBytes[0x15] & 0x01) }
    public var redamperSwitch: Bool { rawBytes[0x16] != 0 }

    /// Matrix Control Switch (`bus` 0...3, `switchIndex` 0...3 -> `0: OFF`, `1: ON`, `2: REVERSE`)
    public func controlSwitch(bus: Int, switchIndex: Int) -> Int {
        let idx = 0x17 + max(0, min(3, bus)) * 4 + max(0, min(3, switchIndex))
        return Int(rawBytes[idx] & 0x03)
    }

    // Wave Generator
    public var waveNumberL: Int {
        JunoSysEx.decodeNibble4(rawBytes[0x2C], rawBytes[0x2D], rawBytes[0x2E], rawBytes[0x2F])
    }
    public var waveNumberR: Int {
        JunoSysEx.decodeNibble4(rawBytes[0x30], rawBytes[0x31], rawBytes[0x32], rawBytes[0x33])
    }
    public var waveGain: Int { Int(rawBytes[0x34] & 0x03) }
    public var fxmSwitch: Bool { rawBytes[0x35] != 0 }
    public var fxmColor: Int { Int(rawBytes[0x36] & 0x03) }
    public var fxmDepth: Int { Int(rawBytes[0x37]) }
    public var waveTempoSync: Bool { rawBytes[0x38] != 0 }
    public var pitchKeyfollowStep: Int { Int(rawBytes[0x39]) - 64 } // -20...+20 => -200...+200%

    // Pitch Envelope
    public var pitchEnvDepth: Int { Int(rawBytes[0x3A]) - 64 }
    public var pitchEnvVelocitySens: Int { Int(rawBytes[0x3B]) - 64 }
    public var pitchEnvTime1VelocitySens: Int { Int(rawBytes[0x3C]) - 64 }
    public var pitchEnvTime4VelocitySens: Int { Int(rawBytes[0x3D]) - 64 }
    public var pitchEnvTimeKeyfollowStep: Int { Int(rawBytes[0x3E]) - 64 }
    public var pitchEnvTimes: [Int] { (0..<4).map { Int(rawBytes[0x3F + $0]) } }
    public var pitchEnvLevels: [Int] { (0..<5).map { Int(rawBytes[0x43 + $0]) - 64 } }

    // TVF (Filter)
    public var tvfFilterType: Int { Int(rawBytes[0x48] & 0x07) }
    public var tvfCutoff: Int { Int(rawBytes[0x49]) }
    public var tvfCutoffKeyfollowStep: Int { Int(rawBytes[0x4A]) - 64 }
    public var tvfCutoffVelocityCurve: Int { Int(rawBytes[0x4B] & 0x07) }
    public var tvfCutoffVelocitySens: Int { Int(rawBytes[0x4C]) - 64 }
    public var tvfResonance: Int { Int(rawBytes[0x4D]) }
    public var tvfResonanceVelocitySens: Int { Int(rawBytes[0x4E]) - 64 }
    public var tvfEnvDepth: Int { Int(rawBytes[0x4F]) - 64 }
    public var tvfEnvVelocityCurve: Int { Int(rawBytes[0x50] & 0x07) }
    public var tvfEnvVelocitySens: Int { Int(rawBytes[0x51]) - 64 }
    public var tvfEnvTime1VelocitySens: Int { Int(rawBytes[0x52]) - 64 }
    public var tvfEnvTime4VelocitySens: Int { Int(rawBytes[0x53]) - 64 }
    public var tvfEnvTimeKeyfollowStep: Int { Int(rawBytes[0x54]) - 64 }
    public var tvfEnvTimes: [Int] { (0..<4).map { Int(rawBytes[0x55 + $0]) } }
    public var tvfEnvLevels: [Int] { (0..<5).map { Int(rawBytes[0x59 + $0]) } }

    // Bias & TVA (Amp)
    public var biasLevelStep: Int { Int(rawBytes[0x5E]) - 64 }
    public var biasPosition: Int { Int(rawBytes[0x5F]) }
    public var biasDirection: Int { Int(rawBytes[0x60] & 0x03) }
    public var tvaVelocityCurve: Int { Int(rawBytes[0x61] & 0x07) }
    public var tvaVelocitySens: Int { Int(rawBytes[0x62]) - 64 }
    public var tvaEnvTime1VelocitySens: Int { Int(rawBytes[0x63]) - 64 }
    public var tvaEnvTime4VelocitySens: Int { Int(rawBytes[0x64]) - 64 }
    public var tvaEnvTimeKeyfollowStep: Int { Int(rawBytes[0x65]) - 64 }
    public var tvaEnvTimes: [Int] { (0..<4).map { Int(rawBytes[0x66 + $0]) } }
    public var tvaEnvLevels: [Int] { (0..<3).map { Int(rawBytes[0x6A + $0]) } }

    // LFO 1 (0x6D...0x7A) & LFO 2 (0x7B...0x88; linear byte offset 0x80 == Roland 01 00)
    public func lfoWaveform(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x6D : 0x7B] & 0x0F) }
    public func lfoRate(_ lfo: Int) -> Int {
        let base = lfo == 0 ? 0x6E : 0x7C
        return JunoSysEx.decodeNibble2(rawBytes[base], rawBytes[base + 1])
    }
    public func lfoOffset(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x70 : 0x7E] & 0x07) }
    public func lfoRateDetune(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x71 : 0x7F]) }
    public func lfoDelayTime(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x72 : 0x80]) }
    public func lfoDelayKeyfollowStep(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x73 : 0x81]) - 64 }
    public func lfoFadeMode(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x74 : 0x82] & 0x03) }
    public func lfoFadeTime(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x75 : 0x83]) }
    public func lfoKeyTrigger(_ lfo: Int) -> Bool { rawBytes[lfo == 0 ? 0x76 : 0x84] != 0 }
    public func lfoPitchDepth(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x77 : 0x85]) - 64 }
    public func lfoTVFDepth(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x78 : 0x86]) - 64 }
    public func lfoTVADepth(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x79 : 0x87]) - 64 }
    public func lfoPanDepth(_ lfo: Int) -> Int { Int(rawBytes[lfo == 0 ? 0x7A : 0x88]) - 64 }

    // 16-Step LFO (0x89 = Step Type, 0x8A...0x99 = Step 1...16, values 28...100 => -36...+36)
    public var lfoStepType: Int { Int(rawBytes[0x89] & 0x01) }
    public func lfoStepValue(_ step: Int) -> Int {
        let idx = 0x8A + max(0, min(15, step))
        return Int(rawBytes[idx]) - 64
    }

    // Mutation Helpers Returning Exact DT1 Slices
    public mutating func setByte(toneIndex: Int, offset: Int, value: UInt8) -> PatchWriteSlice {
        let clamped = value & 0x7F
        rawBytes[offset] = clamped
        return PatchWriteSlice(subBlock: .tone(toneIndex), byteOffset: offset, bytes: [clamped])
    }

    public mutating func setNibble2(toneIndex: Int, offset: Int, value: Int) -> PatchWriteSlice {
        let nibbles = JunoSysEx.encodeNibble2(value)
        rawBytes[offset] = nibbles[0]
        rawBytes[offset + 1] = nibbles[1]
        return PatchWriteSlice(subBlock: .tone(toneIndex), byteOffset: offset, bytes: nibbles)
    }

    public mutating func setNibble4(toneIndex: Int, offset: Int, value: Int) -> PatchWriteSlice {
        let nibbles = JunoSysEx.encodeNibble4(value)
        for i in 0..<4 { rawBytes[offset + i] = nibbles[i] }
        return PatchWriteSlice(subBlock: .tone(toneIndex), byteOffset: offset, bytes: nibbles)
    }
}

// MARK: - Patch Effects (`MFX` 145B, `Chorus` 84B, `Reverb` 83B)

public struct JunoPatchMFX: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 145 {
            self.rawBytes = Array(rawBytes.prefix(145))
        } else {
            var b = Array(repeating: UInt8(0), count: 145)
            b[0x00] = 0   // THROUGH
            b[0x01] = 127 // Dry Send
            b[0x06] = 64; b[0x08] = 64; b[0x0A] = 64; b[0x0C] = 64
            let zeroParam = JunoSysEx.encodeSignedEffectParam(0)
            for p in 0..<32 {
                let off = 0x11 + p * 4
                for k in 0..<4 { b[off + k] = zeroParam[k] }
            }
            self.rawBytes = b
        }
    }

    public var mfxType: Int { Int(rawBytes[0x00]) }
    public var drySendLevel: Int { Int(rawBytes[0x01]) }
    public var chorusSendLevel: Int { Int(rawBytes[0x02]) }
    public var reverbSendLevel: Int { Int(rawBytes[0x03]) }

    public func controlSource(_ slot: Int) -> Int {
        Int(rawBytes[0x05 + max(0, min(3, slot)) * 2])
    }
    public func controlSens(_ slot: Int) -> Int {
        Int(rawBytes[0x06 + max(0, min(3, slot)) * 2]) - 64
    }
    public func controlAssign(_ slot: Int) -> Int {
        Int(rawBytes[0x0D + max(0, min(3, slot))])
    }

    public func parameter(_ index: Int) -> Int {
        let off = 0x11 + max(0, min(31, index)) * 4
        return JunoSysEx.decodeSignedEffectParam(
            rawBytes[off], rawBytes[off + 1], rawBytes[off + 2], rawBytes[off + 3]
        )
    }

    public mutating func setByte(offset: Int, value: UInt8) -> PatchWriteSlice {
        rawBytes[offset] = value & 0x7F
        return PatchWriteSlice(subBlock: .mfx, byteOffset: offset, bytes: [rawBytes[offset]])
    }

    public mutating func setParameter(_ index: Int, value: Int) -> PatchWriteSlice {
        let off = 0x11 + max(0, min(31, index)) * 4
        let nibbles = JunoSysEx.encodeSignedEffectParam(value)
        for k in 0..<4 { rawBytes[off + k] = nibbles[k] }
        return PatchWriteSlice(subBlock: .mfx, byteOffset: off, bytes: nibbles)
    }
}

public struct JunoPatchChorus: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 84 {
            self.rawBytes = Array(rawBytes.prefix(84))
        } else {
            var b = Array(repeating: UInt8(0), count: 84)
            b[0x00] = 1  // CHORUS
            b[0x01] = 64 // Level
            b[0x03] = 0  // MAIN
            let zeroParam = JunoSysEx.encodeSignedEffectParam(0)
            for p in 0..<20 {
                let off = 0x04 + p * 4
                for k in 0..<4 { b[off + k] = zeroParam[k] }
            }
            self.rawBytes = b
        }
    }

    public var chorusType: Int { Int(rawBytes[0x00] & 0x03) }
    public var chorusLevel: Int { Int(rawBytes[0x01]) }
    public var chorusOutputSelect: Int { Int(rawBytes[0x03] & 0x03) }

    public func parameter(_ index: Int) -> Int {
        let off = 0x04 + max(0, min(19, index)) * 4
        return JunoSysEx.decodeSignedEffectParam(
            rawBytes[off], rawBytes[off + 1], rawBytes[off + 2], rawBytes[off + 3]
        )
    }

    public mutating func setByte(offset: Int, value: UInt8) -> PatchWriteSlice {
        rawBytes[offset] = value & 0x7F
        return PatchWriteSlice(subBlock: .chorus, byteOffset: offset, bytes: [rawBytes[offset]])
    }

    public mutating func setParameter(_ index: Int, value: Int) -> PatchWriteSlice {
        let off = 0x04 + max(0, min(19, index)) * 4
        let nibbles = JunoSysEx.encodeSignedEffectParam(value)
        for k in 0..<4 { rawBytes[off + k] = nibbles[k] }
        return PatchWriteSlice(subBlock: .chorus, byteOffset: off, bytes: nibbles)
    }
}

public struct JunoPatchReverb: Equatable, Codable, Sendable {
    public var rawBytes: [UInt8]

    public init(rawBytes: [UInt8]? = nil) {
        if let rawBytes, rawBytes.count >= 83 {
            self.rawBytes = Array(rawBytes.prefix(83))
        } else {
            var b = Array(repeating: UInt8(0), count: 83)
            b[0x00] = 4  // HALL 1
            b[0x01] = 80 // Level
            let zeroParam = JunoSysEx.encodeSignedEffectParam(0)
            for p in 0..<20 {
                let off = 0x03 + p * 4
                for k in 0..<4 { b[off + k] = zeroParam[k] }
            }
            self.rawBytes = b
        }
    }

    public var reverbType: Int { Int(rawBytes[0x00] & 0x07) }
    public var reverbLevel: Int { Int(rawBytes[0x01]) }

    public func parameter(_ index: Int) -> Int {
        let off = 0x03 + max(0, min(19, index)) * 4
        return JunoSysEx.decodeSignedEffectParam(
            rawBytes[off], rawBytes[off + 1], rawBytes[off + 2], rawBytes[off + 3]
        )
    }

    public mutating func setByte(offset: Int, value: UInt8) -> PatchWriteSlice {
        rawBytes[offset] = value & 0x7F
        return PatchWriteSlice(subBlock: .reverb, byteOffset: offset, bytes: [rawBytes[offset]])
    }

    public mutating func setParameter(_ index: Int, value: Int) -> PatchWriteSlice {
        let off = 0x03 + max(0, min(19, index)) * 4
        let nibbles = JunoSysEx.encodeSignedEffectParam(value)
        for k in 0..<4 { rawBytes[off + k] = nibbles[k] }
        return PatchWriteSlice(subBlock: .reverb, byteOffset: off, bytes: nibbles)
    }
}

// MARK: - Complete Patch Aggregate & SysEx Serialization

public struct JunoPatch: Equatable, Codable, Sendable {
    public var common: JunoPatchCommon
    public var mfx: JunoPatchMFX
    public var chorus: JunoPatchChorus
    public var reverb: JunoPatchReverb
    public var tmt: JunoPatchTMT
    public var tones: [JunoPatchTone] // Always count == 4

    public init(
        common: JunoPatchCommon = JunoPatchCommon(),
        mfx: JunoPatchMFX = JunoPatchMFX(),
        chorus: JunoPatchChorus = JunoPatchChorus(),
        reverb: JunoPatchReverb = JunoPatchReverb(),
        tmt: JunoPatchTMT = JunoPatchTMT(),
        tones: [JunoPatchTone] = [JunoPatchTone(), JunoPatchTone(), JunoPatchTone(), JunoPatchTone()]
    ) {
        self.common = common
        self.mfx = mfx
        self.chorus = chorus
        self.reverb = reverb
        self.tmt = tmt
        if tones.count == 4 {
            self.tones = tones
        } else {
            var padded = Array(tones.prefix(4))
            while padded.count < 4 { padded.append(JunoPatchTone()) }
            self.tones = padded
        }
    }

    public func rawBytes(for subBlock: PatchSubBlock) -> [UInt8] {
        switch subBlock {
        case .common: return common.rawBytes
        case .mfx:    return mfx.rawBytes
        case .chorus: return chorus.rawBytes
        case .reverb: return reverb.rawBytes
        case .tmt:    return tmt.rawBytes
        case .tone1:  return tones[0].rawBytes
        case .tone2:  return tones[1].rawBytes
        case .tone3:  return tones[2].rawBytes
        case .tone4:  return tones[3].rawBytes
        }
    }

    public mutating func applyBlockBytes(_ bytes: [UInt8], to subBlock: PatchSubBlock) {
        guard bytes.count >= subBlock.byteCount else { return }
        switch subBlock {
        case .common: common = JunoPatchCommon(rawBytes: bytes)
        case .mfx:    mfx = JunoPatchMFX(rawBytes: bytes)
        case .chorus: chorus = JunoPatchChorus(rawBytes: bytes)
        case .reverb: reverb = JunoPatchReverb(rawBytes: bytes)
        case .tmt:    tmt = JunoPatchTMT(rawBytes: bytes)
        case .tone1:  tones[0] = JunoPatchTone(rawBytes: bytes)
        case .tone2:  tones[1] = JunoPatchTone(rawBytes: bytes)
        case .tone3:  tones[2] = JunoPatchTone(rawBytes: bytes)
        case .tone4:  tones[3] = JunoPatchTone(rawBytes: bytes)
        }
    }

    /// Applies an incoming partial or full `DT1` payload relative to `patchBase`.
    public mutating func applyIncomingDT1(patchBase: RolandAddress, address: RolandAddress, data: [UInt8]) -> Bool {
        var matched = false
        let inStart = address.linearValue
        let inEnd = inStart + data.count

        for block in PatchSubBlock.allCases {
            let bStart = block.address(fromPatchBase: patchBase).linearValue
            let bEnd = bStart + block.byteCount
            let ovStart = max(inStart, bStart)
            let ovEnd = min(inEnd, bEnd)
            guard ovStart < ovEnd else { continue }

            var buf = rawBytes(for: block)
            for lin in ovStart..<ovEnd {
                buf[lin - bStart] = data[lin - inStart]
            }
            applyBlockBytes(buf, to: block)
            matched = true
        }
        return matched
    }

    /// Generates all 9 `DT1` SysEx packets to write this complete Patch to `baseAddress` (`1F 00 00 00` or `30 xx 00 00`).
    public func makeAllDT1Packets(deviceID: UInt8 = JunoSysEx.defaultDeviceID, baseAddress: RolandAddress) -> [[UInt8]] {
        var packets: [[UInt8]] = []
        for block in PatchSubBlock.allCases {
            let addr = block.address(fromPatchBase: baseAddress)
            let bytes = rawBytes(for: block)
            packets.append(contentsOf: JunoSysEx.makeChunkedDT1(deviceID: deviceID, address: addr, data: bytes))
        }
        return packets
    }

    /// Exports this patch as a binary `.syx` Data blob targeting `baseAddress`.
    public func exportSysExData(
        deviceID: UInt8 = JunoSysEx.defaultDeviceID,
        baseAddress: RolandAddress = .temporaryPatchModePart1
    ) -> Data {
        let flat = makeAllDT1Packets(deviceID: deviceID, baseAddress: baseAddress).flatMap { $0 }
        return Data(flat)
    }

    /// Reconstructs a `JunoPatch` from a sequence of `DT1` SysEx messages in a `.syx` file.
    public static func importFromSysExData(_ rawData: Data) -> JunoPatch? {
        let messages = JunoSysEx.splitSysExFile(rawData)
        guard !messages.isEmpty else { return nil }

        var patch = JunoPatch()
        var inferredBase: RolandAddress?
        var appliedAny = false

        for msg in messages {
            guard case let .dt1(_, addr, payload, valid) = JunoSysEx.parse(msg), valid else { continue }
            if inferredBase == nil {
                // Determine base address from high bytes (e.g. 1F 00 00 00 or 30 xx 00 00 or 11 xx 00 00)
                if addr.b0 == 0x30 {
                    inferredBase = RolandAddress(0x30, addr.b1, 0x00, 0x00)
                } else if addr.b0 == 0x1F {
                    inferredBase = RolandAddress(0x1F, addr.b1 & 0x60, 0x00, 0x00)
                } else if addr.b0 >= 0x11 && addr.b0 <= 0x14 {
                    inferredBase = RolandAddress(addr.b0, addr.b1 & 0x60, 0x00, 0x00)
                }
            }
            if let base = inferredBase {
                if patch.applyIncomingDT1(patchBase: base, address: addr, data: payload) {
                    appliedAny = true
                }
            }
        }

        return appliedAny ? patch : nil
    }
}

// MARK: - Librarian Slots & Persistent File Formats

public struct UserPatchSlot: Identifiable, Equatable, Codable, Sendable {
    public let id: Int // 0...127 => User 001...128
    public var name: String
    public var categoryID: Int
    public var level: Int
    public var isLoadedFromHardware: Bool
    public var fullPatch: JunoPatch?

    public init(
        id: Int,
        name: String = "—",
        categoryID: Int = 0,
        level: Int = 100,
        isLoadedFromHardware: Bool = false,
        fullPatch: JunoPatch? = nil
    ) {
        self.id = id
        self.name = name
        self.categoryID = categoryID
        self.level = level
        self.isLoadedFromHardware = isLoadedFromHardware
        self.fullPatch = fullPatch
    }

    public var displayNumber: String {
        String(format: "U%03d", id + 1)
    }

    public var category: JunoCatalogs.PatchCategory {
        JunoCatalogs.category(for: categoryID)
    }
}

public struct SavedLibraryPatch: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var savedAt: Date
    public var notes: String
    public var patch: JunoPatch

    public init(id: UUID = UUID(), savedAt: Date = Date(), notes: String = "", patch: JunoPatch) {
        self.id = id
        self.savedAt = savedAt
        self.notes = notes
        self.patch = patch
    }
}

public struct JunoBankBackupDocument: Codable, Sendable {
    public var formatVersion: Int = 1
    public var createdAt: Date
    public var synthModel: String = "Roland JUNO-Di"
    public var patches: [JunoPatch]

    public init(createdAt: Date = Date(), patches: [JunoPatch]) {
        self.createdAt = createdAt
        self.patches = patches
    }
}
