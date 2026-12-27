import AppKit
import SwiftUI
import UniformTypeIdentifiers
import JunoCore

struct LibrarianSidebarView: View {
    enum SidebarTab: String, CaseIterable {
        case user = "User (128)"
        case presets = "Presets"
        case mac = "Mac Library"
    }

    @ObservedObject var vm: JunoWorkstationViewModel
    @Binding var showWriteUserSheet: Bool
    @State private var sidebarTab: SidebarTab = .user
    @State private var selectedPresetBankID: String = "PR-A"

    var body: some View {
        VStack(spacing: 0) {
            // Mode Switcher
            VStack(spacing: 8) {
                HStack {
                    Image(systemName: "books.vertical.fill")
                        .foregroundStyle(SynthTheme.accentAmber)
                    Text("LIBRARIAN")
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .tracking(1.0)
                    Spacer()
                }

                Picker("", selection: $sidebarTab) {
                    ForEach(SidebarTab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
            }
            .padding(10)
            .background(SynthTheme.panelBg)

            Divider()

            switch sidebarTab {
            case .user:
                userBankSection
            case .presets:
                presetBrowserSection
            case .mac:
                macLibrarySection
            }
        }
        .background(SynthTheme.chassisBg)
    }

    // MARK: - 1. Hardware User Bank (U001...U128)

    private var userBankSection: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.system(size: 11))
                    TextField("Search User Patches…", text: $vm.librarianSearchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !vm.librarianSearchText.isEmpty {
                        Button {
                            vm.librarianSearchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))

                HStack(spacing: 6) {
                    Menu {
                        Button("All Categories") { vm.selectedCategoryFilter = nil }
                        Divider()
                        ForEach(JunoCatalogs.categories) { cat in
                            Button("[\(cat.code)] \(cat.name)") {
                                vm.selectedCategoryFilter = cat.id
                            }
                        }
                    } label: {
                        let label = vm.selectedCategoryFilter.map { "[\(JunoCatalogs.category(for: $0).code)]" } ?? "All Cats"
                        Label(label, systemImage: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 11))
                    }
                    .controlSize(.small)

                    Spacer()

                    if vm.isScanningUserBank {
                        Button("Cancel") {
                            vm.cancelBankScan()
                        }
                        .controlSize(.small)
                    } else {
                        Button {
                            vm.scanUserBankHeaders()
                        } label: {
                            Label("Scan 128", systemImage: "arrow.down.circle")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .controlSize(.small)
                        .disabled(!vm.midi.isConnected)
                        .help("Read all 128 User Patch names & categories from JUNO-Di")
                    }
                }

                if vm.isScanningUserBank {
                    ProgressView(value: vm.bankScanProgress)
                        .tint(SynthTheme.accentAmber)
                        .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Button {
                        importPatchFile()
                    } label: {
                        Label("Import .syx", systemImage: "square.and.arrow.down")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        Task { await backupFullUserBankToDisk() }
                    } label: {
                        Label("Backup Bank", systemImage: "externaldrive.fill.badge.checkmark")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .disabled(!vm.midi.isConnected || vm.isScanningUserBank)
                }
            }
            .padding(8)
            .background(SynthTheme.panelBg.opacity(0.7))

            Divider()

            List(vm.filteredUserSlots) { slot in
                let isCurrent = (vm.currentBankID == "USER" && vm.currentProgramIndex == slot.id)
                HStack(spacing: 8) {
                    Text(slot.displayNumber)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(isCurrent ? SynthTheme.accentAmber : .secondary)
                        .frame(width: 38, alignment: .leading)

                    Text(slot.name)
                        .font(.system(size: 12, weight: isCurrent ? .bold : .regular, design: .monospaced))
                        .foregroundStyle(slot.isLoadedFromHardware ? .primary : .secondary)
                        .lineLimit(1)

                    Spacer()

                    if slot.isLoadedFromHardware {
                        Text(slot.category.code)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(SynthTheme.accentCyan)
                    }
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
                .listRowBackground(isCurrent ? SynthTheme.accentAmber.opacity(0.18) : Color.clear)
                .onTapGesture {
                    if let userBank = JunoCatalogs.patchBanks.first(where: { $0.isUser }) {
                        Task { await vm.selectPatchOnHardware(bank: userBank, programIndex: slot.id) }
                    }
                }
                .contextMenu {
                    Button("Load & Edit \(slot.displayNumber)") {
                        if let userBank = JunoCatalogs.patchBanks.first(where: { $0.isUser }) {
                            Task { await vm.selectPatchOnHardware(bank: userBank, programIndex: slot.id) }
                        }
                    }
                    Button("Write Current Editor Patch to \(slot.displayNumber)…") {
                        Task { _ = await vm.writePatchToUserSlot(vm.activePatch, slotIndex: slot.id) }
                    }
                    .disabled(!vm.midi.isConnected)
                    Divider()
                    Button("Export Active Patch as .syx…") {
                        exportPatchAsSysEx(vm.activePatch)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - 2. Factory Preset Browser (All 1,082 Presets + 128 GM2)

    private var presetBrowserSection: some View {
        let presetBanks = JunoCatalogs.patchBanks.filter { !$0.isUser }
        let chosenBank = presetBanks.first(where: { $0.id == selectedPresetBankID }) ?? presetBanks[0]

        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Picker("Bank", selection: $selectedPresetBankID) {
                    ForEach(presetBanks) { b in
                        Text(b.name).tag(b.id)
                    }
                }
                .labelsHidden()
                .controlSize(.small)

                Text("Click any preset slot to switch your JUNO-Di and pull all 4 Tones, Filters, Envelopes & MFX into the editor.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .background(SynthTheme.panelBg.opacity(0.7))

            Divider()

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 6)], spacing: 6) {
                    ForEach(0..<chosenBank.patchCount, id: \.self) { pc in
                        let isSelected = (vm.currentBankID == chosenBank.id && vm.currentProgramIndex == pc)
                        Button {
                            Task { await vm.selectPatchOnHardware(bank: chosenBank, programIndex: pc) }
                        } label: {
                            VStack(spacing: 2) {
                                Text(chosenBank.id)
                                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%03d", pc + 1))
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isSelected ? .black : SynthTheme.accentCyan)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isSelected ? SynthTheme.accentCyan : SynthTheme.cardBg)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
        }
    }

    // MARK: - 3. Local Mac Library

    private var macLibrarySection: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        vm.saveActivePatchToLocalLibrary()
                    } label: {
                        Label("Save Current", systemImage: "plus.square.on.square")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        exportPatchAsSysEx(vm.activePatch)
                    } label: {
                        Label("Export .syx", systemImage: "square.and.arrow.up")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Button {
                        importPatchFile()
                    } label: {
                        Label("Import .syx / Bank", systemImage: "folder.badge.plus")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                }
            }
            .padding(8)
            .background(SynthTheme.panelBg.opacity(0.7))

            Divider()

            if vm.localLibrary.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                    Text("No Mac Library Patches Yet")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Click “Save Current” or import a .syx file to store unlimited patches on your Mac.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                    Spacer()
                }
            } else {
                List(vm.localLibrary) { item in
                    let cat = JunoCatalogs.category(for: item.patch.common.categoryID)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.patch.common.name)
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                            Text("\(cat.name) • \(item.savedAt.formatted(date: .abbreviated, time: .shortened))")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Audition") {
                            Task { await vm.pushPatchToTemporaryMemory(item.patch) }
                        }
                        .controlSize(.mini)
                    }
                    .padding(.vertical, 3)
                    .contextMenu {
                        Button("Audition in JUNO-Di Temporary Memory") {
                            Task { await vm.pushPatchToTemporaryMemory(item.patch) }
                        }
                        Button("Export as .syx…") {
                            exportPatchAsSysEx(item.patch)
                        }
                        Divider()
                        Button("Delete from Mac Library", role: .destructive) {
                            vm.deleteFromLocalLibrary(item.id)
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: - File Dialogs (.syx & JSON Bank Backup)

    private func exportPatchAsSysEx(_ patch: JunoPatch) {
        let panel = NSSavePanel()
        panel.title = "Export JUNO-Di Patch SysEx (.syx)"
        let safeName = patch.common.name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        panel.nameFieldStringValue = "\(safeName.isEmpty ? "JunoDiPatch" : safeName).syx"
        panel.allowedContentTypes = [UTType(filenameExtension: "syx") ?? .data]

        if panel.runModal() == .OK, let url = panel.url {
            let data = patch.exportSysExData(deviceID: vm.midi.deviceID, baseAddress: .temporaryPatchModePart1)
            try? data.write(to: url, options: .atomic)
            vm.statusBanner = "Exported '\(patch.common.name)' to \(url.lastPathComponent)"
        }
    }

    private func importPatchFile() {
        let panel = NSOpenPanel()
        panel.title = "Import JUNO-Di Patch (.syx or .json)"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) {
            if url.pathExtension.lowercased() == "json" {
                if let bankDoc = try? JSONDecoder().decode(JunoBankBackupDocument.self, from: data) {
                    for p in bankDoc.patches.reversed() {
                        vm.localLibrary.insert(SavedLibraryPatch(notes: "Imported Bank", patch: p), at: 0)
                    }
                    sidebarTab = .mac
                    vm.statusBanner = "Imported \(bankDoc.patches.count) patches into Mac Library"
                    return
                } else if let single = try? JSONDecoder().decode(JunoPatch.self, from: data) {
                    Task { await vm.pushPatchToTemporaryMemory(single) }
                    vm.saveActivePatchToLocalLibrary(notes: "Imported JSON")
                    return
                }
            }

            if let patch = JunoPatch.importFromSysExData(data) {
                Task { await vm.pushPatchToTemporaryMemory(patch) }
                vm.saveActivePatchToLocalLibrary(notes: "Imported from \(url.lastPathComponent)")
                sidebarTab = .mac
            } else {
                vm.statusBanner = "Could not parse JUNO-Di SysEx data from \(url.lastPathComponent)"
            }
        }
    }

    private func backupFullUserBankToDisk() async {
        guard let allPatches = await vm.readFullUserBankFromHardware() else { return }

        let panel = NSSavePanel()
        panel.title = "Save Full 128-Patch JUNO-Di User Bank Backup"
        let dateTag = ISO8601DateFormatter().string(from: Date()).prefix(10)
        panel.nameFieldStringValue = "JUNO-Di-UserBank-\(dateTag).junobank.json"

        if panel.runModal() == .OK, let url = panel.url {
            let doc = JunoBankBackupDocument(patches: allPatches)
            let enc = JSONEncoder()
            enc.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let jsonData = try? enc.encode(doc) {
                try? jsonData.write(to: url, options: .atomic)
                // Also save companion standard .syx dump next to it
                let syxURL = url.deletingPathExtension().appendingPathExtension("syx")
                let allSyx = allPatches.enumerated().flatMap { idx, patch in
                    patch.makeAllDT1Packets(deviceID: vm.midi.deviceID, baseAddress: .userPatch(slotIndex: idx)).flatMap { $0 }
                }
                try? Data(allSyx).write(to: syxURL, options: .atomic)
                vm.statusBanner = "Backed up 128 User Patches to \(url.lastPathComponent) (+ .syx)"
            }
        }
    }
}

// MARK: - Write to User Slot Sheet

struct WriteToUserSlotSheet: View {
    @ObservedObject var vm: JunoWorkstationViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var targetSlot: Int = 0
    @State private var isWriting: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "square.and.arrow.down.on.square.fill")
                    .foregroundStyle(SynthTheme.accentAmber)
                    .font(.title2)
                VStack(alignment: .leading) {
                    Text("Write Patch to JUNO-Di User Memory")
                        .font(.headline)
                    Text("Permanently stores the current editor patch into internal User memory (U001–U128).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            HStack {
                Text("Patch Name (12 chars):")
                    .frame(width: 155, alignment: .leading)
                TextField("Patch Name", text: Binding(
                    get: { vm.activePatch.common.name },
                    set: { vm.setPatchName($0) }
                ))
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
            }

            HStack {
                Text("Destination User Slot:")
                    .frame(width: 155, alignment: .leading)
                Picker("Target Slot", selection: $targetSlot) {
                    ForEach(vm.userSlots) { slot in
                        Text("\(slot.displayNumber) — \(slot.name) [\(slot.category.code)]")
                            .tag(slot.id)
                    }
                }
                .labelsHidden()
            }

            let existing = vm.userSlots[targetSlot]
            if existing.isLoadedFromHardware {
                Text("Current occupant of \(existing.displayNumber): “\(existing.name)” (\(existing.category.name)) will be overwritten.")
                    .font(.caption)
                    .foregroundStyle(SynthTheme.accentAmber)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button {
                    isWriting = true
                    Task {
                        let ok = await vm.writePatchToUserSlot(vm.activePatch, slotIndex: targetSlot)
                        isWriting = false
                        if ok { dismiss() }
                    }
                } label: {
                    if isWriting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Write to \(String(format: "U%03d", targetSlot + 1))")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(SynthTheme.accentAmber)
                .disabled(!vm.midi.isConnected || isWriting)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
        .onAppear {
            if vm.currentBankID == "USER" {
                targetSlot = vm.currentProgramIndex
            }
        }
    }
}

// MARK: - Live MIDI / SysEx Monitor Sheet

struct MIDIMonitorSheet: View {
    @ObservedObject var midi: JunoMIDIManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("Live MIDI & SysEx Monitor", systemImage: "waveform.path.ecg.rectangle")
                    .font(.headline)
                Spacer()
                Button("Send Identity Request") {
                    Task { _ = await midi.performIdentityHandshake() }
                }
                .controlSize(.small)
                Button("Clear") { midi.clearLogs() }
                    .controlSize(.small)
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.small)
            }

            List(midi.midiLogs.reversed()) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(entry.direction.rawValue)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(directionColor(entry.direction).opacity(0.22), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(directionColor(entry.direction))
                        Text(entry.summary)
                            .font(.system(size: 11, weight: .semibold))
                        Spacer()
                        Text(entry.timestamp.formatted(date: .omitted, time: .standard))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if !entry.hex.isEmpty {
                        Text(entry.hex)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(.vertical, 2)
            }
            .listStyle(.bordered)
        }
        .padding(16)
        .frame(width: 680, height: 460)
    }

    private func directionColor(_ dir: MIDILogEntry.Direction) -> Color {
        switch dir {
        case .tx: return SynthTheme.accentAmber
        case .rx: return SynthTheme.accentCyan
        case .info: return SynthTheme.ledGreen
        }
    }
}
