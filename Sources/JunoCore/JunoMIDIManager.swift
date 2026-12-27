import CoreMIDI
import Foundation

/// Short incoming channel voice event observed from the JUNO-Di front panel or keyboard.
public enum JunoChannelEvent: Equatable, Sendable {
    case controlChange(channel: UInt8, controller: UInt8, value: UInt8)
    case programChange(channel: UInt8, program: UInt8)
    case noteOn(channel: UInt8, note: UInt8, velocity: UInt8)
    case noteOff(channel: UInt8, note: UInt8)
}

/// Information about a CoreMIDI source/destination pair.
public struct MIDIPortEndpoint: Identifiable, Equatable, Hashable, Sendable {
    public let id: MIDIUniqueID
    public let endpointRef: MIDIEndpointRef
    public let name: String

    public init(id: MIDIUniqueID, endpointRef: MIDIEndpointRef, name: String) {
        self.id = id
        self.endpointRef = endpointRef
        self.name = name
    }
}

/// Log entry for the built-in MIDI / SysEx Monitor drawer.
public struct MIDILogEntry: Identifiable, Equatable, Sendable {
    public enum Direction: String, Sendable {
        case tx = "TX"
        case rx = "RX"
        case info = "INFO"
    }

    public let id = UUID()
    public let timestamp: Date
    public let direction: Direction
    public let summary: String
    public let hex: String

    public init(timestamp: Date = Date(), direction: Direction, summary: String, hex: String = "") {
        self.timestamp = timestamp
        self.direction = direction
        self.summary = summary
        self.hex = hex
    }
}

/// Native macOS CoreMIDI transport for the Roland JUNO-Di (`Roland JUNO Series`).
@MainActor
public final class JunoMIDIManager: ObservableObject {
    @Published public private(set) var sources: [MIDIPortEndpoint] = []
    @Published public private(set) var destinations: [MIDIPortEndpoint] = []
    @Published public var selectedSourceID: MIDIUniqueID? {
        didSet {
            if oldValue != selectedSourceID {
                reconnectSelectedSource()
            }
        }
    }
    @Published public var selectedDestinationID: MIDIUniqueID?

    @Published public private(set) var isConnected: Bool = false
    @Published public private(set) var connectedDeviceName: String = "Not Connected"
    @Published public var deviceID: UInt8 = JunoSysEx.defaultDeviceID
    @Published public private(set) var firmwareVersion: String = "—"
    @Published public private(set) var midiLogs: [MIDILogEntry] = []

    /// Callbacks for parsed SysEx DT1 updates and front-panel channel events.
    public var onDT1Received: ((RolandAddress, [UInt8]) -> Void)?
    public var onChannelEvent: ((JunoChannelEvent) -> Void)?
    public var onHardwareConnected: (() -> Void)?

    private var client: MIDIClientRef = 0
    private var inputPort: MIDIPortRef = 0
    private var outputPort: MIDIPortRef = 0
    private var connectedSourceRef: MIDIEndpointRef = 0

    // Background parser state protected by a serial queue
    private nonisolated let parserQueue = DispatchQueue(label: "com.junodieditor.midiparser")
    private nonisolated let streamParser = MIDIStreamParser()

    // Pending async RQ1 -> DT1 waiters
    private struct PendingWaiter {
        let id: UUID
        let expectedStartLinear: Int
        let expectedEndLinear: Int
        var collected: [UInt8]
        var receivedMask: [Bool]
        let continuation: CheckedContinuation<[UInt8]?, Never>
    }
    private var pendingWaiters: [PendingWaiter] = []

    // Parameter write coalescer so rapid 120Hz SwiftUI slider drags send clean real-time DT1 packets
    private var pendingParameterWrites: [RolandAddress: [UInt8]] = [:]
    private var throttleTask: Task<Void, Never>?

    public init(autoStart: Bool = true) {
        if autoStart {
            start()
        }
    }

