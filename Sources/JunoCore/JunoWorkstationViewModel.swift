import Foundation

/// Central workstation state coordinating the live Patch Editor, 128-slot User Librarian, and Mac Local Library.
@MainActor
public final class JunoWorkstationViewModel: ObservableObject {
    public let midi: JunoMIDIManager

    // Hardware & mode status
    @Published public var setup = JunoSetupState()
    @Published public var activePatch = JunoPatch()
    @Published public var selectedToneIndex: Int = 0
    @Published public var activePerformancePartIndex: Int = 0

    // Current selected patch origin
    @Published public var currentBankID: String = "PR-A"
    @Published public var currentProgramIndex: Int = 0 // 0...127
    @Published public var hasUnsavedEdits: Bool = false

    // Librarian state
    @Published public var userSlots: [UserPatchSlot] = (0..<128).map { UserPatchSlot(id: $0) }
    @Published public var localLibrary: [SavedLibraryPatch] = []
    @Published public var librarianSearchText: String = ""
    @Published public var selectedCategoryFilter: Int? = nil

    // Sync / progress status
    @Published public private(set) var isSyncingPatch: Bool = false
    @Published public private(set) var isScanningUserBank: Bool = false
    @Published public private(set) var bankScanProgress: Double = 0.0
    @Published public var statusBanner: String = "Ready — connect Roland JUNO-Di in GENERIC USB mode"

    // Tone clipboard & Audition state
    @Published public private(set) var copiedTone: JunoPatchTone?
    @Published public var heldAuditionNotes: Set<UInt8> = []

    // Internal tracking for incoming CC0/CC32/PC from physical keyboard
    private var observedBankMSB: UInt8 = 87
    private var observedBankLSB: UInt8 = 64
    private var pcReloadTask: Task<Void, Never>?
    private var bankScanTask: Task<Void, Never>?

    private let libraryFileURL: URL

    public init(midi: JunoMIDIManager? = nil, storageDirectory: URL? = nil) {
        self.midi = midi ?? JunoMIDIManager(autoStart: true)

        let baseDir: URL
        if let storageDirectory {
            baseDir = storageDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            baseDir = appSupport.appendingPathComponent("JunoDiEditor", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        self.libraryFileURL = baseDir.appendingPathComponent("LocalPatchLibrary.json")

        loadLocalLibraryFromDisk()
        bindMIDICallbacks()
    }

    // MARK: - Active Temporary Patch Base Address

    public var activeTemporaryPatchBaseAddress: RolandAddress {
        if setup.soundMode == 1 {
            return .temporaryPerformancePatch(partIndex: activePerformancePartIndex)
        }
        return .temporaryPatchModePart1
    }

    // MARK: - MIDI Event Bindings

    private func bindMIDICallbacks() {
        midi.onHardwareConnected = { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                await self.syncActiveStateFromHardware(alsoScanUserNamesIfNeeded: true)
            }
        }

        midi.onDT1Received = { [weak self] address, data in
            guard let self else { return }
            // Apply unsolicited front-panel parameter edits to Setup or Active Temporary Patch
            if address.b0 == 0x01 && address.b1 == 0x00 && address.b2 == 0x00 {
                var buf = self.setup.rawBytes
                let offset = Int(address.b3)
                for i in 0..<data.count where (offset + i) < buf.count {
                    buf[offset + i] = data[i]
                }
                self.setup = JunoSetupState(rawBytes: buf)
            } else {
                let base = self.activeTemporaryPatchBaseAddress
                if self.activePatch.applyIncomingDT1(patchBase: base, address: address, data: data) {
                    self.objectWillChange.send()
                }
            }
        }

        midi.onChannelEvent = { [weak self] event in
            guard let self else { return }
            switch event {
            case let .controlChange(_, cc, val):
                if cc == 0 {
                    self.observedBankMSB = val
                } else if cc == 32 {
                    self.observedBankLSB = val
                } else if cc >= 80 && cc <= 83 {
                    // Front-panel Tone 1...4 level CC
                    let t = Int(cc - 80)
                    self.activePatch.tones[t].rawBytes[0x00] = val
                }
            case let .programChange(_, pc):
                self.currentProgramIndex = Int(pc)
                if let matched = JunoCatalogs.patchBanks.first(where: { $0.msb == self.observedBankMSB && $0.lsb == self.observedBankLSB }) {
                    self.currentBankID = matched.id
                }
                // Debounce and pull the newly selected patch's full parameters from the Juno-Di!
                self.pcReloadTask?.cancel()
                self.pcReloadTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard !Task.isCancelled, let self else { return }
                    await self.readActivePatchFromHardware()
                }
            default:
                break
            }
        }
    }

