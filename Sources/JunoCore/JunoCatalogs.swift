import Foundation

/// Official Roland JUNO-Di parameter tables, category names, MFX types, and controller lists.
public enum JunoCatalogs {

    // MARK: - Patch Categories (0...38)

    public struct PatchCategory: Identifiable, Equatable, Hashable, Sendable {
        public let id: Int
        public let code: String
        public let name: String
        public let panelGroup: String
    }

    public static let categories: [PatchCategory] = [
        .init(id: 0,  code: "---", name: "No Assign",      panelGroup: "Other"),
        .init(id: 1,  code: "PNO", name: "Ac.Piano",       panelGroup: "Piano"),
        .init(id: 2,  code: "EP",  name: "El.Piano",       panelGroup: "Piano"),
        .init(id: 3,  code: "KEY", name: "Keyboards",      panelGroup: "Keyboard/Organ"),
        .init(id: 4,  code: "BEL", name: "Bell",           panelGroup: "Keyboard/Organ"),
        .init(id: 5,  code: "MLT", name: "Mallet",         panelGroup: "Keyboard/Organ"),
        .init(id: 6,  code: "ORG", name: "Organ",          panelGroup: "Keyboard/Organ"),
        .init(id: 7,  code: "ACD", name: "Accordion",      panelGroup: "Keyboard/Organ"),
        .init(id: 8,  code: "HRM", name: "Harmonica",      panelGroup: "Keyboard/Organ"),
        .init(id: 9,  code: "AGT", name: "Ac.Guitar",      panelGroup: "Guitar/Bass"),
        .init(id: 10, code: "EGT", name: "El.Guitar",      panelGroup: "Guitar/Bass"),
        .init(id: 11, code: "DGT", name: "Dist.Guitar",    panelGroup: "Guitar/Bass"),
        .init(id: 12, code: "BS",  name: "Bass",           panelGroup: "Guitar/Bass"),
        .init(id: 13, code: "SBS", name: "Synth Bass",     panelGroup: "Guitar/Bass"),
        .init(id: 14, code: "STR", name: "Strings",        panelGroup: "Orchestra"),
        .init(id: 15, code: "ORC", name: "Orchestra",      panelGroup: "Orchestra"),
        .init(id: 16, code: "HIT", name: "Hit & Stab",     panelGroup: "Orchestra"),
        .init(id: 17, code: "WND", name: "Wind",           panelGroup: "Orchestra"),
        .init(id: 18, code: "FLT", name: "Flute",          panelGroup: "Orchestra"),
        .init(id: 19, code: "BRS", name: "Ac.Brass",       panelGroup: "Brass"),
        .init(id: 20, code: "SBR", name: "Synth Brass",    panelGroup: "Brass"),
        .init(id: 21, code: "SAX", name: "Sax",            panelGroup: "Brass"),
        .init(id: 22, code: "HLD", name: "Hard Lead",      panelGroup: "Synth"),
        .init(id: 23, code: "SLD", name: "Soft Lead",      panelGroup: "Synth"),
        .init(id: 24, code: "TEC", name: "Techno Synth",   panelGroup: "Synth"),
        .init(id: 25, code: "PLS", name: "Pulsating",      panelGroup: "Synth"),
        .init(id: 26, code: "FX",  name: "Synth FX",       panelGroup: "Synth"),
        .init(id: 27, code: "SYN", name: "Other Synth",    panelGroup: "Synth"),
        .init(id: 28, code: "BPD", name: "Bright Pad",     panelGroup: "Vocal/Pad"),
        .init(id: 29, code: "SPD", name: "Soft Pad",       panelGroup: "Vocal/Pad"),
        .init(id: 30, code: "VOX", name: "Vox / Choir",    panelGroup: "Vocal/Pad"),
        .init(id: 31, code: "PLK", name: "Plucked",        panelGroup: "World"),
        .init(id: 32, code: "ETH", name: "Ethnic",         panelGroup: "World"),
        .init(id: 33, code: "FRT", name: "Fretted",        panelGroup: "World"),
        .init(id: 34, code: "PRC", name: "Percussion",     panelGroup: "Drums/SFX"),
        .init(id: 35, code: "SFX", name: "Sound FX",       panelGroup: "Drums/SFX"),
        .init(id: 36, code: "BTS", name: "Beat & Groove",  panelGroup: "Drums/SFX"),
        .init(id: 37, code: "DRM", name: "Drums",          panelGroup: "Drums/SFX"),
        .init(id: 38, code: "CMB", name: "Combination",    panelGroup: "Other")
    ]

