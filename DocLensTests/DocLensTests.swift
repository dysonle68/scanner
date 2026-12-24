import XCTest
@testable import DocLens

final class DocLensTests: XCTestCase {

    func testQuadCoreImageCoordinateConversion() {
        let quad = QuadPoints(
            topLeft: CGPoint(x: 0.1, y: 0.2),
            topRight: CGPoint(x: 0.9, y: 0.2),
            bottomRight: CGPoint(x: 0.9, y: 0.8),
            bottomLeft: CGPoint(x: 0.1, y: 0.8)
        )
        let pixels = quad.toCoreImagePixels(imageSize: CGSize(width: 1000, height: 2000))
        XCTAssertEqual(pixels.tl.x, 100, accuracy: 0.01)
        XCTAssertEqual(pixels.tl.y, 1600, accuracy: 0.01) // bottom-left origin flip
        XCTAssertEqual(pixels.br.x, 900, accuracy: 0.01)
        XCTAssertEqual(pixels.br.y, 400, accuracy: 0.01)
    }

    func testQuadSortingClockwise() {
        let scrambled = QuadPoints(
            topLeft: CGPoint(x: 0.9, y: 0.9),
            topRight: CGPoint(x: 0.1, y: 0.9),
            bottomRight: CGPoint(x: 0.1, y: 0.1),
            bottomLeft: CGPoint(x: 0.9, y: 0.1)
        )
        let sorted = scrambled.sortedClockwise()
        XCTAssertEqual(sorted.topLeft.x, 0.1, accuracy: 0.001)
        XCTAssertEqual(sorted.topLeft.y, 0.1, accuracy: 0.001)
        XCTAssertEqual(sorted.topRight.x, 0.9, accuracy: 0.001)
        XCTAssertEqual(sorted.topRight.y, 0.1, accuracy: 0.001)
        XCTAssertEqual(sorted.bottomRight.x, 0.9, accuracy: 0.001)
        XCTAssertEqual(sorted.bottomRight.y, 0.9, accuracy: 0.001)
        XCTAssertEqual(sorted.bottomLeft.x, 0.1, accuracy: 0.001)
        XCTAssertEqual(sorted.bottomLeft.y, 0.9, accuracy: 0.001)
    }

    func testOCRSearchSnippetDiacriticInsensitive() {
        let sample = "Cảm ơn quý khách! Hóa đơn số INV-2026-0842 đã thanh toán."
        let snippet = OCRService.searchSnippet(in: sample, query: "hoa don")
        XCTAssertNotNil(snippet)
        XCTAssertTrue(snippet!.contains("Hóa đơn"))
    }

    func testZipCRC32KnownVector() {
        let data = Data("123456789".utf8)
        XCTAssertEqual(ZipArchiveWriter.crc32(data), 0xCBF43926)
    }

    func testDOCXBuilderProducesValidZipSignature() throws {
        let data = try ExportService.buildDOCXData(
            title: "Test Scan",
            pageTexts: ["Hello World", "Xin chào Việt Nam"]
        )
        XCTAssertGreaterThan(data.count, 500)
        // PKZIP local file header magic: 0x50 0x4B 0x03 0x04
        XCTAssertEqual([UInt8](data.prefix(4)), [0x50, 0x4B, 0x03, 0x04])
    }

    func testFilterPresetsDefaultAdjustments() {
        for preset in ImageFilterPreset.allCases {
            XCTAssertEqual(preset.defaultAdjustments.preset, preset)
        }
        XCTAssertTrue(ImageFilterPreset.original.defaultAdjustments.isDefault)
        XCTAssertFalse(ImageFilterPreset.magicColor.defaultAdjustments.isDefault)
    }

    func testVaultAESGCMRoundTrip() throws {
        let secret = Data("Sensitive passport scan payload".utf8)
        let encrypted = try VaultCryptoService.shared.encrypt(secret)
        XCTAssertNotEqual(encrypted, secret)
        let decrypted = try VaultCryptoService.shared.decrypt(encrypted)
        XCTAssertEqual(decrypted, secret)
    }
}