    // MARK: - Live Hardware Sync (Editor <-> JUNO-Di)

    public func syncActiveStateFromHardware(alsoScanUserNamesIfNeeded: Bool = false) async {
        guard midi.isConnected else {
            statusBanner = "JUNO-Di not detected — ensure USB Driver is set to GENERIC"
            return
        }

        _ = await midi.performIdentityHandshake()

        if let setupBytes = await midi.requestData(address: .setup, byteCount: 52, timeoutSeconds: 0.6) {
            self.setup = JunoSetupState(rawBytes: setupBytes)
            self.observedBankMSB = setup.patchBankMSB
            self.observedBankLSB = setup.patchBankLSB
            self.currentProgramIndex = Int(setup.patchProgram)
            if let matched = JunoCatalogs.patchBanks.first(where: { $0.msb == setup.patchBankMSB && $0.lsb == setup.patchBankLSB }) {
                self.currentBankID = matched.id
            }
        }

        await readActivePatchFromHardware()

        if alsoScanUserNamesIfNeeded && !userSlots.contains(where: { $0.isLoadedFromHardware }) {
            scanUserBankHeaders()
        }
    }

    /// Reads all 9 sub-blocks of the currently active Temporary Patch from the JUNO-Di.
    public func readActivePatchFromHardware() async {
        guard midi.isConnected else { return }
        isSyncingPatch = true
        defer { isSyncingPatch = false }

        let base = activeTemporaryPatchBaseAddress
        statusBanner = "Reading active patch from JUNO-Di…"

        if let loaded = await readFullPatch(atBase: base) {
            self.activePatch = loaded
            self.hasUnsavedEdits = false
            let cat = JunoCatalogs.category(for: loaded.common.categoryID)
            statusBanner = "Synced '\(loaded.common.name)' [\(cat.code)] from JUNO-Di"
        } else {
            statusBanner = "Timed out reading patch blocks from JUNO-Di"
        }
    }

    /// Reads all 9 sub-blocks of a Patch at any base address (`1F 00 00 00` or `30 xx 00 00`).
    public func readFullPatch(atBase base: RolandAddress) async -> JunoPatch? {
        var patch = JunoPatch()
        var succeededBlocks = 0

        for block in PatchSubBlock.allCases {
            let addr = block.address(fromPatchBase: base)
            if let bytes = await midi.requestData(address: addr, byteCount: block.byteCount, timeoutSeconds: 0.65) {
                patch.applyBlockBytes(bytes, to: block)
                succeededBlocks += 1
            } else if block == .common {
                return nil
            }
        }
        return succeededBlocks > 0 ? patch : nil
    }

    /// Pushes all 9 blocks of `patch` into the JUNO-Di's active Temporary Patch memory (`1F 00 00 00`) for immediate auditioning.
    public func pushPatchToTemporaryMemory(_ patch: JunoPatch, statusMessage: String? = nil) async {
        self.activePatch = patch
        self.hasUnsavedEdits = true
        guard midi.isConnected else {
            statusBanner = "Loaded '\(patch.common.name)' offline (connect JUNO-Di to audition)"
            return
        }

        let packets = patch.makeAllDT1Packets(deviceID: midi.deviceID, baseAddress: activeTemporaryPatchBaseAddress)
        statusBanner = "Sending '\(patch.common.name)' to JUNO-Di temporary memory…"
        await midi.sendBulkDT1Packets(packets, intervalMs: 22)
        statusBanner = statusMessage ?? "Auditioning '\(patch.common.name)' on JUNO-Di"
    }

    /// Switches the JUNO-Di between `PATCH` mode (`0`) and `PERFORM` mode (`1`).
    public func setHardwareSoundMode(_ mode: Int) async {
        let clamped = max(0, min(4, mode))
        setup.soundMode = clamped
        guard midi.isConnected else { return }
        let dt1 = JunoSysEx.makeDT1(deviceID: midi.deviceID, address: .setup, data: [UInt8(clamped)])
        midi.sendSysEx(dt1, label: "Set Sound Mode \(setup.soundModeName)")
        try? await Task.sleep(nanoseconds: 180_000_000)
        await readActivePatchFromHardware()
    }