    public func start() {
        guard client == 0 else { return }

        let clientStatus = MIDIClientCreateWithBlock("JunoDiEditorClient" as CFString, &client) { [weak self] notificationPtr in
            let msgID = notificationPtr.pointee.messageID
            if msgID == .msgSetupChanged || msgID == .msgObjectAdded || msgID == .msgObjectRemoved {
                Task { @MainActor [weak self] in
                    self?.refreshEndpoints(autoSelectJuno: true)
                }
            }
        }

        guard clientStatus == noErr else {
            appendLog(.info, summary: "CoreMIDI client creation failed (\(clientStatus))")
            return
        }

        let outStatus = MIDIOutputPortCreate(client, "JunoDiOut" as CFString, &outputPort)
        if outStatus != noErr {
            appendLog(.info, summary: "CoreMIDI output port error (\(outStatus))")
        }

        let inStatus = MIDIInputPortCreateWithBlock(client, "JunoDiIn" as CFString, &inputPort) { [weak self] packetListPtr, _ in
            guard let self else { return }
            let rawChunks = Self.extractPacketBytes(packetListPtr)
            self.parserQueue.async {
                self.consumeRawBytes(rawChunks)
            }
        }
        if inStatus != noErr {
            appendLog(.info, summary: "CoreMIDI input port error (\(inStatus))")
        }

        refreshEndpoints(autoSelectJuno: true)
    }

    // MARK: - Endpoint Discovery & Hot-Plug

    public func refreshEndpoints(autoSelectJuno: Bool = true) {
        var newSources: [MIDIPortEndpoint] = []
        let srcCount = MIDIGetNumberOfSources()
        for i in 0..<srcCount {
            let ref = MIDIGetSource(i)
            let name = Self.endpointName(ref)
            let uid = Self.uniqueID(ref, fallback: Int32(1000 + i))
            newSources.append(MIDIPortEndpoint(id: uid, endpointRef: ref, name: name))
        }

        var newDests: [MIDIPortEndpoint] = []
        let dstCount = MIDIGetNumberOfDestinations()
        for i in 0..<dstCount {
            let ref = MIDIGetDestination(i)
            let name = Self.endpointName(ref)
            let uid = Self.uniqueID(ref, fallback: Int32(2000 + i))
            newDests.append(MIDIPortEndpoint(id: uid, endpointRef: ref, name: name))
        }

        sources = newSources
        destinations = newDests

        let wasConnected = isConnected

        if autoSelectJuno {
            if selectedSourceID == nil || !newSources.contains(where: { $0.id == selectedSourceID }) {
                if let junoSrc = newSources.first(where: { Self.matchesJuno($0.name) }) {
                    selectedSourceID = junoSrc.id
                }
            }
            if selectedDestinationID == nil || !newDests.contains(where: { Self.matchesJuno($0.name) }) {
                if let junoDst = newDests.first(where: { Self.matchesJuno($0.name) }) {
                    selectedDestinationID = junoDst.id
                }
            } else if !newDests.contains(where: { $0.id == selectedDestinationID }) {
                selectedDestinationID = newDests.first(where: { Self.matchesJuno($0.name) })?.id
            }
        }

        reconnectSelectedSource()

        if let src = sources.first(where: { $0.id == selectedSourceID }),
           destinations.contains(where: { $0.id == selectedDestinationID }) {
            isConnected = true
            connectedDeviceName = src.name
            if !wasConnected {
                appendLog(.info, summary: "Connected to \(src.name)")
                Task { @MainActor in
                    _ = await self.performIdentityHandshake()
                    self.onHardwareConnected?()
                }
            }
        } else {
            isConnected = false
            connectedDeviceName = "Not Connected"
            firmwareVersion = "—"
        }
    }

    private func reconnectSelectedSource() {
        guard inputPort != 0 else { return }
        if connectedSourceRef != 0 {
            MIDIPortDisconnectSource(inputPort, connectedSourceRef)
            connectedSourceRef = 0
        }
        if let src = sources.first(where: { $0.id == selectedSourceID }) {
            MIDIPortConnectSource(inputPort, src.endpointRef, nil)
            connectedSourceRef = src.endpointRef
        }
    }

    private var activeDestinationRef: MIDIEndpointRef? {
        destinations.first(where: { $0.id == selectedDestinationID })?.endpointRef
    }

    // MARK: - Handshake & Async RQ1 Requests

    public func performIdentityHandshake() async -> Bool {
        guard activeDestinationRef != nil else { return false }
        let req = JunoSysEx.makeIdentityRequest(deviceID: 0x7F)
        sendSysEx(req, label: "Identity Request")
        try? await Task.sleep(nanoseconds: 250_000_000)
        return firmwareVersion != "—"
    }

