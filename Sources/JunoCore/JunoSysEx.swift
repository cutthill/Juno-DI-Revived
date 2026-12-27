import Foundation

/// 4-byte 7-bit Roland parameter address (`aa bb cc dd`, each byte 0x00...0x7F).
public struct RolandAddress: Equatable, Hashable, Codable, Sendable, CustomStringConvertible {
    public let b0: UInt8
    public let b1: UInt8
    public let b2: UInt8
    public let b3: UInt8

    public init(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8, _ b3: UInt8) {
        self.b0 = b0 & 0x7F
        self.b1 = b1 & 0x7F
        self.b2 = b2 & 0x7F
        self.b3 = b3 & 0x7F
    }

    public init(bytes: [UInt8]) {
        precondition(bytes.count >= 4, "RolandAddress requires 4 bytes")
        self.init(bytes[0], bytes[1], bytes[2], bytes[3])
    }

    /// 28-bit linear address computed from four 7-bit MIDI bytes.
    public var linearValue: Int {
        (Int(b0) << 21) | (Int(b1) << 14) | (Int(b2) << 7) | Int(b3)
    }

    public init(linearValue: Int) {
        let clamped = max(0, linearValue)
        self.b0 = UInt8((clamped >> 21) & 0x7F)
        self.b1 = UInt8((clamped >> 14) & 0x7F)
        self.b2 = UInt8((clamped >> 7) & 0x7F)
        self.b3 = UInt8(clamped & 0x7F)
    }

    public var bytes: [UInt8] {
        [b0, b1, b2, b3]
    }

    /// Advances the address by a linear byte offset using 7-bit Roland address arithmetic.
    public func addingByteOffset(_ delta: Int) -> RolandAddress {
        RolandAddress(linearValue: self.linearValue + delta)
    }

    /// Adds a 3-byte sub-block offset (e.g. `00 20 00` for Tone 1) to a base block address.
    public func addingSubBlock(_ o1: UInt8, _ o2: UInt8, _ o3: UInt8) -> RolandAddress {
        let offsetLinear = (Int(o1 & 0x7F) << 14) | (Int(o2 & 0x7F) << 7) | Int(o3 & 0x7F)
        return RolandAddress(linearValue: self.linearValue + offsetLinear)
    }

    public var description: String {
        String(format: "%02X %02X %02X %02X", b0, b1, b2, b3)
    }

    // MARK: - Official JUNO-Di Base Addresses (MIDI Implementation p. 10)

    /// Setup area (`01 00 00 00`, size `00 00 00 34` = 52 bytes)
    public static let setup = RolandAddress(0x01, 0x00, 0x00, 0x00)

    /// System Common (`02 00 00 00`, size `00 00 00 1E` = 30 bytes)
    public static let systemCommon = RolandAddress(0x02, 0x00, 0x00, 0x00)

    /// System Controller (`02 00 40 00`, size `00 00 00 4E` = 78 bytes)
    public static let systemController = RolandAddress(0x02, 0x00, 0x40, 0x00)

    /// Temporary Performance (`10 00 00 00`)
    public static let temporaryPerformance = RolandAddress(0x10, 0x00, 0x00, 0x00)

    /// Temporary Patch in Patch Mode Part 1 (`1F 00 00 00`)
    public static let temporaryPatchModePart1 = RolandAddress(0x1F, 0x00, 0x00, 0x00)

    /// Temporary Patch in Patch Mode Part 2 (`1F 20 00 00`)
    public static let temporaryPatchModePart2 = RolandAddress(0x1F, 0x20, 0x00, 0x00)

    /// Temporary Patch in Performance Mode Part 1...16 (`partIndex` 0...15 -> `11 00 00 00` ... `14 60 00 00`)
    public static func temporaryPerformancePatch(partIndex: Int) -> RolandAddress {
        let clamped = max(0, min(15, partIndex))
        let msb = UInt8(0x11 + (clamped / 4))
        let upperMid = UInt8((clamped % 4) * 0x20)
        return RolandAddress(msb, upperMid, 0x00, 0x00)
    }

    /// User Patch 001...128 (`slotIndex` 0...127 -> `30 00 00 00` ... `30 7F 00 00`)
    public static func userPatch(slotIndex: Int) -> RolandAddress {
        let clamped = max(0, min(127, slotIndex))
        return RolandAddress(0x30, UInt8(clamped), 0x00, 0x00)
    }

    /// User Performance 01...64 (`slotIndex` 0...63 -> `20 00 00 00` ... `20 3F 00 00`)
    public static func userPerformance(slotIndex: Int) -> RolandAddress {
        let clamped = max(0, min(63, slotIndex))
        return RolandAddress(0x20, UInt8(clamped), 0x00, 0x00)
    }
}

