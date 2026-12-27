import SwiftUI
import JunoCore

struct PatchEditorTabsView: View {
    enum EditorTab: String, CaseIterable {
        case commonTMT = "Common & Structure"
        case wgPitch = "WG / Pitch"
        case tvf = "TVF (Filter)"
        case tva = "TVA (Amp)"
        case lfo = "LFO & Step"
        case matrix = "Matrix Ctrl"
        case effects = "Effects (MFX)"
        case fourTone = "4-Tone Grid"

        var icon: String {
            switch self {
            case .commonTMT: return "slider.horizontal.below.rectangle"
            case .wgPitch:   return "waveform"
            case .tvf:       return "camera.filters"
            case .tva:       return "speaker.wave.3.fill"
            case .lfo:       return "alternatingcurrent"
            case .matrix:    return "point.3.connected.trianglepath.dotted"
            case .effects:   return "sparkles"
            case .fourTone:  return "tablecells"
            }
        }
    }

    @ObservedObject var vm: JunoWorkstationViewModel
    @State private var selectedTab: EditorTab = .commonTMT

    private var tIdx: Int { vm.selectedToneIndex }
    private var tone: JunoPatchTone { vm.activePatch.tones[tIdx] }
    private var toneAccent: Color { SynthTheme.toneColor(tIdx) }

