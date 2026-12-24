import UIKit
import PDFKit

/// Exports scanned documents to PDF, JPEG/PNG image batches, plain TXT, or real OOXML DOCX archives.
final class ExportService: @unchecked Sendable {
    static let shared = ExportService()

    private init() {}

    /// Exports one or more `ScanDocument`s according to `options` and returns temporary URLs ready for ShareSheet/Files.
    func export(document: ScanDocument, options: ExportOptions) throws -> [URL] {
        let baseName = sanitizedFileName(document.title)
        switch options.format {
        case .pdf:
            let url = try exportPDF(documents: [document], fileName: "\(baseName).pdf", options: options)
            return [url]
        case .jpeg, .png:
            return try exportImages(document: document, baseName: baseName, options: options)
        case .txt:
            let url = try exportTXT(document: document, fileName: "\(baseName).txt")
            return [url]
        case .docx:
            let url = try exportDOCX(document: document, fileName: "\(baseName).docx")
            return [url]
        }
    }

    /// Merges multiple documents into a single PDF file.
    func exportMergedPDF(documents: [ScanDocument], title: String, options: ExportOptions = ExportOptions()) throws -> URL {
        let fileName = "\(sanitizedFileName(title)).pdf"
        return try exportPDF(documents: documents, fileName: fileName, options: options)
    }

    // MARK: - PDF Export

    private func exportPDF(documents: [ScanDocument], fileName: String, options: ExportOptions) throws -> URL {
        let outputURL = DocumentStorageService.shared.makeExportURL(fileName: fileName)
        let processor = ImageProcessingService.shared

        var totalPages = 0
        for doc in documents { totalPages += doc.pages.count }
        guard totalPages > 0 else {
            throw NSError(domain: "DocLensExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "No pages to export."])
        }

        let defaultSize = options.pageSize.pointSize ?? CGSize(width: 595.28, height: 841.89)
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: defaultSize))

