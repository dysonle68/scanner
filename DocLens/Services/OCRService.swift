import UIKit
import Vision

/// On-device OCR service built on Apple's Vision framework (`VNRecognizeTextRequest`).
/// Supports multi-language recognition including Vietnamese (`vi-VN` / `vi-VT`) and English (`en-US`).
final class OCRService: @unchecked Sendable {
    static let shared = OCRService()

    private init() {}

    /// Queries the exact language identifiers supported on the current iOS runtime.
    func supportedLanguages() -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        return (try? request.supportedRecognitionLanguages()) ?? ["en-US"]
    }

    /// Resolves user-selected language codes to Vision-supported identifiers (handling vi-VN vs vi-VT).
    func resolveLanguages(_ requested: [String]) -> [String] {
        let available = Set(supportedLanguages())
        var resolved: [String] = []
        for code in requested {
            if available.contains(code) {
                resolved.append(code)
            } else if code.hasPrefix("vi") {
                if available.contains("vi-VT") { resolved.append("vi-VT") }
                else if available.contains("vi-VN") { resolved.append("vi-VN") }
            } else if let prefixMatch = available.first(where: { $0.hasPrefix(String(code.prefix(2))) }) {
                resolved.append(prefixMatch)
            }
        }
        if resolved.isEmpty { return ["en-US"] }
        var seen = Set<String>()
        return resolved.filter { seen.insert($0).inserted }
    }

    /// Recognizes text lines in an image asynchronously using `.accurate` recognition level.
    func recognizeText(in image: UIImage, languages: [String] = ["vi-VN", "en-US"]) async throws -> String {
        let normalized = image.normalizedOrientation()
        guard let cgImage = normalized.cgImage else { return "" }
        let resolvedLangs = resolveLanguages(languages)

        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest { req, error in
                    if let error {
                        continuation.resume(throwing: error)
                        return
                    }
                    let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
                    // Sort top-to-bottom (Vision origin is bottom-left), then left-to-right.
                    let sorted = observations.sorted { a, b in
                        let yDiff = a.boundingBox.midY - b.boundingBox.midY
                        if abs(yDiff) > 0.02 {
                            return yDiff > 0
                        }
                        return a.boundingBox.minX < b.boundingBox.minX
                    }
                    let lines = sorted.compactMap { $0.topCandidates(1).first?.string }
                    continuation.resume(returning: lines.joined(separator: "\n"))
                }
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = resolvedLangs

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                do {
                    try handler.perform([request])
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Detects the largest document quadrilateral in a still image (e.g. Photos import).
    func detectDocumentQuad(in image: UIImage) async -> QuadPoints? {
        let normalized = image.normalizedOrientation()
        guard let cgImage = normalized.cgImage else { return nil }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNDetectRectanglesRequest()
                request.maximumObservations = 1
                request.minimumConfidence = 0.65
                request.minimumAspectRatio = 0.35
                request.maximumAspectRatio = 1.0
                request.quadratureTolerance = 35
                request.minimumSize = 0.18

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
                do {
                    try handler.perform([request])
                    if let obs = request.results?.first {
                        continuation.resume(returning: QuadPoints.fromVision(obs))
                    } else {
                        continuation.resume(returning: nil)
                    }
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// Returns a compact snippet centered around the first case/diacritic-insensitive match.
    static func searchSnippet(in text: String, query: String, radius: Int = 42) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !text.isEmpty else { return nil }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        guard let range = text.range(of: trimmed, options: options) else { return nil }

        let start = text.index(range.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
        var snippet = String(text[start..<end]).replacingOccurrences(of: "\n", with: " ")
        if start > text.startIndex { snippet = "…" + snippet }
        if end < text.endIndex { snippet += "…" }
        return snippet
    }
}
