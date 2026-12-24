import UIKit
import SwiftData

/// Populates realistic sample scanned documents, folders, tags, and a signature on first launch
/// so the app is immediately rich and testable in both Xcode Simulator and on-device.
@MainActor
enum SampleDataSeeder {
    private static let seedKey = "DocLensHasSeededSampleData_v1"

    static func seedIfNeeded(context: ModelContext) {
        guard !UserDefaults.standard.bool(forKey: seedKey) else { return }

        let existingDocs = (try? context.fetchCount(FetchDescriptor<ScanDocument>())) ?? 0
        guard existingDocs == 0 else {
            UserDefaults.standard.set(true, forKey: seedKey)
            return
        }

        let storage = DocumentStorageService.shared

        // Folders
        let workFolder = Folder(name: "Work & Contracts", colorHex: "#0D9488", iconName: "briefcase.fill")
        let receiptsFolder = Folder(name: "Receipts & Bills", colorHex: "#EA580C", iconName: "receipt.fill")
        let personalFolder = Folder(name: "Personal IDs", colorHex: "#4F46E5", iconName: "person.text.rectangle.fill")
        context.insert(workFolder)
        context.insert(receiptsFolder)
        context.insert(personalFolder)

        // Tags
        let tagTax = Tag(name: "Tax 2026", colorHex: "#16A34A")
        let tagSigned = Tag(name: "Signed", colorHex: "#0D9488")
        let tagUrgent = Tag(name: "Important", colorHex: "#DC2626")
        let tagBilingual = Tag(name: "VN / EN", colorHex: "#2563EB")
        [tagTax, tagSigned, tagUrgent, tagBilingual].forEach { context.insert($0) }

        // Sample Signature
        if let sigImage = renderSampleSignature(),
           let savedSig = try? storage.saveSignatureImage(sigImage) {
            let signature = SavedSignature(
                title: "Alex Nguyen",
                imageFileName: savedSig.fileName,
                aspectRatio: savedSig.aspectRatio
            )
            context.insert(signature)
        }

        // Document 1: Bilingual Vietnamese / English Invoice
        let invDoc = ScanDocument(
            title: "Invoice #INV-2026-0842",
            createdAt: Date().addingTimeInterval(-3600 * 3),
            updatedAt: Date().addingTimeInterval(-3600 * 2),
            lastOpenedAt: Date().addingTimeInterval(-1800),
            isFavorite: true,
            folder: receiptsFolder
        )
        invDoc.tags = [tagTax, tagBilingual]
        let invText = """
        HÓA ĐƠN GIÁ TRỊ GIA TĂNG (VAT INVOICE)
        Công ty TNHH Giải pháp Công nghệ DocLens
        Mã số thuế: 0316889922
        Số hóa đơn: INV-2026-0842
        Ngày lập: 24/12/2026

        Khách hàng: Nguyen Minh Anh
        1. Cloud Workspace Annual Plan    12,500,000 VND
        2. OCR Vision Enterprise License   4,800,000 VND
        VAT (10%):                         1,730,000 VND
        TỔNG CỘNG (TOTAL):                19,030,000 VND

        Cảm ơn quý khách! Thank you for your business.
        """
        if let saved = try? storage.saveOriginalImage(renderMockDocument(
            accent: UIColor(hex: "#0D9488"),
            header: "VAT INVOICE / HÓA ĐƠN",
            subHeader: "INV-2026-0842  •  24 Dec 2026",
            lines: [
                "Công ty TNHH Giải pháp Công nghệ DocLens",
                "MST / Tax ID: 0316889922",
                "Customer: Nguyen Minh Anh",
                "------------------------------------------------",
                "1. Cloud Workspace Plan        12,500,000 VND",
                "2. OCR Vision License           4,800,000 VND",
                "VAT (10%)                       1,730,000 VND",
                "------------------------------------------------",
                "TOTAL / TỔNG CỘNG:             19,030,000 VND",
                "",
                "Payment Status: PAID via Bank Transfer"
            ],
            badge: "PAID"
        )) {
            let page = ScanPage(
                pageIndex: 0,
                originalFileName: saved.originalFileName,
                thumbnailFileName: saved.thumbnailFileName,
                adjustments: ImageFilterPreset.magicColor.defaultAdjustments,
                ocrText: invText,
                ocrLanguageCode: "vi-VN,en-US"
            )
            page.document = invDoc
            invDoc.pages.append(page)
        }
        invDoc.refreshAggregatedOCRText()
        context.insert(invDoc)

        // Document 2: Multi-page Consulting Agreement
        let contractDoc = ScanDocument(
            title: "Consulting Agreement 2027",
            createdAt: Date().addingTimeInterval(-86400 * 2),
            updatedAt: Date().addingTimeInterval(-86400),
            lastOpenedAt: Date().addingTimeInterval(-7200),
            isFavorite: true,
            folder: workFolder
        )
        contractDoc.tags = [tagSigned, tagUrgent]

        let page1Text = """
        MASTER CONSULTING AGREEMENT
        Effective Date: January 1, 2027
        Between: Horizon Digital Studio LLC ("Client")
        And: Alex Nguyen Advisory ("Consultant")

        1. Scope of Services
        Consultant shall provide mobile iOS architecture, VisionKit document pipeline design, and Core Image performance optimization.

        2. Compensation & Payment Terms
        Client agrees to pay invoices within Net 15 days of receipt.
        """
        let page2Text = """
        3. Confidentiality & Data Security
        Both parties agree to protect sensitive customer information using AES-GCM encryption and zero-trust local storage.

        4. Signatures
        Client Signature: _______________________
        Consultant Signature: Alex Nguyen
        Date: December 24, 2026
        """

        if let p1 = try? storage.saveOriginalImage(renderMockDocument(
            accent: UIColor(hex: "#2563EB"),
            header: "CONSULTING AGREEMENT",
            subHeader: "Page 1 of 2  •  Effective Jan 1, 2027",
            lines: [
                "PARTIES",
                "Client: Horizon Digital Studio LLC",
                "Consultant: Alex Nguyen Advisory",
                "",
                "1. SCOPE OF SERVICES",
                "Consultant shall deliver iOS 17+ architecture,",
                "VisionKit scanning pipeline, and Core Image",
                "perspective warp & OCR optimization.",
                "",
                "2. COMPENSATION",
                "Monthly retainer payable within Net 15 days.",
                "All approved travel expenses reimbursed."
            ]
        )) {
            let sp1 = ScanPage(pageIndex: 0, originalFileName: p1.originalFileName, thumbnailFileName: p1.thumbnailFileName, ocrText: page1Text, ocrLanguageCode: "en-US")
            sp1.document = contractDoc
            contractDoc.pages.append(sp1)
        }
        if let p2 = try? storage.saveOriginalImage(renderMockDocument(
            accent: UIColor(hex: "#2563EB"),
            header: "SIGNATURES & TERMS",
            subHeader: "Page 2 of 2  •  Confidential",
            lines: [
                "3. CONFIDENTIALITY",
                "All documents and customer records remain",
                "strictly confidential. Encrypted storage",
                "using AES-GCM-256 is required for PII.",
                "",
                "4. TERM & TERMINATION",
                "Either party may terminate with 30 days",
                "written notice.",
                "",
                "IN WITNESS WHEREOF:",
                "Client: __________________________",
                "Consultant:  Alex Nguyen  (Signed)"
            ],
            badge: "SIGNED"
        )) {
            let sp2 = ScanPage(pageIndex: 1, originalFileName: p2.originalFileName, thumbnailFileName: p2.thumbnailFileName, ocrText: page2Text, ocrLanguageCode: "en-US")
            sp2.document = contractDoc
            contractDoc.pages.append(sp2)
        }
        contractDoc.refreshAggregatedOCRText()
        context.insert(contractDoc)

        // Document 3: Coffee & Office Receipt
        let receiptDoc = ScanDocument(
            title: "Highlands Coffee Receipt",
            createdAt: Date().addingTimeInterval(-86400 * 4),
            updatedAt: Date().addingTimeInterval(-86400 * 4),
            folder: receiptsFolder
        )
        receiptDoc.tags = [tagTax]
        let receiptText = """
        HIGHLANDS COFFEE - District 1, HCMC
        Order #418  •  20/12/2026 09:42
        2x Phin Sua Da (Large)     110,000 VND
        1x Banh Mi Thit Nuong       35,000 VND
        Total:                     145,000 VND
        """
        if let saved = try? storage.saveOriginalImage(renderMockDocument(
            accent: UIColor(hex: "#EA580C"),
            header: "HIGHLANDS COFFEE",
            subHeader: "District 1, Ho Chi Minh City",
            lines: [
                "Order #418  |  20/12/2026 09:42",
                "------------------------------------------------",
                "2x Phin Sua Da (L)               110,000 VND",
                "1x Banh Mi Thit Nuong             35,000 VND",
                "------------------------------------------------",
                "Subtotal                         145,000 VND",
                "Paid by Apple Pay                145,000 VND",
                "",
                "Wi-Fi: Highlands_Guest"
            ]
        )) {
            let page = ScanPage(pageIndex: 0, originalFileName: saved.originalFileName, thumbnailFileName: saved.thumbnailFileName, ocrText: receiptText, ocrLanguageCode: "vi-VN,en-US")
            page.document = receiptDoc
            receiptDoc.pages.append(page)
        }
        receiptDoc.refreshAggregatedOCRText()
        context.insert(receiptDoc)

        // Document 4: Vaulted Sensitive Sample (encrypted AES-GCM!)
        let vaultedDoc = ScanDocument(
            title: "Passport Copy (Encrypted)",
            createdAt: Date().addingTimeInterval(-86400 * 10),
            updatedAt: Date().addingTimeInterval(-86400 * 10),
            isVaulted: true,
            folder: personalFolder
        )
        vaultedDoc.tags = [tagUrgent]
        if let saved = try? storage.saveOriginalImage(renderMockDocument(
            accent: UIColor(hex: "#4F46E5"),
            header: "IDENTITY RECORD",
            subHeader: "Stored in AES-GCM Encrypted Vault",
            lines: [
                "Document Type: Passport (Sample)",
                "Holder Name: NGUYEN, MINH ANH",
                "Nationality: VIET NAM",
                "Issue Date: 12 MAY 2022",
                "Expiry Date: 12 MAY 2032",
                "",
                "Note: This file is encrypted on disk",
                "with a 256-bit Keychain key."
            ],
            badge: "LOCKED"
        ), vaulted: true) {
            let page = ScanPage(
                pageIndex: 0,
                originalFileName: saved.originalFileName,
                thumbnailFileName: nil,
                ocrText: "Passport Sample Holder Nguyen Minh Anh Vietnam Expiry 2032",
                ocrLanguageCode: "en-US"
            )
            page.document = vaultedDoc
            vaultedDoc.pages.append(page)
        }
        vaultedDoc.refreshAggregatedOCRText()
        context.insert(vaultedDoc)

        try? context.save()
        UserDefaults.standard.set(true, forKey: seedKey)
    }