    var body: some View {
        VStack(spacing: 0) {
            // Editor Tab Bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(EditorTab.allCases, id: \.self) { tab in
                        let active = (selectedTab == tab)
                        Button {
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(tab.rawValue)
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(active ? SynthTheme.accentCyan.opacity(0.22) : Color.white.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(active ? SynthTheme.accentCyan : Color.clear, lineWidth: 1)
                                    )
                            )
                            .foregroundStyle(active ? SynthTheme.accentCyan : .primary.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(SynthTheme.panelBg.opacity(0.85))

            Divider()

            // Active Editor Workspace
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .commonTMT:
                        commonAndTMTTab
                    case .wgPitch:
                        toneHeaderBanner("WAVE GENERATOR & PITCH")
                        wgAndPitchTab
                    case .tvf:
                        toneHeaderBanner("TVF — TIME VARIANT FILTER")
                        tvfFilterTab
                    case .tva:
                        toneHeaderBanner("TVA — TIME VARIANT AMPLIFIER")
                        tvaAmpTab
                    case .lfo:
                        toneHeaderBanner("DUAL LFO & 16-STEP MODULATOR")
                        lfoAndStepTab
                    case .matrix:
                        matrixControlTab
                    case .effects:
                        effectsTab
                    case .fourTone:
                        fourToneGridTab
                    }
                }
                .padding(14)
            }
            .background(SynthTheme.chassisBg)
        }
    }

    // MARK: - Tone Sub-Header Selector

    private func toneHeaderBanner(_ sectionTitle: String) -> some View {
        HStack {
            Circle()
                .fill(toneAccent)
                .frame(width: 10, height: 10)
            Text("EDITING TONE \(tIdx + 1) — \(sectionTitle)")
                .font(.system(size: 12, weight: .black, design: .rounded))
                .foregroundStyle(toneAccent)
            if !vm.activePatch.tmt.toneSwitch(tIdx) {
                Text("(CURRENTLY MUTED)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(SynthTheme.ledRed)
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { idx in
                    Button("Tone \(idx + 1)") {
                        vm.selectedToneIndex = idx
                    }
                    .buttonStyle(.bordered)
                    .tint(vm.selectedToneIndex == idx ? SynthTheme.toneColor(idx) : .gray)
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(toneAccent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
    }

    // MARK: - TAB 1: Common & TMT (Structure + Keyboard/Velocity Zones)

    private var commonAndTMTTab: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                SynthCard(title: "Patch Common & Tuning", icon: "tuningfork") {
                    SynthSliderRow(label: "Patch Level", value: vm.activePatch.common.level, range: 0...127, defaultValue: 120) {
                        vm.setCommonByte(offset: 0x0E, value: $0)
                    }
                    SynthSliderRow(label: "Patch Pan", value: vm.activePatch.common.pan, range: 0...127, defaultValue: 64, valueFormatter: JunoCatalogs.panDisplay) {
                        vm.setCommonByte(offset: 0x0F, value: $0)
                    }
                    SynthSliderRow(label: "Coarse Tune (semi)", value: vm.activePatch.common.coarseTune, range: -48...48, defaultValue: 0) {
                        vm.setCommonByte(offset: 0x11, value: $0 + 64, min: 16, max: 112)
                    }
                    SynthSliderRow(label: "Fine Tune (cent)", value: vm.activePatch.common.fineTune, range: -50...50, defaultValue: 0) {
                        vm.setCommonByte(offset: 0x12, value: $0 + 64, min: 14, max: 114)
                    }
                    SynthSliderRow(label: "Octave Shift", value: vm.activePatch.common.octaveShift, range: -3...3, defaultValue: 0) {
                        vm.setCommonByte(offset: 0x13, value: $0 + 64, min: 61, max: 67)
                    }
                    SynthPickerRow(label: "Stretch Tune Depth", selection: vm.activePatch.common.stretchTuneDepth, options: JunoCatalogs.stretchTuneDepths) {
                        vm.setCommonByte(offset: 0x14, value: $0, max: 3)
                    }
                    SynthSliderRow(label: "Analog Feel", value: vm.activePatch.common.analogFeel, range: 0...127, defaultValue: 0) {
                        vm.setCommonByte(offset: 0x15, value: $0)
                    }
                    SynthPickerRow(label: "Voice Priority", selection: vm.activePatch.common.priority, options: JunoCatalogs.patchPriorities) {
                        vm.setCommonByte(offset: 0x10, value: $0, max: 1)
                    }
                    SynthSliderRow(label: "Bend Range Up", value: vm.activePatch.common.pitchBendRangeUp, range: 0...48, defaultValue: 2) {
                        vm.setCommonByte(offset: 0x29, value: $0, max: 48)
                    }
                    SynthSliderRow(label: "Bend Range Down", value: vm.activePatch.common.pitchBendRangeDown, range: 0...48, defaultValue: 2) {
                        vm.setCommonByte(offset: 0x2A, value: $0, max: 48)
                    }
                }

                VStack(spacing: 14) {
                    SynthCard(title: "Mono / Poly & Portamento", icon: "point.topleft.down.curvedto.point.bottomright.up", accent: SynthTheme.accentAmber) {
                        SynthPickerRow(label: "Voice Mode", selection: vm.activePatch.common.isPoly ? 1 : 0, options: JunoCatalogs.monoPolyOptions) {
                            vm.setCommonByte(offset: 0x16, value: $0, max: 1)
                        }
                        SynthToggleRow(label: "Legato Switch", isOn: vm.activePatch.common.legatoSwitch) {
                            vm.setCommonByte(offset: 0x17, value: $0 ? 1 : 0)
                        }
                        SynthToggleRow(label: "Legato Retrigger", isOn: vm.activePatch.common.legatoRetrigger) {
                            vm.setCommonByte(offset: 0x18, value: $0 ? 1 : 0)
                        }
                        SynthToggleRow(label: "Portamento Switch", isOn: vm.activePatch.common.portamentoSwitch) {
                            vm.setCommonByte(offset: 0x19, value: $0 ? 1 : 0)
                        }
                        SynthPickerRow(label: "Portamento Mode", selection: vm.activePatch.common.portamentoMode, options: JunoCatalogs.portamentoModes) {
                            vm.setCommonByte(offset: 0x1A, value: $0, max: 1)
                        }
                        SynthPickerRow(label: "Portamento Type", selection: vm.activePatch.common.portamentoType, options: JunoCatalogs.portamentoTypes) {
                            vm.setCommonByte(offset: 0x1B, value: $0, max: 1)
                        }
                        SynthPickerRow(label: "Portamento Start", selection: vm.activePatch.common.portamentoStart, options: JunoCatalogs.portamentoStarts) {
                            vm.setCommonByte(offset: 0x1C, value: $0, max: 1)
                        }
                        SynthSliderRow(label: "Portamento Time", value: vm.activePatch.common.portamentoTime, range: 0...127, defaultValue: 20, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x1D, value: $0)
                        }
                    }

                    SynthCard(title: "Patch Global Offsets & Structure", icon: "dial.medium.fill", accent: SynthTheme.accentAmber) {
                        SynthSliderRow(label: "Cutoff Offset", value: vm.activePatch.common.cutoffOffset, range: -63...63, defaultValue: 0, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x22, value: $0 + 64, min: 1, max: 127)
                        }
                        SynthSliderRow(label: "Resonance Offset", value: vm.activePatch.common.resonanceOffset, range: -63...63, defaultValue: 0, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x23, value: $0 + 64, min: 1, max: 127)
                        }
                        SynthSliderRow(label: "Attack Offset", value: vm.activePatch.common.attackTimeOffset, range: -63...63, defaultValue: 0, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x24, value: $0 + 64, min: 1, max: 127)
                        }
                        SynthSliderRow(label: "Release Offset", value: vm.activePatch.common.releaseTimeOffset, range: -63...63, defaultValue: 0, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x25, value: $0 + 64, min: 1, max: 127)
                        }
                        SynthSliderRow(label: "Velocity Sens Offset", value: vm.activePatch.common.velocitySensOffset, range: -63...63, defaultValue: 0, accent: SynthTheme.accentAmber) {
                            vm.setCommonByte(offset: 0x26, value: $0 + 64, min: 1, max: 127)
                        }
                        Divider()
                        SynthPickerRow(label: "Structure 1 & 2", selection: vm.activePatch.tmt.structure12, options: (1...10).map { "TYPE \($0)" }) {
                            vm.setTMTByte(offset: 0x00, value: $0, max: 9)
                        }
                        SynthPickerRow(label: "Booster 1 & 2", selection: vm.activePatch.tmt.booster12, options: JunoCatalogs.boosterLevels) {
                            vm.setTMTByte(offset: 0x01, value: $0, max: 3)
                        }
                        SynthPickerRow(label: "Structure 3 & 4", selection: vm.activePatch.tmt.structure34, options: (1...10).map { "TYPE \($0)" }) {
                            vm.setTMTByte(offset: 0x02, value: $0, max: 9)
                        }
                        SynthPickerRow(label: "Booster 3 & 4", selection: vm.activePatch.tmt.booster34, options: JunoCatalogs.boosterLevels) {
                            vm.setTMTByte(offset: 0x03, value: $0, max: 3)
                        }
                        SynthPickerRow(label: "TMT Velocity Mode", selection: vm.activePatch.tmt.velocityControl, options: JunoCatalogs.tmtVelocityControls) {
                            vm.setTMTByte(offset: 0x04, value: $0, max: 3)
                        }
                    }
                }
            }

            // Tone Mix Table (TMT) Visual Keyboard & Velocity Split Map
            SynthCard(title: "Tone Mix Table (TMT) — 4-Tone Keyboard & Velocity Zones", icon: "pianokeys.inverse") {
                ForEach(0..<4, id: \.self) { t in
                    let tmt = vm.activePatch.tmt
                    let c = SynthTheme.toneColor(t)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Toggle("Tone \(t + 1)", isOn: Binding(
                                get: { tmt.toneSwitch(t) },
                                set: { on in vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 0, value: on ? 1 : 0) } }
                            ))
                            .toggleStyle(.switch)
                            .tint(c)
                            .controlSize(.small)
                            .font(.system(size: 12, weight: .bold))
                            .frame(width: 95, alignment: .leading)

                            Text("Key: \(JunoCatalogs.midiNoteName(tmt.keyRangeLower(t))) – \(JunoCatalogs.midiNoteName(tmt.keyRangeUpper(t)))")
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 115, alignment: .leading)

                            ZoneRangeBarView(
                                lower: tmt.keyRangeLower(t),
                                upper: tmt.keyRangeUpper(t),
                                fadeLower: tmt.keyFadeLower(t),
                                fadeUpper: tmt.keyFadeUpper(t),
                                maxDomain: 127,
                                isActive: tmt.toneSwitch(t),
                                color: c
                            )

                            Text("Vel: \(tmt.velocityRangeLower(t))–\(tmt.velocityRangeUpper(t))")
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 95, alignment: .trailing)

                            ZoneRangeBarView(
                                lower: tmt.velocityRangeLower(t),
                                upper: tmt.velocityRangeUpper(t),
                                fadeLower: tmt.velocityFadeLower(t),
                                fadeUpper: tmt.velocityFadeUpper(t),
                                maxDomain: 127,
                                isActive: tmt.toneSwitch(t),
                                color: c
                            )
                            .frame(width: 160)
                        }

                        if vm.selectedToneIndex == t {
                            HStack(spacing: 18) {
                                VStack {
                                    SynthSliderRow(label: "Key Lower", value: tmt.keyRangeLower(t), range: 0...127, valueFormatter: JunoCatalogs.midiNoteName, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 1, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Key Upper", value: tmt.keyRangeUpper(t), range: 0...127, valueFormatter: JunoCatalogs.midiNoteName, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 2, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Key Fade Low", value: tmt.keyFadeLower(t), range: 0...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 3, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Key Fade High", value: tmt.keyFadeUpper(t), range: 0...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 4, value: UInt8(v)) }
                                    }
                                }
                                VStack {
                                    SynthSliderRow(label: "Vel Lower", value: tmt.velocityRangeLower(t), range: 1...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 5, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Vel Upper", value: tmt.velocityRangeUpper(t), range: 1...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 6, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Vel Fade Low", value: tmt.velocityFadeLower(t), range: 0...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 7, value: UInt8(v)) }
                                    }
                                    SynthSliderRow(label: "Vel Fade High", value: tmt.velocityFadeUpper(t), range: 0...127, accent: c) { v in
                                        vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 8, value: UInt8(v)) }
                                    }
                                }
                            }
                            .padding(8)
                            .background(Color.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                    if t < 3 { Divider().overlay(Color.white.opacity(0.06)) }
                }
            }
        }
    }

    // MARK: - TAB 2: WG (Wave Generator) & Pitch Envelope

    private var wgAndPitchTab: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                SynthCard(title: "PCM Wave Generator & FXM", icon: "waveform", accent: toneAccent) {
                    SynthSliderRow(label: "Wave Number L (Mono)", value: tone.waveNumberL, range: 0...16384, defaultValue: 1, valueFormatter: { $0 == 0 ? "OFF" : "#\($0)" }, accent: toneAccent) {
                        vm.setToneNibble4(tone: tIdx, offset: 0x2C, value: $0)
                    }
                    SynthSliderRow(label: "Wave Number R", value: tone.waveNumberR, range: 0...16384, defaultValue: 0, valueFormatter: { $0 == 0 ? "OFF" : "#\($0)" }, accent: toneAccent) {
                        vm.setToneNibble4(tone: tIdx, offset: 0x30, value: $0)
                    }
                    SynthPickerRow(label: "Wave Gain", selection: tone.waveGain, options: JunoCatalogs.waveGains) {
                        vm.setToneByte(tone: tIdx, offset: 0x34, value: $0, max: 3)
                    }
                    SynthToggleRow(label: "Wave Tempo Sync", isOn: tone.waveTempoSync, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x38, value: $0 ? 1 : 0)
                    }
                    Divider()
                    SynthToggleRow(label: "FXM (Freq Cross Mod)", isOn: tone.fxmSwitch, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x35, value: $0 ? 1 : 0)
                    }
                    SynthPickerRow(label: "FXM Color", selection: tone.fxmColor, options: ["COLOR 1", "COLOR 2", "COLOR 3", "COLOR 4"]) {
                        vm.setToneByte(tone: tIdx, offset: 0x36, value: $0, max: 3)
                    }
                    SynthSliderRow(label: "FXM Depth", value: tone.fxmDepth, range: 0...16, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x37, value: $0, max: 16)
                    }
                }

                SynthCard(title: "Tone Pitch & Keyfollow", icon: "music.note", accent: toneAccent) {
                    SynthSliderRow(label: "Coarse Tune (semi)", value: tone.coarseTune, range: -48...48, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x01, value: $0 + 64, min: 16, max: 112)
                    }
                    SynthSliderRow(label: "Fine Tune (cent)", value: tone.fineTune, range: -50...50, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x02, value: $0 + 64, min: 14, max: 114)
                    }
                    SynthPickerRow(label: "Random Pitch Depth", selection: min(30, tone.randomPitchDepth), options: JunoCatalogs.randomPitchDepthLabels) {
                        vm.setToneByte(tone: tIdx, offset: 0x03, value: $0, max: 30)
                    }
                    SynthSliderRow(label: "Pitch Keyfollow", value: tone.pitchKeyfollowStep, range: -20...20, defaultValue: 10, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x39, value: $0 + 64, min: 44, max: 84)
                    }
                }
            }

            SynthCard(title: "Pitch Envelope (5-Stage Bipolar)", icon: "chart.xyaxis.line", accent: toneAccent) {
                EnvelopeGraphView(
                    times: tone.pitchEnvTimes,
                    levels: tone.pitchEnvLevels.map { Double($0 + 63) / 126.0 },
                    isBipolar: true,
                    accent: toneAccent
                )

                SynthSliderRow(label: "Pitch Env Depth", value: tone.pitchEnvDepth, range: -12...12, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x3A, value: $0 + 64, min: 52, max: 76)
                }
                SynthSliderRow(label: "Velocity Sens", value: tone.pitchEnvVelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x3B, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 1 Vel Sens", value: tone.pitchEnvTime1VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x3C, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 4 Vel Sens", value: tone.pitchEnvTime4VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x3D, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time Keyfollow", value: tone.pitchEnvTimeKeyfollowStep, range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x3E, value: $0 + 64, min: 54, max: 74)
                }
                Divider()
                ForEach(0..<4, id: \.self) { i in
                    SynthSliderRow(label: "Time \(i + 1)", value: tone.pitchEnvTimes[i], range: 0...127, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x3F + i, value: $0)
                    }
                }
                Divider()
                ForEach(0..<5, id: \.self) { i in
                    SynthSliderRow(label: "Level \(i)", value: tone.pitchEnvLevels[i], range: -63...63, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x43 + i, value: $0 + 64, min: 1, max: 127)
                    }
                }
            }
        }
    }

    // MARK: - TAB 3: TVF (Time Variant Filter)

    private var tvfFilterTab: some View {
        HStack(alignment: .top, spacing: 14) {
            SynthCard(title: "Filter Core (TVF)", icon: "camera.filters", accent: toneAccent) {
                SynthPickerRow(label: "Filter Type", selection: tone.tvfFilterType, options: JunoCatalogs.tvfFilterTypes) {
                    vm.setToneByte(tone: tIdx, offset: 0x48, value: $0, max: 6)
                }
                SynthSliderRow(label: "Cutoff Frequency", value: tone.tvfCutoff, range: 0...127, defaultValue: 127, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x49, value: $0)
                }
                SynthSliderRow(label: "Resonance", value: tone.tvfResonance, range: 0...127, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x4D, value: $0)
                }
                SynthSliderRow(label: "Cutoff Keyfollow", value: tone.tvfCutoffKeyfollowStep, range: -20...20, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x4A, value: $0 + 64, min: 44, max: 84)
                }
                SynthPickerRow(label: "Cutoff Vel Curve", selection: tone.tvfCutoffVelocityCurve, options: JunoCatalogs.velocityCurves) {
                    vm.setToneByte(tone: tIdx, offset: 0x4B, value: $0, max: 7)
                }
                SynthSliderRow(label: "Cutoff Vel Sens", value: tone.tvfCutoffVelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x4C, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Resonance Vel Sens", value: tone.tvfResonanceVelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x4E, value: $0 + 64, min: 1, max: 127)
                }
            }

            SynthCard(title: "TVF Filter Envelope", icon: "chart.xyaxis.line", accent: toneAccent) {
                EnvelopeGraphView(
                    times: tone.tvfEnvTimes,
                    levels: tone.tvfEnvLevels.map { Double($0) / 127.0 },
                    isBipolar: false,
                    accent: toneAccent
                )

                SynthSliderRow(label: "TVF Env Depth", value: tone.tvfEnvDepth, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x4F, value: $0 + 64, min: 1, max: 127)
                }
                SynthPickerRow(label: "Env Velocity Curve", selection: tone.tvfEnvVelocityCurve, options: JunoCatalogs.velocityCurves) {
                    vm.setToneByte(tone: tIdx, offset: 0x50, value: $0, max: 7)
                }
                SynthSliderRow(label: "Env Velocity Sens", value: tone.tvfEnvVelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x51, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 1 Vel Sens", value: tone.tvfEnvTime1VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x52, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 4 Vel Sens", value: tone.tvfEnvTime4VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x53, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time Keyfollow", value: tone.tvfEnvTimeKeyfollowStep, range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x54, value: $0 + 64, min: 54, max: 74)
                }
                Divider()
                ForEach(0..<4, id: \.self) { i in
                    SynthSliderRow(label: "Time \(i + 1)", value: tone.tvfEnvTimes[i], range: 0...127, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x55 + i, value: $0)
                    }
                }
                Divider()
                ForEach(0..<5, id: \.self) { i in
                    SynthSliderRow(label: "Level \(i)", value: tone.tvfEnvLevels[i], range: 0...127, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x59 + i, value: $0)
                    }
                }
            }
        }
    }

    // MARK: - TAB 4: TVA (Time Variant Amplifier)

    private var tvaAmpTab: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                SynthCard(title: "Tone Level, Pan & Delay", icon: "speaker.wave.3.fill", accent: toneAccent) {
                    SynthSliderRow(label: "Tone Level", value: tone.level, range: 0...127, defaultValue: 120, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x00, value: $0)
                    }
                    SynthSliderRow(label: "Tone Pan", value: tone.pan, range: 0...127, defaultValue: 64, valueFormatter: JunoCatalogs.panDisplay, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x04, value: $0)
                    }
                    SynthSliderRow(label: "Pan Keyfollow", value: tone.panKeyfollow / 10, range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x05, value: $0 + 64, min: 54, max: 74)
                    }
                    SynthSliderRow(label: "Random Pan Depth", value: tone.randomPanDepth, range: 0...63, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x06, value: $0, max: 63)
                    }
                    SynthSliderRow(label: "Alternate Pan Depth", value: tone.alternatePanDepth, range: -63...63, defaultValue: 0, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x07, value: $0 + 64, min: 1, max: 127)
                    }
                    Divider()
                    SynthPickerRow(label: "Envelope Mode", selection: tone.envMode, options: JunoCatalogs.toneEnvModes) {
                        vm.setToneByte(tone: tIdx, offset: 0x08, value: $0, max: 1)
                    }
                    SynthPickerRow(label: "Tone Delay Mode", selection: tone.delayMode, options: JunoCatalogs.toneDelayModes) {
                        vm.setToneByte(tone: tIdx, offset: 0x09, value: $0, max: 3)
                    }
                    SynthSliderRow(label: "Tone Delay Time", value: tone.delayTime, range: 0...149, defaultValue: 0, valueFormatter: JunoCatalogs.rateDisplay, accent: toneAccent) {
                        vm.setToneNibble2(tone: tIdx, offset: 0x0A, value: $0)
                    }
                }

                SynthCard(title: "Keyboard Level Bias & MIDI Rx", icon: "slider.horizontal.2.square", accent: toneAccent) {
                    SynthSliderRow(label: "Bias Level", value: tone.biasLevelStep, range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x5E, value: $0 + 64, min: 54, max: 74)
                    }
                    SynthSliderRow(label: "Bias Position", value: tone.biasPosition, range: 0...127, defaultValue: 60, valueFormatter: JunoCatalogs.midiNoteName, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x5F, value: $0)
                    }
                    SynthPickerRow(label: "Bias Direction", selection: tone.biasDirection, options: JunoCatalogs.biasDirections) {
                        vm.setToneByte(tone: tIdx, offset: 0x60, value: $0, max: 3)
                    }
                    Divider()
                    SynthToggleRow(label: "Receive Pitch Bend", isOn: tone.receiveBender, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x12, value: $0 ? 1 : 0)
                    }
                    SynthToggleRow(label: "Receive Expression", isOn: tone.receiveExpression, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x13, value: $0 ? 1 : 0)
                    }
                    SynthToggleRow(label: "Receive Hold-1 (Damper)", isOn: tone.receiveHold1, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x14, value: $0 ? 1 : 0)
                    }
                    SynthToggleRow(label: "Redamper Switch", isOn: tone.redamperSwitch, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x16, value: $0 ? 1 : 0)
                    }
                }
            }

            SynthCard(title: "TVA Amplitude Envelope", icon: "chart.xyaxis.line", accent: toneAccent) {
                let l = tone.tvaEnvLevels
                EnvelopeGraphView(
                    times: tone.tvaEnvTimes,
                    levels: [0.0, Double(l[0]) / 127.0, Double(l[1]) / 127.0, Double(l[2]) / 127.0, 0.0],
                    isBipolar: false,
                    accent: toneAccent
                )

                SynthPickerRow(label: "Level Velocity Curve", selection: tone.tvaVelocityCurve, options: JunoCatalogs.velocityCurves) {
                    vm.setToneByte(tone: tIdx, offset: 0x61, value: $0, max: 7)
                }
                SynthSliderRow(label: "Level Velocity Sens", value: tone.tvaVelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x62, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 1 Vel Sens", value: tone.tvaEnvTime1VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x63, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time 4 Vel Sens", value: tone.tvaEnvTime4VelocitySens, range: -63...63, defaultValue: 0, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x64, value: $0 + 64, min: 1, max: 127)
                }
                SynthSliderRow(label: "Time Keyfollow", value: tone.tvaEnvTimeKeyfollowStep, range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                    vm.setToneByte(tone: tIdx, offset: 0x65, value: $0 + 64, min: 54, max: 74)
                }
                Divider()
                ForEach(0..<4, id: \.self) { i in
                    SynthSliderRow(label: "Time \(i + 1) \(i == 0 ? "(Attack)" : i == 3 ? "(Release)" : "")", value: tone.tvaEnvTimes[i], range: 0...127, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x66 + i, value: $0)
                    }
                }
                Divider()
                ForEach(0..<3, id: \.self) { i in
                    SynthSliderRow(label: "Level \(i + 1) \(i == 2 ? "(Sustain)" : "")", value: tone.tvaEnvLevels[i], range: 0...127, accent: toneAccent) {
                        vm.setToneByte(tone: tIdx, offset: 0x6A + i, value: $0)
                    }
                }
            }
        }
    }

    // MARK: - TAB 5: Dual LFO & Interactive 16-Step LFO

    private var lfoAndStepTab: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                lfoCard(lfoIndex: 0, baseOffset: 0x6D, title: "LFO 1")
                lfoCard(lfoIndex: 1, baseOffset: 0x7B, title: "LFO 2")
            }

            SynthCard(title: "16-Step LFO Sequencer (Select Waveform = STEP on LFO 1 or LFO 2)", icon: "chart.bar.xaxis", accent: toneAccent) {
                HStack {
                    SynthPickerRow(label: "Step Curve Type", selection: tone.lfoStepType, options: JunoCatalogs.lfoStepTypes) {
                        vm.setToneByte(tone: tIdx, offset: 0x89, value: $0, max: 1)
                    }
                    .frame(width: 260)

                    Spacer()

                    Text("Quick Shapes:")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button("Ramp Up") { applyStepShape { -36 + ($0 * 72 / 15) } }
                    Button("Ramp Down") { applyStepShape { 36 - ($0 * 72 / 15) } }
                    Button("Octave Alt") { applyStepShape { $0.isMultiple(of: 2) ? 12 : -12 } }
                    Button("Random") { applyStepShape { _ in Int.random(in: -24...24) } }
                    Button("Zero") { applyStepShape { _ in 0 } }
                }
                .controlSize(.small)

                StepLFOEditorView(
                    steps: (0..<16).map { tone.lfoStepValue($0) },
                    accent: toneAccent
                ) { stepIdx, newVal in
                    vm.setToneByte(tone: tIdx, offset: 0x8A + stepIdx, value: newVal + 64, min: 28, max: 100)
                }
            }
        }
    }

    private func lfoCard(lfoIndex: Int, baseOffset: Int, title: String) -> some View {
        SynthCard(title: title, icon: "alternatingcurrent", accent: toneAccent) {
            SynthPickerRow(label: "Waveform", selection: tone.lfoWaveform(lfoIndex), options: JunoCatalogs.lfoWaveforms) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x00, value: $0, max: 12)
            }
            SynthSliderRow(label: "Rate", value: tone.lfoRate(lfoIndex), range: 0...149, defaultValue: 60, valueFormatter: JunoCatalogs.rateDisplay, accent: toneAccent) {
                vm.setToneNibble2(tone: tIdx, offset: baseOffset + 0x01, value: $0)
            }
            SynthPickerRow(label: "Level Offset", selection: tone.lfoOffset(lfoIndex), options: JunoCatalogs.lfoOffsets) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x03, value: $0, max: 4)
            }
            SynthSliderRow(label: "Rate Detune", value: tone.lfoRateDetune(lfoIndex), range: 0...127, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x04, value: $0)
            }
            SynthSliderRow(label: "Delay Time", value: tone.lfoDelayTime(lfoIndex), range: 0...127, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x05, value: $0)
            }
            SynthSliderRow(label: "Delay Keyfollow", value: tone.lfoDelayKeyfollowStep(lfoIndex), range: -10...10, defaultValue: 0, valueFormatter: { "\($0 * 10)%" }, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x06, value: $0 + 64, min: 54, max: 74)
            }
            SynthPickerRow(label: "Fade Mode", selection: tone.lfoFadeMode(lfoIndex), options: JunoCatalogs.lfoFadeModes) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x07, value: $0, max: 3)
            }
            SynthSliderRow(label: "Fade Time", value: tone.lfoFadeTime(lfoIndex), range: 0...127, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x08, value: $0)
            }
            SynthToggleRow(label: "Key Trigger", isOn: tone.lfoKeyTrigger(lfoIndex), accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x09, value: $0 ? 1 : 0)
            }
            Divider()
            SynthSliderRow(label: "Pitch Depth", value: tone.lfoPitchDepth(lfoIndex), range: -63...63, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x0A, value: $0 + 64, min: 1, max: 127)
            }
            SynthSliderRow(label: "TVF Filter Depth", value: tone.lfoTVFDepth(lfoIndex), range: -63...63, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x0B, value: $0 + 64, min: 1, max: 127)
            }
            SynthSliderRow(label: "TVA Amp Depth", value: tone.lfoTVADepth(lfoIndex), range: -63...63, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x0C, value: $0 + 64, min: 1, max: 127)
            }
            SynthSliderRow(label: "Pan Depth", value: tone.lfoPanDepth(lfoIndex), range: -63...63, defaultValue: 0, accent: toneAccent) {
                vm.setToneByte(tone: tIdx, offset: baseOffset + 0x0D, value: $0 + 64, min: 1, max: 127)
            }
        }
    }

    private func applyStepShape(_ generator: (Int) -> Int) {
        for s in 0..<16 {
            let v = max(-36, min(36, generator(s)))
            vm.setToneByte(tone: tIdx, offset: 0x8A + s, value: v + 64, min: 28, max: 100)
        }
    }

    // MARK: - TAB 6: 4x4 Matrix Control Router

    private var matrixControlTab: some View {
        VStack(spacing: 14) {
            ForEach(0..<4, id: \.self) { bus in
                SynthCard(title: "Matrix Control \(bus + 1)", icon: "point.3.connected.trianglepath.dotted", accent: SynthTheme.accentAmber) {
                    SynthPickerRow(
                        label: "Modulation Source",
                        selection: vm.activePatch.common.matrixSource(bus: bus),
                        options: JunoCatalogs.matrixControlSources
                    ) { src in
                        vm.applyEdit { $0.common.setMatrixSource(bus: bus, source: src) }
                    }

                    Divider()

                    ForEach(0..<4, id: \.self) { slot in
                        HStack(spacing: 12) {
                            SynthPickerRow(
                                label: "Destination \(slot + 1)",
                                selection: vm.activePatch.common.matrixDestination(bus: bus, slot: slot),
                                options: JunoCatalogs.matrixControlDestinations
                            ) { dst in
                                vm.applyEdit { $0.common.setMatrixDestination(bus: bus, slot: slot, destination: dst) }
                            }
                            .frame(width: 310)

                            SynthSliderRow(
                                label: "Sens",
                                value: vm.activePatch.common.matrixSens(bus: bus, slot: slot),
                                range: -63...63,
                                defaultValue: 0,
                                accent: SynthTheme.accentAmber
                            ) { sens in
                                vm.applyEdit { $0.common.setMatrixSens(bus: bus, slot: slot, sens: sens) }
                            }

                            // Per-Tone Switch (OFF / ON / REV)
                            HStack(spacing: 4) {
                                ForEach(0..<4, id: \.self) { t in
                                    let st = vm.activePatch.tones[t].controlSwitch(bus: bus, switchIndex: slot)
                                    Button {
                                        let next = (st + 1) % 3
                                        vm.setToneByte(tone: t, offset: 0x17 + bus * 4 + slot, value: next, max: 2)
                                    } label: {
                                        Text("T\(t + 1):\(st == 0 ? "OFF" : st == 1 ? "ON" : "REV")")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 3)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(st == 0 ? Color.white.opacity(0.06) : SynthTheme.toneColor(t).opacity(0.28))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - TAB 7: Effects (Patch MFX, Chorus, Reverb & Tone Routing)

    private var effectsTab: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                SynthCard(title: "Patch Multi-Effects (MFX — 80 Algorithms)", icon: "sparkles", accent: SynthTheme.accentAmber) {
                    SynthPickerRow(label: "MFX Algorithm", selection: vm.activePatch.mfx.mfxType, options: JunoCatalogs.mfxTypeNames) { newType in
                        vm.applyEdit { $0.mfx.setByte(offset: 0x00, value: UInt8(newType)) }
                    }
                    SynthSliderRow(label: "Dry Send Level", value: vm.activePatch.mfx.drySendLevel, range: 0...127, defaultValue: 127, accent: SynthTheme.accentAmber) { v in
                        vm.applyEdit { $0.mfx.setByte(offset: 0x01, value: UInt8(v)) }
                    }
                    SynthSliderRow(label: "Chorus Send Level", value: vm.activePatch.mfx.chorusSendLevel, range: 0...127, defaultValue: 0, accent: SynthTheme.accentAmber) { v in
                        vm.applyEdit { $0.mfx.setByte(offset: 0x02, value: UInt8(v)) }
                    }
                    SynthSliderRow(label: "Reverb Send Level", value: vm.activePatch.mfx.reverbSendLevel, range: 0...127, defaultValue: 0, accent: SynthTheme.accentAmber) { v in
                        vm.applyEdit { $0.mfx.setByte(offset: 0x03, value: UInt8(v)) }
                    }

                    Divider()
                    Text("MFX Parameters 1–16")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)

                    ForEach(0..<16, id: \.self) { p in
                        SynthSliderRow(
                            label: "MFX Param \(p + 1)",
                            value: vm.activePatch.mfx.parameter(p),
                            range: -20000...20000,
                            defaultValue: 0,
                            accent: SynthTheme.accentAmber
                        ) { val in
                            vm.applyEdit { $0.mfx.setParameter(p, value: val) }
                        }
                    }
                }

                VStack(spacing: 14) {
                    SynthCard(title: "Patch Output & Tone Sends", icon: "arrow.triangle.branch", accent: SynthTheme.accentCyan) {
                        SynthPickerRow(
                            label: "Patch Output Assign",
                            selection: vm.activePatch.common.outputAssign == 13 ? 2 : min(1, vm.activePatch.common.outputAssign),
                            options: ["MFX", "MAIN (Bypass MFX)", "PER-TONE"]
                        ) { idx in
                            let raw = (idx == 2) ? 13 : idx
                            vm.setCommonByte(offset: 0x27, value: raw, max: 13)
                        }

                        Divider()
                        ForEach(0..<4, id: \.self) { t in
                            let tn = vm.activePatch.tones[t]
                            let c = SynthTheme.toneColor(t)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Tone \(t + 1) Routing")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(c)
                                SynthSliderRow(label: "Dry Send", value: tn.drySendLevel, range: 0...127, accent: c) {
                                    vm.setToneByte(tone: t, offset: 0x0C, value: $0)
                                }
                                SynthSliderRow(label: "Chorus Send (MFX)", value: tn.chorusSendMFX, range: 0...127, accent: c) {
                                    vm.setToneByte(tone: t, offset: 0x0D, value: $0)
                                }
                                SynthSliderRow(label: "Reverb Send (MFX)", value: tn.reverbSendMFX, range: 0...127, accent: c) {
                                    vm.setToneByte(tone: t, offset: 0x0E, value: $0)
                                }
                            }
                            if t < 3 { Divider().overlay(Color.white.opacity(0.06)) }
                        }
                    }

                    SynthCard(title: "Chorus & Reverb", icon: "waveform.badge.plus", accent: SynthTheme.accentCyan) {
                        SynthPickerRow(label: "Chorus Type", selection: vm.activePatch.chorus.chorusType, options: JunoCatalogs.chorusTypes) { v in
                            vm.applyEdit { $0.chorus.setByte(offset: 0x00, value: UInt8(v)) }
                        }
                        SynthSliderRow(label: "Chorus Level", value: vm.activePatch.chorus.chorusLevel, range: 0...127, defaultValue: 64) { v in
                            vm.applyEdit { $0.chorus.setByte(offset: 0x01, value: UInt8(v)) }
                        }
                        SynthPickerRow(label: "Chorus Output", selection: vm.activePatch.chorus.chorusOutputSelect, options: JunoCatalogs.chorusOutputs) { v in
                            vm.applyEdit { $0.chorus.setByte(offset: 0x03, value: UInt8(v)) }
                        }
                        Divider()
                        SynthPickerRow(label: "Reverb Type", selection: vm.activePatch.reverb.reverbType, options: JunoCatalogs.reverbTypes) { v in
                            vm.applyEdit { $0.reverb.setByte(offset: 0x00, value: UInt8(v)) }
                        }
                        SynthSliderRow(label: "Reverb Level", value: vm.activePatch.reverb.reverbLevel, range: 0...127, defaultValue: 80) { v in
                            vm.applyEdit { $0.reverb.setByte(offset: 0x01, value: UInt8(v)) }
                        }
                    }
                }
            }
        }
    }

    // MARK: - TAB 8: Classic Roland 4-Tone Side-by-Side Comparison Grid

    private var fourToneGridTab: some View {
        SynthCard(title: "4-Tone Side-by-Side Comparison Editor", icon: "tablecells") {
            HStack(alignment: .top, spacing: 10) {
                ForEach(0..<4, id: \.self) { t in
                    let tn = vm.activePatch.tones[t]
                    let isOn = vm.activePatch.tmt.toneSwitch(t)
                    let c = SynthTheme.toneColor(t)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Toggle("TONE \(t + 1)", isOn: Binding(
                                get: { isOn },
                                set: { on in vm.applyEdit { $0.tmt.setToneField(tone: t, fieldOffset: 0, value: on ? 1 : 0) } }
                            ))
                            .toggleStyle(.switch)
                            .tint(c)
                            .controlSize(.small)
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(c)
                            Spacer()
                        }

                        Group {
                            gridMiniSlider("Wave L", value: tn.waveNumberL, range: 0...16384, color: c) {
                                vm.setToneNibble4(tone: t, offset: 0x2C, value: $0)
                            }
                            gridMiniSlider("Level", value: tn.level, range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x00, value: $0)
                            }
                            gridMiniSlider("Pan", value: tn.pan - 64, range: -64...63, color: c) {
                                vm.setToneByte(tone: t, offset: 0x04, value: $0 + 64)
                            }
                            gridMiniSlider("Coarse", value: tn.coarseTune, range: -48...48, color: c) {
                                vm.setToneByte(tone: t, offset: 0x01, value: $0 + 64, min: 16, max: 112)
                            }
                            gridMiniSlider("Fine", value: tn.fineTune, range: -50...50, color: c) {
                                vm.setToneByte(tone: t, offset: 0x02, value: $0 + 64, min: 14, max: 114)
                            }
                        }

                        Divider()

                        Group {
                            Picker("Filter", selection: Binding(
                                get: { tn.tvfFilterType },
                                set: { vm.setToneByte(tone: t, offset: 0x48, value: $0, max: 6) }
                            )) {
                                ForEach(0..<JunoCatalogs.tvfFilterTypes.count, id: \.self) { idx in
                                    Text(JunoCatalogs.tvfFilterTypes[idx]).tag(idx)
                                }
                            }
                            .controlSize(.small)

                            gridMiniSlider("Cutoff", value: tn.tvfCutoff, range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x49, value: $0)
                            }
                            gridMiniSlider("Reso", value: tn.tvfResonance, range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x4D, value: $0)
                            }
                            gridMiniSlider("TVF Depth", value: tn.tvfEnvDepth, range: -63...63, color: c) {
                                vm.setToneByte(tone: t, offset: 0x4F, value: $0 + 64, min: 1, max: 127)
                            }
                        }

                        Divider()

                        Group {
                            gridMiniSlider("TVA Atk", value: tn.tvaEnvTimes[0], range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x66, value: $0)
                            }
                            gridMiniSlider("TVA Dcy", value: tn.tvaEnvTimes[1], range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x67, value: $0)
                            }
                            gridMiniSlider("TVA Sus", value: tn.tvaEnvLevels[2], range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x6C, value: $0)
                            }
                            gridMiniSlider("TVA Rel", value: tn.tvaEnvTimes[3], range: 0...127, color: c) {
                                vm.setToneByte(tone: t, offset: 0x69, value: $0)
                            }
                            gridMiniSlider("LFO1 Rate", value: tn.lfoRate(0), range: 0...149, color: c) {
                                vm.setToneNibble2(tone: t, offset: 0x6E, value: $0)
                            }
                            gridMiniSlider("LFO1 Pit", value: tn.lfoPitchDepth(0), range: -63...63, color: c) {
                                vm.setToneByte(tone: t, offset: 0x77, value: $0 + 64, min: 1, max: 127)
                            }
                        }
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.black.opacity(isOn ? 0.28 : 0.14))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(c.opacity(isOn ? 0.45 : 0.12), lineWidth: 1))
                    )
                }
            }
        }
    }

    private func gridMiniSlider(_ label: String, value: Int, range: ClosedRange<Int>, color: Color, onChange: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(value)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(color)
            }
            Slider(
                value: Binding(
                    get: { Double(max(range.lowerBound, min(range.upperBound, value))) },
                    set: { onChange(Int($0.rounded())) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound)
            )
            .tint(color)
            .controlSize(.mini)
        }
    }
}