    // MARK: - Real-Time Parameter Mutation

    /// Mutates `activePatch` and transmits the exact minimal `DT1` slice to the JUNO-Di in real time.
    public func applyEdit(_ mutate: (inout JunoPatch) -> PatchWriteSlice) {
        let slice = mutate(&activePatch)
        hasUnsavedEdits = true
        guard midi.isConnected else { return }
        let addr = slice.absoluteAddress(patchBase: activeTemporaryPatchBaseAddress)
        midi.sendParameterDT1(address: addr, data: slice.bytes)
    }

    public func setCommonByte(offset: Int, value: Int, min minVal: Int = 0, max maxVal: Int = 127) {
        let clamped = UInt8(Swift.max(minVal, Swift.min(maxVal, value)) & 0x7F)
        applyEdit { patch in
            patch.common.rawBytes[offset] = clamped
            return PatchWriteSlice(subBlock: .common, byteOffset: offset, bytes: [clamped])
        }
    }

    public func setPatchName(_ newName: String) {
        applyEdit { patch in
            patch.common.name = newName
            return PatchWriteSlice(subBlock: .common, byteOffset: 0x00, bytes: patch.common.paddedNameBytes)
        }
    }

    public func setTMTByte(offset: Int, value: Int, min minVal: Int = 0, max maxVal: Int = 127) {
        let clamped = UInt8(Swift.max(minVal, Swift.min(maxVal, value)) & 0x7F)
        applyEdit { patch in
            patch.tmt.rawBytes[offset] = clamped
            return PatchWriteSlice(subBlock: .tmt, byteOffset: offset, bytes: [clamped])
        }
    }

    public func setToneByte(tone: Int, offset: Int, value: Int, min minVal: Int = 0, max maxVal: Int = 127) {
        let t = Swift.max(0, Swift.min(3, tone))
        let clamped = UInt8(Swift.max(minVal, Swift.min(maxVal, value)) & 0x7F)
        applyEdit { patch in
            patch.tones[t].setByte(toneIndex: t, offset: offset, value: clamped)
        }
    }

    public func setToneNibble2(tone: Int, offset: Int, value: Int, max maxVal: Int = 149) {
        let t = Swift.max(0, Swift.min(3, tone))
        let clamped = Swift.max(0, Swift.min(maxVal, value))
        applyEdit { patch in
            patch.tones[t].setNibble2(toneIndex: t, offset: offset, value: clamped)
        }
    }

    public func setToneNibble4(tone: Int, offset: Int, value: Int, max maxVal: Int = 16384) {
        let t = Swift.max(0, Swift.min(3, tone))
        let clamped = Swift.max(0, Swift.min(maxVal, value))
        applyEdit { patch in
            patch.tones[t].setNibble4(toneIndex: t, offset: offset, value: clamped)
        }
    }

    // MARK: - Tone & Patch Utilities (Copy / Paste / Initialize)

    public func copyTone(_ index: Int) {
        let t = max(0, min(3, index))
        copiedTone = activePatch.tones[t]
        statusBanner = "Copied Tone \(t + 1)"
    }

    public func pasteTone(to index: Int) async {
        guard let copiedTone else { return }
        let t = max(0, min(3, index))
        activePatch.tones[t] = copiedTone
        hasUnsavedEdits = true
        if midi.isConnected {
            let addr = PatchSubBlock.tone(t).address(fromPatchBase: activeTemporaryPatchBaseAddress)
            let packets = JunoSysEx.makeChunkedDT1(deviceID: midi.deviceID, address: addr, data: copiedTone.rawBytes)
            await midi.sendBulkDT1Packets(packets, intervalMs: 22)
        }
        statusBanner = "Pasted into Tone \(t + 1)"
    }

    public func initializeActivePatch() async {
        let fresh = JunoPatch()
        await pushPatchToTemporaryMemory(fresh, statusMessage: "Initialized INIT PATCH in temporary memory")
    }

    // MARK: - Librarian: Bank Selection, User Bank Scan, Write, Backup & Restore

