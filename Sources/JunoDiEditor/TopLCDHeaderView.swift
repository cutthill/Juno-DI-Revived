import SwiftUI
import JunoCore

struct TopLCDHeaderView: View {
    @ObservedObject var vm: JunoWorkstationViewModel
    @ObservedObject var midi: JunoMIDIManager
    @Binding var showWriteUserSheet: Bool
    @Binding var showMIDIMonitorSheet: Bool

    var body: some View {
        VStack(spacing: 10) {
            // Top hardware connection & action bar
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    Circle()
                        .fill(midi.isConnected ? SynthTheme.ledGreen : SynthTheme.ledRed)
                        .frame(width: 9, height: 9)
                        .shadow(color: midi.isConnected ? SynthTheme.ledGreen : .clear, radius: 4)

                    Text("ROLAND JUNO-Di")
                        .font(.system(size: 13, weight: .black, design: .rounded))
                        .tracking(1.1)

                    Text(midi.isConnected ? "\(midi.connectedDeviceName) • ID \(Int(midi.deviceID) + 1) • FW \(midi.firmwareVersion)" : "USB Offline (Use GENERIC Mode)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                if !midi.sources.isEmpty {
                    Menu {
                        Section("MIDI Input") {
                            ForEach(midi.sources) { src in
                                Button {
                                    midi.selectedSourceID = src.id
                                } label: {
                                    HStack {
                                        Text(src.name)
                                        if midi.selectedSourceID == src.id { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        }
                        Section("MIDI Output") {
                            ForEach(midi.destinations) { dst in
                                Button {
                                    midi.selectedDestinationID = dst.id
                                } label: {
                                    HStack {
                                        Text(dst.name)
                                        if midi.selectedDestinationID == dst.id { Image(systemName: "checkmark") }
                                    }
                                }
                            }
                        }
                        Divider()
                        Button("Rescan CoreMIDI Ports") {
                            midi.refreshEndpoints(autoSelectJuno: true)
                        }
                    } label: {
                        Label("MIDI Ports", systemImage: "cable.connector")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .controlSize(.small)
                } else {
                    Button {
                        midi.refreshEndpoints(autoSelectJuno: true)
                    } label: {
                        Label("Reconnect", systemImage: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .controlSize(.small)
                }

                Spacer()

                // Audition chord strip
                HStack(spacing: 4) {
                    Image(systemName: "pianokeys")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Button("C3") { vm.triggerAuditionChord([48]) }
                    Button("C4") { vm.triggerAuditionChord([60]) }
                    Button("Maj7") { vm.triggerAuditionChord([60, 64, 67, 71]) }
                    Button("Min9") { vm.triggerAuditionChord([57, 60, 64, 67, 71]) }
                    Button {
                        vm.stopAuditionNotes()
                    } label: {
                        Image(systemName: "stop.fill")
                    }
                    .help("All Notes Off / Panic")
                }
                .controlSize(.small)

                Divider().frame(height: 18)

                Button {
                    Task { await vm.syncActiveStateFromHardware(alsoScanUserNamesIfNeeded: false) }
                } label: {
                    Label(vm.isSyncingPatch ? "Syncing…" : "SYNC Read", systemImage: "arrow.triangle.2.circlepath")
                }
                .controlSize(.small)
                .disabled(!midi.isConnected || vm.isSyncingPatch)
                .help("Read active Temporary Patch and Setup from JUNO-Di")

                Button {
                    Task { await vm.pushPatchToTemporaryMemory(vm.activePatch) }
                } label: {
                    Label("Push to Synth", systemImage: "paperplane.fill")
                }
                .controlSize(.small)
                .disabled(!midi.isConnected)
                .help("Send all editor parameters to JUNO-Di Temporary Patch memory")

                Button {
                    showWriteUserSheet = true
                } label: {
                    Label("Write User…", systemImage: "square.and.arrow.down.on.square.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(SynthTheme.accentAmber)
                .controlSize(.small)
                .help("Write active patch permanently to a JUNO-Di User Patch slot (U001–U128)")

                Button {
                    showMIDIMonitorSheet = true
                } label: {
                    Image(systemName: "waveform.path.ecg.rectangle")
                }
                .controlSize(.small)
                .help("Open live MIDI / SysEx Monitor")
            }

            // Backlit JUNO-Di LCD + Tone 1-4 Master Strip
            HStack(spacing: 12) {
                // Backlit LCD Screen
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        // Mode Switch (PATCH / PERFORM)
                        Picker("", selection: Binding(
                            get: { min(1, vm.setup.soundMode) },
                            set: { newMode in Task { await vm.setHardwareSoundMode(newMode) } }
                        )) {
                            Text("PATCH").tag(0)
                            Text("PERFORM").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 150)
                        .controlSize(.small)

                        Text("\(vm.currentBankID) \(String(format: "%03d", vm.currentProgramIndex + 1))")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(SynthTheme.accentAmber)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 5))

                        // Editable 12-char Patch Name
                        TextField("Patch Name", text: Binding(
                            get: { vm.activePatch.common.name },
                            set: { vm.setPatchName($0) }
                        ))
                        .textFieldStyle(.plain)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .foregroundStyle(SynthTheme.accentCyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                        .frame(width: 195)

                        // Category Picker
                        Picker("Category", selection: Binding(
                            get: { vm.activePatch.common.categoryID },
                            set: { vm.setCommonByte(offset: 0x0C, value: $0) }
                        )) {
                            ForEach(JunoCatalogs.categories) { cat in
                                Text("[\(cat.code)] \(cat.name)").tag(cat.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 165)

                        if vm.hasUnsavedEdits {
                            Text("EDITED")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(SynthTheme.accentAmber.opacity(0.25), in: Capsule())
                                .foregroundStyle(SynthTheme.accentAmber)
                        }
                    }

                    HStack(spacing: 14) {
                        HStack(spacing: 4) {
                            Text("LEVEL")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { Double(vm.activePatch.common.level) },
                                    set: { vm.setCommonByte(offset: 0x0E, value: Int($0)) }
                                ),
                                in: 0...127
                            )
                            .frame(width: 85)
                            .tint(SynthTheme.accentCyan)
                            Text("\(vm.activePatch.common.level)")
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 26, alignment: .trailing)
                        }

                        HStack(spacing: 4) {
                            Text("PAN")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Slider(
                                value: Binding(
                                    get: { Double(vm.activePatch.common.pan) },
                                    set: { vm.setCommonByte(offset: 0x0F, value: Int($0)) }
                                ),
                                in: 0...127
                            )
                            .frame(width: 75)
                            .tint(SynthTheme.accentCyan)
                            Text(JunoCatalogs.panDisplay(vm.activePatch.common.pan))
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 30, alignment: .trailing)
                        }

                        Toggle("POLY", isOn: Binding(
                            get: { vm.activePatch.common.isPoly },
                            set: { vm.setCommonByte(offset: 0x16, value: $0 ? 1 : 0) }
                        ))
                        .toggleStyle(.button)
                        .controlSize(.mini)

                        Toggle("PORTA", isOn: Binding(
                            get: { vm.activePatch.common.portamentoSwitch },
                            set: { vm.setCommonByte(offset: 0x19, value: $0 ? 1 : 0) }
                        ))
                        .toggleStyle(.button)
                        .controlSize(.mini)

                        Text(vm.statusBanner)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(SynthTheme.accentCyan.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(SynthTheme.lcdBg)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(SynthTheme.lcdBorder, lineWidth: 1.2))
                )

                // Tone 1-4 Quick Switch / Select / Level Strip (faithful to JUNO-Di Editor toolbar)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("TONES (1–4)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Menu {
                            Button("Copy Tone \(vm.selectedToneIndex + 1)") {
                                vm.copyTone(vm.selectedToneIndex)
                            }
                            Button("Paste into Tone \(vm.selectedToneIndex + 1)") {
                                Task { await vm.pasteTone(to: vm.selectedToneIndex) }
                            }
                            .disabled(vm.copiedTone == nil)
                            Divider()
                            Button("Save Patch to Mac Library") {
                                vm.saveActivePatchToLocalLibrary()
                            }
                            Divider()
                            Button("Initialize Patch (INIT PATCH)", role: .destructive) {
                                Task { await vm.initializeActivePatch() }
                            }
                        } label: {
                            Label("Utilities", systemImage: "ellipsis.circle")
                                .font(.system(size: 11))
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { t in
                            let isOn = vm.activePatch.tmt.toneSwitch(t)
                            let isSelected = (vm.selectedToneIndex == t)
                            let tColor = SynthTheme.toneColor(t)

                            VStack(spacing: 4) {
                                HStack(spacing: 4) {
                                    // Power LED Switch
                                    Button {
                                        vm.applyEdit { patch in
                                            patch.tmt.setToneField(tone: t, fieldOffset: 0, value: isOn ? 0 : 1)
                                        }
                                    } label: {
                                        Circle()
                                            .fill(isOn ? tColor : Color.gray.opacity(0.3))
                                            .frame(width: 10, height: 10)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Toggle Tone \(t + 1) On/Off")

                                    // Edit Select Button
                                    Button {
                                        vm.selectedToneIndex = t
                                    } label: {
                                        Text("T\(t + 1)")
                                            .font(.system(size: 11, weight: .bold, design: .rounded))
                                            .foregroundStyle(isSelected ? .black : .primary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .fill(isSelected ? tColor : Color.white.opacity(0.08))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }

                                Text("W:\(vm.activePatch.tones[t].waveNumberL)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(isOn ? tColor : .secondary)
                            }
                            .padding(5)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(Color.black.opacity(0.25))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7)
                                            .strokeBorder(isSelected ? tColor : Color.white.opacity(0.06), lineWidth: 1)
                                    )
                            )
                        }
                    }
                }
                .padding(10)
                .frame(width: 295)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(SynthTheme.cardBg)
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
                )
            }
        }
        .padding(12)
        .background(SynthTheme.panelBg)
    }
}