        var pageCounter = 0
        let pdfData = renderer.pdfData { ctx in
            for doc in documents {
                let watermark = options.includeWatermark ? doc.watermark : nil
                for page in doc.sortedPages {
                    pageCounter += 1
                    guard let rendered = processor.renderPage(
                        page,
                        isVaulted: doc.isVaulted,
                        watermark: watermark,
                        includeAnnotations: options.includeAnnotations,
                        includeWatermark: options.includeWatermark,
                        maxLongEdge: options.compression.maxLongEdgePixels
                    ) else { continue }

                    // Compress image to JPEG for controllable PDF output size.
                    let compressedImage: UIImage
                    if let jpegData = rendered.jpegData(compressionQuality: options.compression.jpegQuality),
                       let redecoded = UIImage(data: jpegData) {
                        compressedImage = redecoded
                    } else {
                        compressedImage = rendered
                    }

                    let pageSize: CGSize
                    if let preset = options.pageSize.pointSize {
                        // Flip preset to landscape if the scanned page is wider than tall.
                        if compressedImage.size.width > compressedImage.size.height {
                            pageSize = CGSize(width: max(preset.width, preset.height), height: min(preset.width, preset.height))
                        } else {
                            pageSize = preset
                        }
                    } else {
                        pageSize = compressedImage.size
                    }

                    ctx.beginPage(withBounds: CGRect(origin: .zero, size: pageSize), pageInfo: [:])

                    let margin: CGFloat = (options.includeMargins && options.pageSize != .fitToImage) ? 24 : 0
                    let bottomExtra: CGFloat = options.includePageNumbers ? 18 : 0
                    let targetBounds = CGRect(
                        x: margin,
                        y: margin,
                        width: max(10, pageSize.width - margin * 2),
                        height: max(10, pageSize.height - margin * 2 - bottomExtra)
                    )
                    let fitRect = aspectFitRect(imageSize: compressedImage.size, inside: targetBounds)
                    compressedImage.draw(in: fitRect)

                    if options.includePageNumbers {
                        let label = "\(pageCounter) / \(totalPages)"
                        let attrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.systemFont(ofSize: 10, weight: .medium),
                            .foregroundColor: UIColor.secondaryLabel
                        ]
                        let strSize = label.size(withAttributes: attrs)
                        let point = CGPoint(x: (pageSize.width - strSize.width) / 2, y: pageSize.height - 20)
                        label.draw(at: point, withAttributes: attrs)
                    }
                }
            }
        }

        try pdfData.write(to: outputURL, options: .atomic)
        return outputURL
    }

    // MARK: - Image Batch Export

    private func exportImages(document: ScanDocument, baseName: String, options: ExportOptions) throws -> [URL] {
        var urls: [URL] = []
        let processor = ImageProcessingService.shared
        let watermark = options.includeWatermark ? document.watermark : nil
        let pages = document.sortedPages

        for (index, page) in pages.enumerated() {
            guard let image = processor.renderPage(
                page,
                isVaulted: document.isVaulted,
                watermark: watermark,
                includeAnnotations: options.includeAnnotations,
                includeWatermark: options.includeWatermark,
                maxLongEdge: options.compression.maxLongEdgePixels
            ) else { continue }

            let suffix = pages.count > 1 ? "_p\(index + 1)" : ""
            let fileName = "\(baseName)\(suffix).\(options.format.fileExtension)"
            let url = DocumentStorageService.shared.makeExportURL(fileName: fileName)
            let data: Data?
            if options.format == .png {
                data = image.pngData()
            } else {
                data = image.jpegData(compressionQuality: options.compression.jpegQuality)
            }
            if let data {
                try data.write(to: url, options: .atomic)
                urls.append(url)
            }
        }
        return urls
    }

    // MARK: - TXT Export

    private func exportTXT(document: ScanDocument, fileName: String) throws -> URL {
        let url = DocumentStorageService.shared.makeExportURL(fileName: fileName)
        var sections: [String] = ["# \(document.title)"]
        let pages = document.sortedPages
        for (idx, page) in pages.enumerated() {
            let text = page.ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
            if pages.count > 1 {
                sections.append("--- Page \(idx + 1) ---\n\(text.isEmpty ? "[No extracted text]" : text)")
            } else {
                sections.append(text.isEmpty ? "[No extracted text]" : text)
            }
        }
        try sections.joined(separator: "\n\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    // MARK: - Pure-Swift DOCX (OOXML ZIP) Export

    /// Generates a valid `.docx` Office Open XML package using an embedded PKZIP STORE writer.
    /// Opens cleanly in Microsoft Word, Apple Pages, Google Docs, and LibreOffice.
    func exportDOCX(document: ScanDocument, fileName: String) throws -> URL {
        let url = DocumentStorageService.shared.makeExportURL(fileName: fileName)
        let pageTexts = document.sortedPages.map { $0.ocrText }
        let data = try Self.buildDOCXData(title: document.title, pageTexts: pageTexts)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func buildDOCXData(title: String, pageTexts: [String]) throws -> Data {
        let contentTypesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
          <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
        </Types>
        """

        let relsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
        </Relationships>
        """

        let documentRelsXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
        </Relationships>
        """

        let stylesXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
            <w:name w:val="Normal"/>
            <w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri"/><w:sz w:val="22"/></w:rPr>
          </w:style>
          <w:style w:type="paragraph" w:styleId="Heading1">
            <w:name w:val="heading 1"/>
            <w:rPr><w:b/><w:color w:val="0D9488"/><w:sz w:val="34"/></w:rPr>
          </w:style>
        </w:styles>
        """

        var paragraphs = ""
        paragraphs += "<w:p><w:pPr><w:pStyle w:val=\"Heading1\"/></w:pPr><w:r><w:t xml:space=\"preserve\">\(escapeXML(title))</w:t></w:r></w:p>"

        for (index, pageText) in pageTexts.enumerated() {
            if pageTexts.count > 1 {
                paragraphs += "<w:p><w:r><w:rPr><w:b/><w:color w:val=\"64748B\"/><w:sz w:val=\"20\"/></w:rPr><w:t>Page \(index + 1)</w:t></w:r></w:p>"
            }
            let lines = pageText.components(separatedBy: .newlines)
            if lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
                paragraphs += "<w:p><w:r><w:rPr><w:i/></w:rPr><w:t>[No extracted text on this page]</w:t></w:r></w:p>"
            } else {
                for line in lines {
                    paragraphs += "<w:p><w:r><w:t xml:space=\"preserve\">\(escapeXML(line))</w:t></w:r></w:p>"
                }
            }
            if index < pageTexts.count - 1 {
                paragraphs += "<w:p><w:r><w:br w:type=\"page\"/></w:r></w:p>"
            }
        }

        let documentXML = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
          <w:body>
            \(paragraphs)
            <w:sectPr>
              <w:pgSz w:w="11906" w:h="16838"/>
              <w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>
            </w:sectPr>
          </w:body>
        </w:document>
        """

        let entries: [(String, Data)] = [
            ("[Content_Types].xml", Data(contentTypesXML.utf8)),
            ("_rels/.rels", Data(relsXML.utf8)),
            ("word/_rels/document.xml.rels", Data(documentRelsXML.utf8)),
            ("word/styles.xml", Data(stylesXML.utf8)),
            ("word/document.xml", Data(documentXML.utf8))
        ]

        return ZipArchiveWriter.build(entries: entries)
    }

    /// Rough human-readable size estimate for UI display before exporting.
    func estimatedSizeString(for document: ScanDocument, options: ExportOptions) -> String {
        let count = max(1, document.pages.count)
        let bytesPerPage: Int64
        switch options.format {
        case .pdf:
            switch options.compression {
            case .original: bytesPerPage = 1_100_000
            case .balanced: bytesPerPage = 420_000
            case .compact: bytesPerPage = 170_000
            }
        case .jpeg:
            switch options.compression {
            case .original: bytesPerPage = 1_200_000
            case .balanced: bytesPerPage = 450_000
            case .compact: bytesPerPage = 190_000
            }
        case .png:
            bytesPerPage = 2_300_000
        case .txt:
            return ByteCountFormatter.string(fromByteCount: Int64(max(64, document.aggregatedOCRText.utf8.count)), countStyle: .file)
        case .docx:
            return ByteCountFormatter.string(fromByteCount: Int64(4_500 + document.aggregatedOCRText.utf8.count * 2), countStyle: .file)
        }
        return "~\(ByteCountFormatter.string(fromByteCount: bytesPerPage * Int64(count), countStyle: .file))"
    }

    // MARK: - Helpers

    private func sanitizedFileName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "\\/:*?\"<>|")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "DocLens_Scan" : cleaned
    }

    private func aspectFitRect(imageSize: CGSize, inside bounds: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return bounds }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: bounds.minX + (bounds.width - w) / 2,
            y: bounds.minY + (bounds.height - h) / 2,
            width: w,
            height: h
        )
    }

    private static func escapeXML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

/// Minimal PKZIP writer (STORE method 0) with IEEE CRC-32 for dependency-free DOCX generation.
enum ZipArchiveWriter {
    private static let crcTable: [UInt32] = {
        (0..<256).map { i -> UInt32 in
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            let idx = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = crcTable[idx] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }

    static func build(entries: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var centralDirectory = Data()

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            let localHeaderOffset = UInt32(archive.count)

            // Local file header (30 bytes + name)
            archive.appendLE32(0x04034B50)
            archive.appendLE16(20) // version needed
            archive.appendLE16(0)  // flags
            archive.appendLE16(0)  // compression = STORE
            archive.appendLE16(0)  // mod time
            archive.appendLE16(0x5421) // mod date
            archive.appendLE32(crc)
            archive.appendLE32(size)
            archive.appendLE32(size)
            archive.appendLE16(UInt16(nameData.count))
            archive.appendLE16(0)  // extra length
            archive.append(nameData)
            archive.append(entry.data)

            // Central directory file header (46 bytes + name)
            centralDirectory.appendLE32(0x02014B50)
            centralDirectory.appendLE16(20) // version made by
            centralDirectory.appendLE16(20) // version needed
            centralDirectory.appendLE16(0)  // flags
            centralDirectory.appendLE16(0)  // STORE
            centralDirectory.appendLE16(0)  // mod time
            centralDirectory.appendLE16(0x5421) // mod date
            centralDirectory.appendLE32(crc)
            centralDirectory.appendLE32(size)
            centralDirectory.appendLE32(size)
            centralDirectory.appendLE16(UInt16(nameData.count))
            centralDirectory.appendLE16(0)  // extra length
            centralDirectory.appendLE16(0)  // comment length
            centralDirectory.appendLE16(0)  // disk number
            centralDirectory.appendLE16(0)  // internal attrs
            centralDirectory.appendLE32(0)  // external attrs
            centralDirectory.appendLE32(localHeaderOffset)
            centralDirectory.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(centralDirectory.count)
        archive.append(centralDirectory)

        // End of central directory record (22 bytes)
        archive.appendLE32(0x06054B50)
        archive.appendLE16(0) // disk number
        archive.appendLE16(0) // cd start disk
        archive.appendLE16(UInt16(entries.count))
        archive.appendLE16(UInt16(entries.count))
        archive.appendLE32(cdSize)
        archive.appendLE32(cdOffset)
        archive.appendLE16(0) // comment length

        return archive
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE32(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