    public func selectPatchOnHardware(bank: JunoCatalogs.PatchBankDescriptor, programIndex: Int) async {
        let clampedPC = UInt8(max(0, min(bank.patchCount - 1, programIndex)))
        currentBankID = bank.id
        currentProgramIndex = Int(clampedPC)

        guard midi.isConnected else { return }

        if setup.soundMode != 0 {
            await setHardwareSoundMode(0)
        }

        let ch: UInt8 = 0
        midi.selectBankAndProgram(channel: ch, bankMSB: bank.msb, bankLSB: bank.lsb, program: clampedPC)
        try? await Task.sleep(nanoseconds: 140_000_000)
        await readActivePatchFromHardware()
    }

    /// Fast scan of all 128 User Patch names & categories (`30 00 00 00` ... `30 7F 00 00`).
    public func scanUserBankHeaders() {
        guard midi.isConnected else {
            statusBanner = "Connect JUNO-Di to scan User Bank"
            return
        }
        bankScanTask?.cancel()
        bankScanTask = Task { @MainActor [weak self] in
            guard let self else { return }
            self.isScanningUserBank = true
            self.bankScanProgress = 0
            self.statusBanner = "Scanning 128 User Patches from JUNO-Di…"

            var loadedCount = 0
            for slot in 0..<128 {
                if Task.isCancelled { break }
                let addr = RolandAddress.userPatch(slotIndex: slot)
                // Request first 16 bytes of Patch Common (Name 0..11, Category 12, Reserve 13, Level 14, Pan 15)
                if let header = await self.midi.requestData(address: addr, byteCount: 16, timeoutSeconds: 0.35),
                   header.count >= 15 {
                    let chars = header[0..<12].map { b -> Character in
                        Character(UnicodeScalar((b >= 32 && b <= 125) ? b : 32))
                    }
                    let name = String(chars).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
                    let cat = Int(header[12])
                    let lvl = Int(header[14])
                    self.userSlots[slot].name = name.isEmpty ? "(Unnamed)" : name
                    self.userSlots[slot].categoryID = cat
                    self.userSlots[slot].level = lvl
                    self.userSlots[slot].isLoadedFromHardware = true
                    loadedCount += 1
                }
                self.bankScanProgress = Double(slot + 1) / 128.0
            }

            self.isScanningUserBank = false
            if !Task.isCancelled {
                self.statusBanner = "Loaded \(loadedCount)/128 User Patches from JUNO-Di"
            }
        }
    }

    public func cancelBankScan() {
        bankScanTask?.cancel()
        isScanningUserBank = false
        statusBanner = "User Bank scan cancelled"
    }

    /// Writes `patch` permanently into User Patch slot `0...127` (`30 xx 00 00`) on the JUNO-Di and verifies readback.
    public func writePatchToUserSlot(_ patch: JunoPatch, slotIndex: Int) async -> Bool {
        let clampedSlot = max(0, min(127, slotIndex))
        let userBase = RolandAddress.userPatch(slotIndex: clampedSlot)

        guard midi.isConnected else {
            statusBanner = "Cannot write to User \(String(format: "%03d", clampedSlot + 1)) — JUNO-Di is offline"
            return false
        }

        statusBanner = "Writing '\(patch.common.name)' to User \(String(format: "%03d", clampedSlot + 1))…"
        let packets = patch.makeAllDT1Packets(deviceID: midi.deviceID, baseAddress: userBase)
        await midi.sendBulkDT1Packets(packets, intervalMs: 25)

        // Also select that User slot & sync temporary patch
        try? await Task.sleep(nanoseconds: 100_000_000)
        if let verifyHeader = await midi.requestData(address: userBase, byteCount: 16, timeoutSeconds: 0.5),
           verifyHeader.count >= 15 {
            let chars = verifyHeader[0..<12].map { Character(UnicodeScalar(($0 >= 32 && $0 <= 125) ? $0 : 32)) }
            let confirmedName = String(chars).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
            userSlots[clampedSlot] = UserPatchSlot(
                id: clampedSlot,
                name: confirmedName.isEmpty ? patch.common.name : confirmedName,
                categoryID: Int(verifyHeader[12]),
                level: Int(verifyHeader[14]),
                isLoadedFromHardware: true,
                fullPatch: patch
            )
            currentBankID = "USER"
            currentProgramIndex = clampedSlot
            midi.selectBankAndProgram(channel: 0, bankMSB: 87, bankLSB: 0, program: UInt8(clampedSlot))
            hasUnsavedEdits = false
            statusBanner = "Saved '\(patch.common.name)' to \(userSlots[clampedSlot].displayNumber)!"
            return true
        } else {
            statusBanner = "Write sent to U\(String(format: "%03d", clampedSlot + 1)), but readback verification timed out"
            return false
        }
    }