/// Roland JUNO-Di SysEx utilities (`Model ID = 00H 00H 3AH`).
public enum JunoSysEx {
    public static let rolandManufacturerID: UInt8 = 0x41
    public static let modelID: [UInt8] = [0x00, 0x00, 0x3A]
    public static let commandRQ1: UInt8 = 0x11
    public static let commandDT1: UInt8 = 0x12
    public static let defaultDeviceID: UInt8 = 0x10 // Device ID 17
    public static let maxDT1PayloadBytes: Int = 256

    // MARK: - 7-bit Size Encoding

    public static func encodeSize(_ byteCount: Int) -> [UInt8] {
        let c = max(0, byteCount)
        return [
            UInt8((c >> 21) & 0x7F),
            UInt8((c >> 14) & 0x7F),
            UInt8((c >> 7) & 0x7F),
            UInt8(c & 0x7F)
        ]
    }

    public static func decodeSize(_ bytes: [UInt8]) -> Int {
        guard bytes.count >= 4 else { return 0 }
        return (Int(bytes[0] & 0x7F) << 21)
            | (Int(bytes[1] & 0x7F) << 14)
            | (Int(bytes[2] & 0x7F) << 7)
            | Int(bytes[3] & 0x7F)
    }

    // MARK: - Roland Checksum (MIDI Implementation p. 24)

    public static func checksum<S: Sequence>(_ bytes: S) -> UInt8 where S.Element == UInt8 {
        var sum = 0
        for b in bytes {
            sum = (sum + Int(b & 0x7F)) & 0x7F
        }
        return UInt8((128 - sum) & 0x7F)
    }

    // MARK: - 4-bit Nibbled (`#`) Parameter Encoding (MIDI Implementation p. 10 & p. 23)

    public static func encodeNibble2(_ value: Int) -> [UInt8] {
        let v = max(0, min(0xFF, value))
        return [
            UInt8((v >> 4) & 0x0F),
            UInt8(v & 0x0F)
        ]
    }

    public static func decodeNibble2(_ b0: UInt8, _ b1: UInt8) -> Int {
        (Int(b0 & 0x0F) << 4) | Int(b1 & 0x0F)
    }

    public static func encodeNibble4(_ value: Int) -> [UInt8] {
        let v = max(0, min(0xFFFF, value))
        return [
            UInt8((v >> 12) & 0x0F),
            UInt8((v >> 8) & 0x0F),
            UInt8((v >> 4) & 0x0F),
            UInt8(v & 0x0F)
        ]
    }

    public static func decodeNibble4(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8, _ b3: UInt8) -> Int {
        (Int(b0 & 0x0F) << 12)
            | (Int(b1 & 0x0F) << 8)
            | (Int(b2 & 0x0F) << 4)
            | Int(b3 & 0x0F)
    }

    /// Encodes a signed MFX/Chorus/Reverb parameter (-20000...+20000 -> 12768...52768, zero = 32768).
    public static func encodeSignedEffectParam(_ value: Int) -> [UInt8] {
        let clamped = max(-20000, min(20000, value))
        return encodeNibble4(clamped + 32768)
    }

    public static func decodeSignedEffectParam(_ b0: UInt8, _ b1: UInt8, _ b2: UInt8, _ b3: UInt8) -> Int {
        decodeNibble4(b0, b1, b2, b3) - 32768
    }

    // MARK: - Message Builders

    /// Universal Non-Realtime Identity Request (`F0 7E dev 06 01 F7`).
    public static func makeIdentityRequest(deviceID: UInt8 = 0x7F) -> [UInt8] {
        [0xF0, 0x7E, deviceID & 0x7F, 0x06, 0x01, 0xF7]
    }

    /// Data Request 1 (`RQ1`, command `0x11`).
    public static func makeRQ1(
        deviceID: UInt8 = defaultDeviceID,
        address: RolandAddress,
        byteCount: Int
    ) -> [UInt8] {
        let payload = address.bytes + encodeSize(byteCount)
        let sum = checksum(payload)
        return [0xF0, rolandManufacturerID, deviceID & 0x7F]
            + modelID
            + [commandRQ1]
            + payload
            + [sum, 0xF7]
    }

