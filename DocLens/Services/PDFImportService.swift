import UIKit
import PDFKit

/// Imports existing PDFs from Files by rasterizing each page into a UIImage
/// and extracting embedded text for immediate searchability.
enum PDFImportService {
    struct ImportedPDFPage {
        let image: UIImage
        let extractedText: String
    }

    struct ImportedPDFResult {
        let suggestedTitle: String
        let pages: [ImportedPDFPage]
    }

    static func importPDF(from url: URL, renderScale: CGFloat = 2.0, maxPages: Int = 60) throws -> ImportedPDFResult {
        let needsAccess = url.startAccessingSecurityScopedResource()
        defer {
            if needsAccess { url.stopAccessingSecurityScopedResource() }
        }

        guard let pdf = PDFDocument(url: url) else {
            throw NSError(domain: "DocLensImport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not open the selected PDF file."])
        }

        let count = min(pdf.pageCount, maxPages)
        var importedPages: [ImportedPDFPage] = []

        for index in 0..<count {
            guard let page = pdf.page(at: index) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let targetSize = CGSize(
                width: max(200, min(2200, bounds.width * renderScale)),
                height: max(200, min(3000, bounds.height * renderScale))
            )

            let renderer = UIGraphicsImageRenderer(size: targetSize)
            let image = renderer.image { ctx in
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: targetSize))
                let cg = ctx.cgContext
                cg.saveGState()
                cg.translateBy(x: 0, y: targetSize.height)
                cg.scaleBy(x: targetSize.width / max(1, bounds.width), y: -targetSize.height / max(1, bounds.height))
                page.draw(with: .mediaBox, to: cg)
                cg.restoreGState()
            }

            let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            importedPages.append(ImportedPDFPage(image: image, extractedText: text))
        }

        let title = url.deletingPathExtension().lastPathComponent
        return ImportedPDFResult(suggestedTitle: title.isEmpty ? "Imported PDF" : title, pages: importedPages)
    }
}
