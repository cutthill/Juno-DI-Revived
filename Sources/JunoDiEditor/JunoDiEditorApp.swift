import AppKit
import SwiftUI
import JunoCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
enum JunoDiEditorLauncher {
    static func main() {
        if CommandLine.arguments.contains("--verify-hardware") {
            runHardwareVerificationCLI()
        } else {
            JunoDiEditorApp.main()
        }
    }

    @MainActor
    private static func runHardwareVerificationCLI() {
        let vm = JunoWorkstationViewModel()
        var done = false

        Task { @MainActor in
            print("=== JUNO-Di Editor Hardware Verification ===")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard vm.midi.isConnected else {
                print("ERROR: Roland JUNO-Di not detected in CoreMIDI.")
                exit(1)
            }
            await vm.syncActiveStateFromHardware(alsoScanUserNamesIfNeeded: false)
            let p = vm.activePatch
            let cat = JunoCatalogs.category(for: p.common.categoryID)
            print("Connected Port : \(vm.midi.connectedDeviceName)")
            print("Device ID / FW : ID \(Int(vm.midi.deviceID) + 1) (0x\(String(format: "%02X", vm.midi.deviceID))) / FW \(vm.midi.firmwareVersion)")
            print("Sound Mode     : \(vm.setup.soundModeName) (\(vm.currentBankID) \(String(format: "%03d", vm.currentProgramIndex + 1)))")
            print("Active Patch   : '\(p.common.name)' [\(cat.code) - \(cat.name)], Level=\(p.common.level), Pan=\(JunoCatalogs.panDisplay(p.common.pan))")
            print("Structure      : 1&2=Type \(p.tmt.structure12 + 1), 3&4=Type \(p.tmt.structure34 + 1)")
            print("MFX / Cho / Rev: \(JunoCatalogs.mfxName(p.mfx.mfxType)) | Chorus=\(JunoCatalogs.chorusTypes[p.chorus.chorusType])(\(p.chorus.chorusLevel)) | Reverb=\(JunoCatalogs.reverbTypes[min(5, p.reverb.reverbType)])(\(p.reverb.reverbLevel))")
            for t in 0..<4 {
                let tn = p.tones[t]
                let sw = p.tmt.toneSwitch(t) ? "ON " : "OFF"
                let flt = JunoCatalogs.tvfFilterTypes[min(6, tn.tvfFilterType)]
                print("  Tone \(t + 1) [\(sw)] : WaveL=\(tn.waveNumberL) WaveR=\(tn.waveNumberR) Level=\(tn.level) Filter=\(flt)(Cut:\(tn.tvfCutoff), Res:\(tn.tvfResonance)) Key=\(JunoCatalogs.midiNoteName(p.tmt.keyRangeLower(t)))..\(JunoCatalogs.midiNoteName(p.tmt.keyRangeUpper(t))) Vel=\(p.tmt.velocityRangeLower(t))..\(p.tmt.velocityRangeUpper(t))")
            }

            print("\nScanning User Slots U001–U008...")
            for slot in 0..<8 {
                let addr = RolandAddress.userPatch(slotIndex: slot)
                if let hdr = await vm.midi.requestData(address: addr, byteCount: 16, timeoutSeconds: 0.4), hdr.count >= 15 {
                    let chars = hdr[0..<12].map { Character(UnicodeScalar(($0 >= 32 && $0 <= 125) ? $0 : 32)) }
                    let name = String(chars).trimmingCharacters(in: .whitespaces)
                    let c = JunoCatalogs.category(for: Int(hdr[12]))
                    print(String(format: "  U%03d: %-12@ [%@ - %@]", slot + 1, name as NSString, c.code as NSString, c.name as NSString))
                }
            }
            done = true
        }

        while !done {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        exit(0)
    }
}

struct JunoDiEditorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var workstation = JunoWorkstationViewModel()
    @State private var showWriteUserSheet = false
    @State private var showMIDIMonitorSheet = false

    var body: some Scene {
        WindowGroup("JUNO-Di Patch Editor & Librarian") {
            NavigationSplitView {
                LibrarianSidebarView(
                    vm: workstation,
                    showWriteUserSheet: $showWriteUserSheet
                )
                .navigationSplitViewColumnWidth(min: 265, ideal: 295, max: 360)
            } detail: {
                VStack(spacing: 0) {
                    TopLCDHeaderView(
                        vm: workstation,
                        midi: workstation.midi,
                        showWriteUserSheet: $showWriteUserSheet,
                        showMIDIMonitorSheet: $showMIDIMonitorSheet
                    )
                    Divider()
                    PatchEditorTabsView(vm: workstation)
                }
            }
            .frame(minWidth: 1160, minHeight: 740)
            .preferredColorScheme(.dark)
            .sheet(isPresented: $showWriteUserSheet) {
                WriteToUserSlotSheet(vm: workstation)
                    .preferredColorScheme(.dark)
            }
            .sheet(isPresented: $showMIDIMonitorSheet) {
                MIDIMonitorSheet(midi: workstation.midi)
                    .preferredColorScheme(.dark)
            }
        }
        .commands {
            CommandMenu("JUNO-Di") {
                Button("Sync Active Patch from Hardware") {
                    Task { await workstation.syncActiveStateFromHardware() }
                }
                .keyboardShortcut("r", modifiers: [.command])

                Button("Scan All 128 User Patches") {
                    workstation.scanUserBankHeaders()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])

                Divider()

                Button("Write Patch to User Slot…") {
                    showWriteUserSheet = true
                }
                .keyboardShortcut("s", modifiers: [.command])

                Button("Save Patch to Mac Library") {
                    workstation.saveActivePatchToLocalLibrary()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                ForEach(0..<4, id: \.self) { t in
                    Button("Select Tone \(t + 1)") {
                        workstation.selectedToneIndex = t
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(t + 1)")), modifiers: [.command])
                }

                Divider()

                Button("Open MIDI / SysEx Monitor…") {
                    showMIDIMonitorSheet = true
                }
                .keyboardShortcut("m", modifiers: [.command, .option])
            }
        }
    }
}