    // MARK: - Procedural Document Mock Renderer

    private static func renderMockDocument(
        accent: UIColor,
        header: String,
        subHeader: String,
        lines: [String],
        badge: String? = nil
    ) -> UIImage {
        let size = CGSize(width: 1000, height: 1380)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Clean paper background with subtle grain border
            UIColor(hex: "#FAFAF9").setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            // Top accent band
            accent.setFill()
            cg.fill(CGRect(x: 0, y: 0, width: size.width, height: 18))

            // Header block
            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 42, weight: .bold),
                .foregroundColor: UIColor(hex: "#0F172A")
            ]
            header.draw(at: CGPoint(x: 72, y: 86), withAttributes: titleAttrs)

            let subAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 22, weight: .medium),
                .foregroundColor: UIColor(hex: "#64748B")
            ]
            subHeader.draw(at: CGPoint(x: 72, y: 146), withAttributes: subAttrs)

            // Divider
            accent.withAlphaComponent(0.35).setFill()
            cg.fill(CGRect(x: 72, y: 204, width: size.width - 144, height: 3))

            // Body text lines
            var y: CGFloat = 258
            for line in lines {
                let isHighlight = line.contains("TOTAL") || line.hasPrefix("1.") || line.hasPrefix("2.") || line.hasPrefix("3.") || line.hasPrefix("4.")
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: line.contains("---")
                        ? UIFont.monospacedSystemFont(ofSize: 24, weight: .regular)
                        : UIFont.systemFont(ofSize: 26, weight: isHighlight ? .semibold : .regular),
                    .foregroundColor: line.contains("TOTAL") ? accent : UIColor(hex: "#1E293B")
                ]
                line.draw(in: CGRect(x: 72, y: y, width: size.width - 144, height: 42), withAttributes: attrs)
                y += 62
            }

            // Optional stamp badge
            if let badge {
                cg.saveGState()
                cg.translateBy(x: 740, y: 1080)
                cg.rotate(by: -0.22)
                let rect = CGRect(x: -130, y: -44, width: 260, height: 88)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 12)
                accent.withAlphaComponent(0.12).setFill()
                path.fill()
                accent.setStroke()
                path.lineWidth = 6
                path.stroke()
                let badgeAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 38, weight: .black),
                    .foregroundColor: accent
                ]
                let bs = badge.size(withAttributes: badgeAttrs)
                badge.draw(at: CGPoint(x: -bs.width / 2, y: -bs.height / 2), withAttributes: badgeAttrs)
                cg.restoreGState()
            }

            // Footer line
            UIColor(hex: "#94A3B8").setFill()
            cg.fill(CGRect(x: 72, y: size.height - 96, width: size.width - 144, height: 1))
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 18, weight: .medium),
                .foregroundColor: UIColor(hex: "#94A3B8")
            ]
            "Scanned with DocLens  •  On-device Vision OCR".draw(at: CGPoint(x: 72, y: size.height - 76), withAttributes: footerAttrs)
        }
    }

    private static func renderSampleSignature() -> UIImage? {
        let size = CGSize(width: 480, height: 170)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(UIColor(hex: "#0F172A").cgColor)
            cg.setLineWidth(6)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            let path = UIBezierPath()
            path.move(to: CGPoint(x: 28, y: 124))
            path.addCurve(to: CGPoint(x: 98, y: 34), controlPoint1: CGPoint(x: 48, y: 80), controlPoint2: CGPoint(x: 68, y: 20))
            path.addCurve(to: CGPoint(x: 112, y: 120), controlPoint1: CGPoint(x: 112, y: 50), controlPoint2: CGPoint(x: 108, y: 110))
            path.addCurve(to: CGPoint(x: 180, y: 72), controlPoint1: CGPoint(x: 128, y: 92), controlPoint2: CGPoint(x: 158, y: 54))
            path.addCurve(to: CGPoint(x: 245, y: 104), controlPoint1: CGPoint(x: 205, y: 92), controlPoint2: CGPoint(x: 222, y: 124))
            path.addCurve(to: CGPoint(x: 330, y: 66), controlPoint1: CGPoint(x: 274, y: 82), controlPoint2: CGPoint(x: 298, y: 44))
            path.addCurve(to: CGPoint(x: 446, y: 92), controlPoint1: CGPoint(x: 365, y: 92), controlPoint2: CGPoint(x: 405, y: 88))
            cg.addPath(path.cgPath)
            cg.strokePath()
        }
    }
}