    public static func category(for id: Int) -> PatchCategory {
        if id >= 0 && id < categories.count {
            return categories[id]
        }
        return PatchCategory(id: id, code: "C\(id)", name: "Category \(id)", panelGroup: "Other")
    }

    // MARK: - Preset & User Banks (MIDI Implementation p. 1)

    public struct PatchBankDescriptor: Identifiable, Equatable, Hashable, Sendable {
        public let id: String
        public let name: String
        public let msb: UInt8
        public let lsb: UInt8
        public let patchCount: Int
        public let isUser: Bool
    }

    public static let patchBanks: [PatchBankDescriptor] = [
        .init(id: "USER",   name: "User Patch (001–128)",     msb: 87,  lsb: 0,  patchCount: 128, isUser: true),
        .init(id: "PR-A",   name: "Preset Bank A (001–128)",  msb: 87,  lsb: 64, patchCount: 128, isUser: false),
        .init(id: "PR-B",   name: "Preset Bank B (129–256)",  msb: 87,  lsb: 65, patchCount: 128, isUser: false),
        .init(id: "PR-C",   name: "Preset Bank C (257–384)",  msb: 87,  lsb: 66, patchCount: 128, isUser: false),
        .init(id: "PR-D",   name: "Preset Bank D (385–512)",  msb: 87,  lsb: 67, patchCount: 128, isUser: false),
        .init(id: "PR-E",   name: "Preset Bank E (513–640)",  msb: 87,  lsb: 68, patchCount: 128, isUser: false),
        .init(id: "PR-F",   name: "Preset Bank F (641–768)",  msb: 87,  lsb: 69, patchCount: 128, isUser: false),
        .init(id: "PR-G",   name: "Preset Bank G (769–896)",  msb: 87,  lsb: 70, patchCount: 128, isUser: false),
        .init(id: "PR-H",   name: "Preset Bank H (897–1024)", msb: 87,  lsb: 71, patchCount: 128, isUser: false),
        .init(id: "PR-I",   name: "Preset Bank I (1025–1082)",msb: 87,  lsb: 72, patchCount: 58,  isUser: false),
        .init(id: "GM2",    name: "GM2 Bank (001–128)",       msb: 121, lsb: 0,  patchCount: 128, isUser: false)
    ]

    // MARK: - Enumerated Synth Options (MIDI Implementation pp. 15–19)

    public static let soundModes = ["PATCH", "PERFORM", "GM1", "GM2", "GS"]
    public static let patchPriorities = ["LAST", "LOUDEST"]
    public static let monoPolyOptions = ["MONO", "POLY"]
    public static let portamentoModes = ["NORMAL", "LEGATO"]
    public static let portamentoTypes = ["RATE", "TIME"]
    public static let portamentoStarts = ["PITCH", "NOTE"]
    public static let stretchTuneDepths = ["OFF", "1", "2", "3"]
    public static let boosterLevels = ["0 dB", "+6 dB", "+12 dB", "+18 dB"]
    public static let tmtVelocityControls = ["OFF", "ON", "RANDOM", "CYCLE"]
    public static let waveGains = ["-6 dB", "0 dB", "+6 dB", "+12 dB"]
    public static let toneEnvModes = ["NO-SUS", "SUSTAIN"]
    public static let toneDelayModes = ["NORMAL", "HOLD", "KEY-OFF-NORMAL", "KEY-OFF-DECAY"]
    public static let receivePanModes = ["CONTINUOUS", "KEY-ON"]
    public static let toneControlSwitchStates = ["OFF", "ON", "REVERSE"]
    public static let tvfFilterTypes = ["OFF", "LPF", "BPF", "HPF", "PKG", "LPF2", "LPF3"]
    public static let velocityCurves = ["FIXED", "1", "2", "3", "4", "5", "6", "7"]
    public static let biasDirections = ["LOWER", "UPPER", "LOWER & UPPER", "ALL"]