    /// Reads all 9 blocks of all 128 User Patches from the JUNO-Di for a complete User Bank backup.
    public func readFullUserBankFromHardware() async -> [JunoPatch]? {
        guard midi.isConnected else { return nil }
        isScanningUserBank = true
        bankScanProgress = 0
        defer { isScanningUserBank = false }

        var allPatches: [JunoPatch] = []
        allPatches.reserveCapacity(128)

        for slot in 0..<128 {
            if Task.isCancelled { return nil }
            statusBanner = "Backing up User Patch \(String(format: "%03d", slot + 1)) / 128…"
            let base = RolandAddress.userPatch(slotIndex: slot)
            if let full = await readFullPatch(atBase: base) {
                allPatches.append(full)
                userSlots[slot] = UserPatchSlot(
                    id: slot,
                    name: full.common.name,
                    categoryID: full.common.categoryID,
                    level: full.common.level,
                    isLoadedFromHardware: true,
                    fullPatch: full
                )
            } else {
                allPatches.append(userSlots[slot].fullPatch ?? JunoPatch())
            }
            bankScanProgress = Double(slot + 1) / 128.0
        }

        statusBanner = "Completed full 128-patch User Bank read from JUNO-Di"
        return allPatches
    }

    // MARK: - Local Mac Library Persistence

    public func saveActivePatchToLocalLibrary(notes: String = "") {
        let entry = SavedLibraryPatch(notes: notes, patch: activePatch)
        localLibrary.insert(entry, at: 0)
        persistLocalLibrary()
        statusBanner = "Saved '\(activePatch.common.name)' to Mac Library"
    }

    public func deleteFromLocalLibrary(_ id: UUID) {
        localLibrary.removeAll { $0.id == id }
        persistLocalLibrary()
    }

    private func loadLocalLibraryFromDisk() {
        guard let data = try? Data(contentsOf: libraryFileURL),
              let decoded = try? JSONDecoder().decode([SavedLibraryPatch].self, from: data) else {
            return
        }
        self.localLibrary = decoded
    }

    private func persistLocalLibrary() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(localLibrary) {
            try? data.write(to: libraryFileURL, options: .atomic)
        }
    }

    // MARK: - Filtered User Slots for Librarian

    public var filteredUserSlots: [UserPatchSlot] {
        userSlots.filter { slot in
            if let catFilter = selectedCategoryFilter, slot.categoryID != catFilter {
                return false
            }
            if !librarianSearchText.isEmpty {
                let q = librarianSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !q.isEmpty {
                    let matchName = slot.name.localizedCaseInsensitiveContains(q)
                    let matchNum = slot.displayNumber.localizedCaseInsensitiveContains(q)
                    let matchCat = slot.category.name.localizedCaseInsensitiveContains(q)
                        || slot.category.code.localizedCaseInsensitiveContains(q)
                    return matchName || matchNum || matchCat
                }
            }
            return true
        }
    }

    // MARK: - Built-in Audition Trigger

    public func triggerAuditionChord(_ notes: [UInt8], hold: Bool = false) {
        stopAuditionNotes()
        for n in notes {
            midi.sendNoteOn(channel: 0, note: n, velocity: 102)
            heldAuditionNotes.insert(n)
        }
        if !hold {
            let notesCopy = notes
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 850_000_000)
                guard let self else { return }
                for n in notesCopy where self.heldAuditionNotes.contains(n) {
                    self.midi.sendNoteOff(channel: 0, note: n)
                    self.heldAuditionNotes.remove(n)
                }
            }
        }
    }

    public func stopAuditionNotes() {
        for n in heldAuditionNotes {
            midi.sendNoteOff(channel: 0, note: n)
        }
        heldAuditionNotes.removeAll()
        midi.sendAllNotesOff(channel: 0)
    }
}
