import XCTest
@testable import JunoCore

final class JunoCoreTests: XCTestCase {

    func testRolandManualPage24ChecksumExample() {
        // From JUNO-Di_MI.pdf p. 24:
        // F0 41 10 00 00 3A 12 10 00 04 00 02 6A F7
        let dt1 = JunoSysEx.makeDT1(
            deviceID: 0x10,
            address: RolandAddress(0x10, 0x00, 0x04, 0x00),
            data: [0x02]
        )
        let expected: [UInt8] = [0xF0, 0x41, 0x10, 0x00, 0x00, 0x3A, 0x12, 0x10, 0x00, 0x04, 0x00, 0x02, 0x6A, 0xF7]
        XCTAssertEqual(dt1, expected)

        if case let .dt1(dev, addr, data, valid) = JunoSysEx.parse(dt1) {
            XCTAssertEqual(dev, 0x10)
            XCTAssertEqual(addr, RolandAddress(0x10, 0x00, 0x04, 0x00))
            XCTAssertEqual(data, [0x02])
            XCTAssertTrue(valid)
        } else {
            XCTFail("Expected parsed DT1")
        }
    }

    func testIdentityReplyParsingFromLiveHardwareSample() {
        // Exact Identity Reply captured from the user's connected Roland JUNO-Di:
        // F0 7E 10 06 02 41 3A 02 00 00 00 03 00 00 F7
        let raw: [UInt8] = [0xF0, 0x7E, 0x10, 0x06, 0x02, 0x41, 0x3A, 0x02, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0xF7]
        if case let .identityReply(dev, family, familyNum, rev) = JunoSysEx.parse(raw) {
            XCTAssertEqual(dev, 0x10)
            XCTAssertEqual(family, [0x3A, 0x02])
            XCTAssertEqual(familyNum, [0x00, 0x00])
            XCTAssertEqual(rev, [0x00, 0x03, 0x00, 0x00])
        } else {
            XCTFail("Expected parsed Identity Reply")
        }
    }

    func testSevenBitAddressArithmeticAndSubBlockSizes() {
        // Patch Tone size in manual is `00 00 01 1A` -> 1 * 128 + 26 = 154 bytes
        XCTAssertEqual(JunoSysEx.decodeSize([0x00, 0x00, 0x01, 0x1A]), 154)
        XCTAssertEqual(JunoSysEx.encodeSize(154), [0x00, 0x00, 0x01, 0x1A])

        // Patch MFX size in manual is `00 00 01 11` -> 1 * 128 + 17 = 145 bytes
        XCTAssertEqual(JunoSysEx.decodeSize([0x00, 0x00, 0x01, 0x11]), 145)

        // Advancing Tone 1 base (`1F 00 20 00`) by 0x80 (128) bytes should yield `1F 00 21 00` (LFO2 Delay Time = 01 00)
        let tone1Base = PatchSubBlock.tone1.address(fromPatchBase: .temporaryPatchModePart1)
        XCTAssertEqual(tone1Base, RolandAddress(0x1F, 0x00, 0x20, 0x00))
        XCTAssertEqual(tone1Base.addingByteOffset(0x80), RolandAddress(0x1F, 0x00, 0x21, 0x00))
        XCTAssertEqual(tone1Base.addingByteOffset(153), RolandAddress(0x1F, 0x00, 0x21, 0x19))

        // Performance Part 16 temporary patch address (`14 60 00 00`, manual p. 10)
        XCTAssertEqual(RolandAddress.temporaryPerformancePatch(partIndex: 15), RolandAddress(0x14, 0x60, 0x00, 0x00))
    }

    func testNibbleAndSignedEffectEncoding() {
        // Manual p. 23 Example 4: 1258 -> 00 04 0E 0A
        XCTAssertEqual(JunoSysEx.encodeNibble4(1258), [0x00, 0x04, 0x0E, 0x0A])
        XCTAssertEqual(JunoSysEx.decodeNibble4(0x00, 0x04, 0x0E, 0x0A), 1258)

        for val in [-20000, -1234, 0, 500, 20000] {
            let enc = JunoSysEx.encodeSignedEffectParam(val)
            let dec = JunoSysEx.decodeSignedEffectParam(enc[0], enc[1], enc[2], enc[3])
            XCTAssertEqual(dec, val)
        }
    }

    func testSysExRoundTripExportAndImport() {
        var patch = JunoPatch()
        patch.common.name = "Juno Modern"
        patch.common.categoryID = 23 // Soft Lead
        patch.common.cutoffOffset = -12
        _ = patch.tones[0].setNibble4(toneIndex: 0, offset: 0x2C, value: 412)
        _ = patch.tones[0].setByte(toneIndex: 0, offset: 0x49, value: 88) // TVF Cutoff
        _ = patch.mfx.setByte(offset: 0x00, value: 33) // DELAY
        _ = patch.mfx.setParameter(0, value: 360)

        let syxData = patch.exportSysExData(deviceID: 0x10, baseAddress: .userPatch(slotIndex: 4))
        guard let imported = JunoPatch.importFromSysExData(syxData) else {
            XCTFail("Failed to import exported .syx data")
            return
        }

        XCTAssertEqual(imported.common.name, "Juno Modern")
        XCTAssertEqual(imported.common.categoryID, 23)
        XCTAssertEqual(imported.common.cutoffOffset, -12)
        XCTAssertEqual(imported.tones[0].waveNumberL, 412)
        XCTAssertEqual(imported.tones[0].tvfCutoff, 88)
        XCTAssertEqual(imported.mfx.mfxType, 33)
        XCTAssertEqual(imported.mfx.parameter(0), 360)
    }

    func testCatalogCountsMatchManual() {
        XCTAssertEqual(JunoCatalogs.matrixControlSources.count, 110) // 0...109
        XCTAssertEqual(JunoCatalogs.mfxControlSources.count, 102)    // 0...101
        XCTAssertEqual(JunoCatalogs.matrixControlDestinations.count, 34) // 0...33
        XCTAssertEqual(JunoCatalogs.mfxTypeNames.count, 80)          // 0...79
    }
}