    public static let lfoWaveforms = [
        "SIN", "TRI", "SAW-UP", "SAW-DW", "SQR", "RND",
        "BEND-UP", "BEND-DW", "TRP", "S&H", "CHS", "VSIN", "STEP"
    ]
    public static let lfoOffsets = ["-100", "-50", "0", "+50", "+100"]
    public static let lfoFadeModes = ["ON-IN", "ON-OUT", "OFF-IN", "OFF-OUT"]
    public static let lfoStepTypes = ["TYPE 1", "TYPE 2"]

    public static let randomPitchDepthLabels: [String] = [
        "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
        "10", "20", "30", "40", "50", "60", "70", "80", "90",
        "100", "200", "300", "400", "500", "600", "700", "800", "900", "1000", "1100", "1200"
    ]

    public static let musicalNoteRates: [String] = [
        "1/64T", "1/64", "1/32T", "1/32", "1/16T", "1/32.", "1/16", "1/8T",
        "1/16.", "1/8", "1/4T", "1/8.", "1/4", "1/2T", "1/4.", "1/2",
        "1/1T", "1/2.", "1/1", "2/1T", "1/1.", "2/1"
    ]

    public static func rateDisplay(_ value: Int) -> String {
        if value <= 127 {
            return "\(value)"
        }
        let idx = value - 128
        if idx >= 0 && idx < musicalNoteRates.count {
            return "♩ \(musicalNoteRates[idx])"
        }
        return "\(value)"
    }