    /// Sends an `RQ1` request and awaits the full `DT1` payload (including multi-packet >256B responses).
    public func requestData(
        address: RolandAddress,
        byteCount: Int,
        timeoutSeconds: TimeInterval = 0.75
    ) async -> [UInt8]? {
        guard activeDestinationRef != nil, byteCount > 0 else { return nil }

        let waiterID = UUID()
        let startLinear = address.linearValue
        let endLinear = startLinear + byteCount
        let rq1 = JunoSysEx.makeRQ1(deviceID: deviceID, address: address, byteCount: byteCount)

        return await withCheckedContinuation { (continuation: CheckedContinuation<[UInt8]?, Never>) in
            let waiter = PendingWaiter(
                id: waiterID,
                expectedStartLinear: startLinear,
                expectedEndLinear: endLinear,
                collected: Array(repeating: 0, count: byteCount),
                receivedMask: Array(repeating: false, count: byteCount),
                continuation: continuation
            )
            pendingWaiters.append(waiter)

            sendSysEx(rq1, label: "RQ1 @ \(address) (\(byteCount)B)")

            Task { @MainActor [weak self] in
                let nanos = UInt64(max(0.1, timeoutSeconds) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
                guard let self else { return }
                if let idx = self.pendingWaiters.firstIndex(where: { $0.id == waiterID }) {
                    let expired = self.pendingWaiters.remove(at: idx)
                    expired.continuation.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - Transmitting SysEx (Real-Time & Paced Bulk)

    public func sendSysEx(_ bytes: [UInt8], label: String = "SysEx") {
        guard let dst = activeDestinationRef, !bytes.isEmpty else { return }

        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bytes.count)
        buf.initialize(from: bytes, count: bytes.count)

        let reqPtr = UnsafeMutablePointer<MIDISysexSendRequest>.allocate(capacity: 1)
        reqPtr.initialize(to: MIDISysexSendRequest(
            destination: dst,
            data: UnsafePointer(buf),
            bytesToSend: UInt32(bytes.count),
            complete: false,
            reserved: (0, 0, 0),
            completionProc: { req in
                // Important: MIDISendSysex mutates `req.pointee.data`, so free the original base pointer stored in `completionRefCon`.
                if let basePtr = req.pointee.completionRefCon {
                    basePtr.deallocate()
                }
                req.deallocate()
            },
            completionRefCon: UnsafeMutableRawPointer(buf)
        ))

        appendLog(.tx, summary: label, hex: JunoSysEx.hexString(bytes))
        let err = MIDISendSysex(reqPtr)
        if err != noErr {
            appendLog(.info, summary: "MIDISendSysex error (\(err))")
        }
    }

    /// Sends a single parameter or small slice immediately with 16ms coalescing so continuous UI drags stay responsive.
    public func sendParameterDT1(address: RolandAddress, data: [UInt8]) {
        pendingParameterWrites[address] = data
        guard throttleTask == nil else { return }

        throttleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 14_000_000) // ~70 Hz max burst rate
            guard let self else { return }
            let batch = self.pendingParameterWrites
            self.pendingParameterWrites.removeAll()
            self.throttleTask = nil
            for (addr, bytes) in batch.sorted(by: { $0.key.linearValue < $1.key.linearValue }) {
                let dt1 = JunoSysEx.makeDT1(deviceID: self.deviceID, address: addr, data: bytes)
                self.sendSysEx(dt1, label: "DT1 @ \(addr)")
            }
        }
    }

    /// Sends multiple `DT1` packets spaced by 22 ms (Roland manual specifies ~20 ms between bulk packets).
    public func sendBulkDT1Packets(_ packets: [[UInt8]], intervalMs: UInt64 = 22) async {
        for (idx, pkt) in packets.enumerated() {
            sendSysEx(pkt, label: "Bulk DT1 [\(idx + 1)/\(packets.count)]")
            if idx + 1 < packets.count {
                try? await Task.sleep(nanoseconds: intervalMs * 1_000_000)
            }
        }
    }

    // MARK: - Channel Voice Messages (Bank Select, Program Change, Audition Notes)

    public func sendShortMessage(_ bytes: [UInt8]) {
        guard outputPort != 0, let dst = activeDestinationRef, !bytes.isEmpty else { return }
        var packetList = MIDIPacketList()
        let packet = MIDIPacketListInit(&packetList)
        _ = MIDIPacketListAdd(&packetList, MemoryLayout<MIDIPacketList>.size, packet, 0, bytes.count, bytes)
        MIDISend(outputPort, dst, &packetList)
    }

    /// Selects a Patch or Performance on the JUNO-Di via Bank Select MSB (CC#0), LSB (CC#32), and Program Change.
    public func selectBankAndProgram(channel: UInt8 = 0, bankMSB: UInt8, bankLSB: UInt8, program: UInt8) {
        let ch = channel & 0x0F
        sendShortMessage([0xB0 | ch, 0x00, bankMSB & 0x7F])
        sendShortMessage([0xB0 | ch, 0x20, bankLSB & 0x7F])
        sendShortMessage([0xC0 | ch, program & 0x7F])
        appendLog(
            .tx,
            summary: "Select Bank \(bankMSB):\(bankLSB) PC \(Int(program) + 1)",
            hex: String(format: "B%01X 00 %02X | B%01X 20 %02X | C%01X %02X", ch, bankMSB, ch, bankLSB, ch, program)
        )
    }

    public func sendNoteOn(channel: UInt8 = 0, note: UInt8, velocity: UInt8 = 100) {
        sendShortMessage([0x90 | (channel & 0x0F), note & 0x7F, max(1, velocity & 0x7F)])
    }

    public func sendNoteOff(channel: UInt8 = 0, note: UInt8) {
        sendShortMessage([0x80 | (channel & 0x0F), note & 0x7F, 0x00])
    }

    public func sendAllNotesOff(channel: UInt8 = 0) {
        let ch = channel & 0x0F
        sendShortMessage([0xB0 | ch, 123, 0x00])
        sendShortMessage([0xB0 | ch, 120, 0x00])
    }

    // MARK: - Incoming MIDI Stream Parser (Background Serial Queue)

    nonisolated private static func extractPacketBytes(_ packetListPtr: UnsafePointer<MIDIPacketList>) -> [[UInt8]] {
        let list = packetListPtr.pointee
        var result: [[UInt8]] = []
        result.reserveCapacity(Int(list.numPackets))
        var packet = list.packet
        for _ in 0..<list.numPackets {
            let count = Int(packet.length)
            if count > 0 {
                withUnsafePointer(to: &packet.data) { ptr in
                    ptr.withMemoryRebound(to: UInt8.self, capacity: count) { bytePtr in
                        result.append(Array(UnsafeBufferPointer(start: bytePtr, count: count)))
                    }
                }
            }
            packet = MIDIPacketNext(&packet).pointee
        }
        return result
    }

    nonisolated private func consumeRawBytes(_ chunks: [[UInt8]]) {
        let (completedSysEx, channelEvents) = streamParser.consume(chunks)
        if !completedSysEx.isEmpty || !channelEvents.isEmpty {
            Task { @MainActor [weak self] in
                self?.handleIncomingParsed(sysExMessages: completedSysEx, channelEvents: channelEvents)
            }
        }
    }

    private func handleIncomingParsed(sysExMessages: [[UInt8]], channelEvents: [JunoChannelEvent]) {
        for raw in sysExMessages {
            let parsed = JunoSysEx.parse(raw)
            switch parsed {
            case let .identityReply(dev, _, _, rev):
                self.deviceID = dev
                let revStr = rev.map { String(format: "%02X", $0) }.joined(separator: ".")
                self.firmwareVersion = revStr
                appendLog(.rx, summary: "Identity Reply (Dev \(Int(dev) + 1), FW \(revStr))", hex: JunoSysEx.hexString(raw))

            case let .dt1(_, addr, data, valid):
                appendLog(
                    .rx,
                    summary: "DT1 @ \(addr) (\(data.count)B\(valid ? "" : " BAD SUM"))",
                    hex: JunoSysEx.hexString(raw)
                )
                guard valid else { continue }

                // Satisfy any matching pending RQ1 waiter(s)
                let packetStart = addr.linearValue
                let packetEnd = packetStart + data.count
                var i = 0
                while i < pendingWaiters.count {
                    let wStart = pendingWaiters[i].expectedStartLinear
                    let wEnd = pendingWaiters[i].expectedEndLinear
                    let overlapStart = max(packetStart, wStart)
                    let overlapEnd = min(packetEnd, wEnd)
                    if overlapStart < overlapEnd {
                        for lin in overlapStart..<overlapEnd {
                            let dstIdx = lin - wStart
                            let srcIdx = lin - packetStart
                            pendingWaiters[i].collected[dstIdx] = data[srcIdx]
                            pendingWaiters[i].receivedMask[dstIdx] = true
                        }
                        if pendingWaiters[i].receivedMask.allSatisfy({ $0 }) {
                            let done = pendingWaiters.remove(at: i)
                            done.continuation.resume(returning: done.collected)
                            continue
                        }
                    }
                    i += 1
                }

                onDT1Received?(addr, data)

            default:
                appendLog(.rx, summary: "SysEx (\(raw.count)B)", hex: JunoSysEx.hexString(raw))
            }
        }

        for ev in channelEvents {
            onChannelEvent?(ev)
        }
    }

    public func clearLogs() {
        midiLogs.removeAll()
    }

    private func appendLog(_ direction: MIDILogEntry.Direction, summary: String, hex: String = "") {
        midiLogs.append(MIDILogEntry(direction: direction, summary: summary, hex: hex))
        if midiLogs.count > 250 {
            midiLogs.removeFirst(midiLogs.count - 250)
        }
    }

    // MARK: - CoreMIDI Property Helpers

    private static func matchesJuno(_ name: String) -> Bool {
        name.localizedCaseInsensitiveContains("JUNO") || name.localizedCaseInsensitiveContains("Roland JUNO")
    }

    private static func endpointName(_ obj: MIDIObjectRef) -> String {
        var str: Unmanaged<CFString>?
        if MIDIObjectGetStringProperty(obj, kMIDIPropertyDisplayName, &str) == noErr,
           let val = str?.takeRetainedValue() as String?, !val.isEmpty {
            return val
        }
        if MIDIObjectGetStringProperty(obj, kMIDIPropertyName, &str) == noErr,
           let val = str?.takeRetainedValue() as String?, !val.isEmpty {
            return val
        }
        return "MIDI Port"
    }

    private static func uniqueID(_ obj: MIDIObjectRef, fallback: Int32) -> MIDIUniqueID {
        var uid: MIDIUniqueID = 0
        if MIDIObjectGetIntegerProperty(obj, kMIDIPropertyUniqueID, &uid) == noErr {
            return uid
        }
        return fallback
    }
}

/// Serial-queue-owned MIDI 1.0 stream parser that reassembles SysEx across packets while filtering 0xF8...0xFF Real-Time bytes.
private final class MIDIStreamParser: @unchecked Sendable {
    private var inSysEx = false
    private var sysExBuffer: [UInt8] = []
    private var runningStatus: UInt8 = 0
    private var channelDataBuffer: [UInt8] = []

    func consume(_ chunks: [[UInt8]]) -> ([[UInt8]], [JunoChannelEvent]) {
        var completedSysEx: [[UInt8]] = []
        var channelEvents: [JunoChannelEvent] = []

        for chunk in chunks {
            for b in chunk {
                if b >= 0xF8 {
                    continue
                }
                if b == 0xF0 {
                    inSysEx = true
                    runningStatus = 0
                    sysExBuffer = [0xF0]
                    continue
                }
                if inSysEx {
                    if b == 0xF7 {
                        sysExBuffer.append(0xF7)
                        completedSysEx.append(sysExBuffer)
                        sysExBuffer = []
                        inSysEx = false
                    } else if b < 0x80 {
                        sysExBuffer.append(b)
                    } else {
                        inSysEx = false
                        sysExBuffer = []
                    }
                    continue
                }
                if b >= 0x80 {
                    if b < 0xF0 {
                        runningStatus = b
                        channelDataBuffer.removeAll(keepingCapacity: true)
                    } else {
                        runningStatus = 0
                        channelDataBuffer.removeAll(keepingCapacity: true)
                    }
                } else if runningStatus >= 0x80 {
                    channelDataBuffer.append(b)
                    let msgType = runningStatus & 0xF0
                    let ch = runningStatus & 0x0F
                    let needed = (msgType == 0xC0 || msgType == 0xD0) ? 1 : 2
                    if channelDataBuffer.count >= needed {
                        let d0 = channelDataBuffer[0]
                        let d1 = needed == 2 ? channelDataBuffer[1] : 0
                        channelDataBuffer.removeAll(keepingCapacity: true)

                        switch msgType {
                        case 0xB0:
                            channelEvents.append(.controlChange(channel: ch, controller: d0, value: d1))
                        case 0xC0:
                            channelEvents.append(.programChange(channel: ch, program: d0))
                        case 0x90:
                            if d1 == 0 {
                                channelEvents.append(.noteOff(channel: ch, note: d0))
                            } else {
                                channelEvents.append(.noteOn(channel: ch, note: d0, velocity: d1))
                            }
                        case 0x80:
                            channelEvents.append(.noteOff(channel: ch, note: d0))
                        default:
                            break
                        }
                    }
                }
            }
        }
        return (completedSysEx, channelEvents)
    }
}