    /// Data Set 1 (`DT1`, command `0x12`) for a single packet payload.
    public static func makeDT1(
        deviceID: UInt8 = defaultDeviceID,
        address: RolandAddress,
        data: [UInt8]
    ) -> [UInt8] {
        let sanitized = data.map { $0 & 0x7F }
        let payload = address.bytes + sanitized
        let sum = checksum(payload)
        return [0xF0, rolandManufacturerID, deviceID & 0x7F]
            + modelID
            + [commandDT1]
            + payload
            + [sum, 0xF7]
    }

    /// Splits payloads > 256 bytes into multiple `DT1` packets with advancing 7-bit addresses (MIDI Implementation p. 7).
    public static func makeChunkedDT1(
        deviceID: UInt8 = defaultDeviceID,
        address: RolandAddress,
        data: [UInt8],
        maxChunkSize: Int = maxDT1PayloadBytes
    ) -> [[UInt8]] {
        guard !data.isEmpty else { return [] }
        let step = max(1, min(maxDT1PayloadBytes, maxChunkSize))
        if data.count <= step {
            return [makeDT1(deviceID: deviceID, address: address, data: data)]
        }
        var packets: [[UInt8]] = []
        var offset = 0
        while offset < data.count {
            let end = min(offset + step, data.count)
            let chunk = Array(data[offset..<end])
            let chunkAddr = address.addingByteOffset(offset)
            packets.append(makeDT1(deviceID: deviceID, address: chunkAddr, data: chunk))
            offset = end
        }
        return packets
    }

    // MARK: - Message Parsing

    public enum ParsedMessage: Equatable, Sendable {
        case identityReply(deviceID: UInt8, familyCode: [UInt8], familyNumber: [UInt8], softwareRevision: [UInt8])
        case dt1(deviceID: UInt8, address: RolandAddress, data: [UInt8], checksumValid: Bool)
        case rq1(deviceID: UInt8, address: RolandAddress, size: Int, checksumValid: Bool)
        case unknown([UInt8])
    }

    public static func parse(_ message: [UInt8]) -> ParsedMessage {
        guard message.count >= 6, message.first == 0xF0, message.last == 0xF7 else {
            return .unknown(message)
        }

        // Universal Identity Reply: F0 7E dev 06 02 41 3A 02 00 00 rev0 rev1 rev2 rev3 F7
        if message.count >= 15,
           message[1] == 0x7E,
           message[3] == 0x06,
           message[4] == 0x02,
           message[5] == rolandManufacturerID {
            let dev = message[2]
            let family = Array(message[6...7])
            let familyNum = Array(message[8...9])
            let rev = Array(message[10...13])
            return .identityReply(
                deviceID: dev,
                familyCode: family,
                familyNumber: familyNum,
                softwareRevision: rev
            )
        }

        // Roland JUNO-Di Exclusive: F0 41 dev 00 00 3A cmd [addr 4B] [data/size...] sum F7
        if message.count >= 13,
           message[1] == rolandManufacturerID,
           Array(message[3...5]) == modelID {
            let dev = message[2]
            let cmd = message[6]
            let addr = RolandAddress(message[7], message[8], message[9], message[10])
            let sumByte = message[message.count - 2]
            let bodySlice = message[7..<(message.count - 2)]
            let expectedSum = checksum(bodySlice)
            let valid = (sumByte == expectedSum)

            if cmd == commandDT1 {
                let data = Array(message[11..<(message.count - 2)])
                return .dt1(deviceID: dev, address: addr, data: data, checksumValid: valid)
            } else if cmd == commandRQ1, message.count == 17 {
                let sizeBytes = Array(message[11..<15])
                return .rq1(deviceID: dev, address: addr, size: decodeSize(sizeBytes), checksumValid: valid)
            }
        }

        return .unknown(message)
    }

    /// Extracts individual `F0 ... F7` SysEx messages from a `.syx` binary file.
    public static func splitSysExFile(_ rawBytes: Data) -> [[UInt8]] {
        var result: [[UInt8]] = []
        var current: [UInt8] = []
        var inside = false

        for b in rawBytes {
            if b >= 0xF8 {
                continue
            }
            if b == 0xF0 {
                inside = true
                current = [0xF0]
            } else if inside {
                if b == 0xF7 {
                    current.append(0xF7)
                    result.append(current)
                    current = []
                    inside = false
                } else if b < 0x80 {
                    current.append(b)
                } else {
                    inside = false
                    current = []
                }
            }
        }
        return result
    }

    public static func hexString(_ bytes: [UInt8], maxBytes: Int = 48) -> String {
        if bytes.count <= maxBytes {
            return bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
        }
        let prefix = bytes.prefix(maxBytes).map { String(format: "%02X", $0) }.joined(separator: " ")
        return "\(prefix) … (\(bytes.count)B)"
    }
}