    public static func midiNoteName(_ note: Int) -> String {
        let clamped = max(0, min(127, note))
        let names = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "G#", "A", "Bb", "B"]
        let octave = (clamped / 12) - 1
        return "\(names[clamped % 12])\(octave)"
    }

    public static func panDisplay(_ raw: Int) -> String {
        let offset = raw - 64
        if offset == 0 { return "C" }
        return offset < 0 ? "L\(abs(offset))" : "R\(offset)"
    }

    public static func patchOutputAssignName(_ raw: Int) -> String {
        switch raw {
        case 0: return "MFX"
        case 1: return "MAIN (A)"
        case 5: return "SUB 1"
        case 6: return "SUB 2"
        case 13: return "TONE"
        default: return "OUT \(raw)"
        }
    }

    // MARK: - Matrix Control Sources (0...109) & Destinations (0...33) (MIDI Implementation p. 15)

    public static let matrixControlSources: [String] = {
        var list: [String] = []
        list.reserveCapacity(110)
        for i in 0...109 {
            switch i {
            case 0: list.append("OFF")
            case 1...31: list.append(String(format: "CC%02d", i))
            case 32: list.append("--- (CC32)")
            case 33...95: list.append(String(format: "CC%02d", i))
            case 96: list.append("PITCH BEND")
            case 97: list.append("AFTERTOUCH")
            case 98: list.append("SYS-CTRL 1")
            case 99: list.append("SYS-CTRL 2")
            case 100: list.append("SYS-CTRL 3")
            case 101: list.append("SYS-CTRL 4")
            case 102: list.append("VELOCITY")
            case 103: list.append("KEYFOLLOW")
            case 104: list.append("TEMPO")
            case 105: list.append("LFO 1")
            case 106: list.append("LFO 2")
            case 107: list.append("PITCH ENV")
            case 108: list.append("TVF ENV")
            case 109: list.append("TVA ENV")
            default: list.append("SRC \(i)")
            }
        }
        return list
    }()

    public static let mfxControlSources: [String] = Array(matrixControlSources.prefix(102))

    public static let matrixControlDestinations: [String] = [
        "OFF", "PCH (Pitch)", "CUT (Cutoff)", "RES (Resonance)", "LEV (Level)", "PAN",
        "DRY Send", "CHO Send", "REV Send",
        "PIT-LFO1", "PIT-LFO2", "TVF-LFO1", "TVF-LFO2",
        "TVA-LFO1", "TVA-LFO2", "PAN-LFO1", "PAN-LFO2",
        "LFO1-RATE", "LFO2-RATE",
        "PIT-ATK", "PIT-DCY", "PIT-REL",
        "TVF-ATK", "TVF-DCY", "TVF-REL",
        "TVA-ATK", "TVA-DCY", "TVA-REL",
        "TMT", "FXM", "MFX-CTRL 1", "MFX-CTRL 2", "MFX-CTRL 3", "MFX-CTRL 4"
    ]

    // MARK: - Effects: 80 MFX Types, Chorus, Reverb

    public static let chorusTypes = ["OFF", "CHORUS", "DELAY", "GM2 CHORUS"]
    public static let chorusOutputs = ["MAIN", "REV", "MAIN+REV"]
    public static let reverbTypes = ["ROOM 1", "ROOM 2", "STAGE 1", "STAGE 2", "HALL 1", "HALL 2"]

    public static let mfxTypeNames: [String] = [
        "00: THROUGH",
        "01: EQUALIZER",
        "02: SPECTRUM",
        "03: ISOLATOR",
        "04: LOW BOOST",
        "05: SUPER FILTER",
        "06: STEP FILTER",
        "07: ENHANCER",
        "08: AUTO WAH",
        "09: HUMANIZER",
        "10: SPEAKER SIMULATOR",
        "11: PHASER",
        "12: STEP PHASER",
        "13: MULTI STAGE PHASER",
        "14: INFINITE PHASER",
        "15: RING MODULATOR",
        "16: TREMOLO",
        "17: AUTO PAN",
        "18: SLICER",
        "19: ROTARY",
        "20: VK ROTARY",
        "21: CHORUS",
        "22: HEXA-CHORUS",
        "23: TREMOLO CHORUS",
        "24: SPACE-D",
        "25: FLANGER",
        "26: STEP FLANGER",
        "27: OVERDRIVE",
        "28: DISTORTION",
        "29: GUITAR AMP SIM",
        "30: COMPRESSOR",
        "31: LIMITER",
        "32: GATE",
        "33: DELAY",
        "34: MODULATION DELAY",
        "35: 3TAP PAN DELAY",
        "36: 4TAP PAN DELAY",
        "37: MULTI TAP DELAY",
        "38: REVERSE DELAY",
        "39: TIME CTRL DELAY",
        "40: LOFI COMPRESS",
        "41: BIT CRUSHER",
        "42: PITCH SHIFTER",
        "43: 2VOICE PITCH SHIFTER",
        "44: OVERDRIVE → CHORUS",
        "45: OVERDRIVE → FLANGER",
        "46: OVERDRIVE → DELAY",
        "47: DISTORTION → CHORUS",
        "48: DISTORTION → FLANGER",
        "49: DISTORTION → DELAY",
        "50: ENHANCER → CHORUS",
        "51: ENHANCER → FLANGER",
        "52: ENHANCER → DELAY",
        "53: CHORUS → DELAY",
        "54: FLANGER → DELAY",
        "55: CHORUS → FLANGER",
        "56: JD MULTI",
        "57:GTR MULTI A",
        "58: GTR MULTI B",
        "59: GTR MULTI C",
        "60: CLEAN GTR MULTI A",
        "61: CLEAN GTR MULTI B",
        "62: BASS MULTI",
        "63: RHODES MULTI",
        "64: KEYBOARD MULTI",
        "65: CHORUS / DELAY",
        "66: FLANGER / DELAY",
        "67: CHORUS / FLANGER",
        "68: OVERDRIVE 1 / OD 2",
        "69: OD/DIST / ROTARY",
        "70:OD/DIST / PHASER",
        "71: OD/DIST / AUTO WAH",
        "72: PHASER / ROTARY",
        "73: PHASER / AUTO WAH",
        "74: PHONOGRAPH",
        "75: PIANO AMBIENCE",
        "76: CENTER CANCELER",
        "77: SUBSONIC",
        "78: SYMPATHETIC RESONANCE",
        "79: VOCODER"
    ]

    public static func mfxName(_ index: Int) -> String {
        if index >= 0 && index < mfxTypeNames.count {
            return mfxTypeNames[index]
        }
        return String(format: "%02d: MFX %d", index, index)
    }
}
