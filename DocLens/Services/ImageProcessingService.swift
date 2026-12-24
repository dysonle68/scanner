import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Pure Core Image & Core Graphics pipeline handling:
/// 1. Quadrilateral perspective warp/deskew (`CIPerspectiveCorrection`)
/// 2. 90° step rotation
/// 3. Document enhancement presets (Magic Color, B&W, Grayscale, Lighten)
/// 4. Fine-tuning sliders (brightness, contrast, sharpness, shadow removal)
/// 5. Non-destructive annotation, redaction/blur, signature & watermark compositing
final class ImageProcessingService: @unchecked Sendable {
    static let shared = ImageProcessingService()

    private let context: CIContext

    private init() {
        context = CIContext(options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: true
        ])
    }

    /// Full render pipeline for a `ScanPage` with optional preview downscaling and overlays.
    func renderPage(
        _ page: ScanPage,
        isVaulted: Bool,
        watermark: WatermarkConfig? = nil,
        includeAnnotations: Bool = true,
        includeWatermark: Bool = true,
        maxLongEdge: CGFloat? = nil
    ) -> UIImage? {
        guard let original = DocumentStorageService.shared.loadOriginalImage(
            fileName: page.originalFileName,
            vaulted: isVaulted
        ) else {
            return nil
        }

        let base = maxLongEdge.map { original.resized(maxLongEdge: $0) } ?? original
        return processImage(
            base,
            cropQuad: page.cropQuad,
            rotationDegrees: page.rotationDegrees,
            adjustments: page.adjustments,
            annotations: includeAnnotations ? page.annotations : nil,
            watermark: includeWatermark ? watermark : nil
        )
    }

    /// Processes an in-memory UIImage through perspective crop, rotation, filters, annotations, and watermark.
    func processImage(
        _ source: UIImage,
        cropQuad: QuadPoints = .full,
        rotationDegrees: Int = 0,
        adjustments: PageAdjustments = .default,
        annotations: PageAnnotations? = nil,
        watermark: WatermarkConfig? = nil
    ) -> UIImage {
        let normalized = source.normalizedOrientation()
        guard var ciImage = CIImage(image: normalized) else { return normalized }

        // 1. Perspective correction / deskew
        if !cropQuad.isFullFrame {
            ciImage = applyPerspectiveCorrection(to: ciImage, quad: cropQuad)
        }

        // 2. Rotation (0, 90, 180, 270 clockwise)
        let normalizedRotation = ((rotationDegrees % 360) + 360) % 360
        if normalizedRotation != 0 {
            ciImage = applyRotation(to: ciImage, degreesClockwise: normalizedRotation)
        }

        // 3. Preset + fine-tune filters
        if !adjustments.isDefault {
            ciImage = applyFilters(to: ciImage, adjustments: adjustments)
        }

        // Render CIImage back to UIImage
        let extent = ciImage.extent.integral
        guard let cgImage = context.createCGImage(ciImage, from: extent) else {
            return normalized
        }
        var output = UIImage(cgImage: cgImage, scale: 1.0, orientation: .up)

        // 4. Composite redactions, ink, shapes, text boxes, and signatures
        if let annotations, !annotations.isEmpty {
            output = compositeAnnotations(annotations, onto: output)
        }

        // 5. Composite watermark
        if let watermark, watermark.isEnabled {
            output = compositeWatermark(watermark, onto: output)
        }

        return output
    }

    /// Generates a small preview image for a filter preset chip in the Filter Editor.
    func renderPresetThumbnail(_ image: UIImage, preset: ImageFilterPreset) -> UIImage {
        let thumb = image.resized(maxLongEdge: 180)
        return processImage(thumb, adjustments: preset.defaultAdjustments)
    }

    // MARK: - Perspective & Rotation

    private func applyPerspectiveCorrection(to input: CIImage, quad: QuadPoints) -> CIImage {
        let extent = input.extent
        let pts = quad.toCoreImagePixels(imageSize: extent.size)
        guard let filter = CIFilter(name: "CIPerspectiveCorrection") else { return input }
        filter.setValue(input, forKey: kCIInputImageKey)
        filter.setValue(CIVector(cgPoint: CGPoint(x: extent.minX + pts.tl.x, y: extent.minY + pts.tl.y)), forKey: "inputTopLeft")
        filter.setValue(CIVector(cgPoint: CGPoint(x: extent.minX + pts.tr.x, y: extent.minY + pts.tr.y)), forKey: "inputTopRight")
        filter.setValue(CIVector(cgPoint: CGPoint(x: extent.minX + pts.br.x, y: extent.minY + pts.br.y)), forKey: "inputBottomRight")
        filter.setValue(CIVector(cgPoint: CGPoint(x: extent.minX + pts.bl.x, y: extent.minY + pts.bl.y)), forKey: "inputBottomLeft")
        return filter.outputImage ?? input
    }

    private func applyRotation(to input: CIImage, degreesClockwise: Int) -> CIImage {
        let radians = -CGFloat(degreesClockwise) * .pi / 180.0
        let transformed = input.transformed(by: CGAffineTransform(rotationAngle: radians))
        let shift = CGAffineTransform(translationX: -transformed.extent.minX, y: -transformed.extent.minY)
        return transformed.transformed(by: shift)
    }

    // MARK: - Enhancement Filters

    private func applyFilters(to input: CIImage, adjustments: PageAdjustments) -> CIImage {
        var current = input

        // Shadow lift / document lighting cleanup
        if adjustments.shadowRemoval > 0.01 {
            let shadowFilter = CIFilter.highlightShadowAdjust()
            shadowFilter.inputImage = current
            shadowFilter.shadowAmount = Float(min(1.0, adjustments.shadowRemoval))
            shadowFilter.highlightAmount = 1.0
            if let out = shadowFilter.outputImage {
                current = out
            }
        }

        // Preset color treatment
        switch adjustments.preset {
        case .original:
            break
        case .magicColor:
            if let vib = CIFilter(name: "CIVibrance") {
                vib.setValue(current, forKey: kCIInputImageKey)
                vib.setValue(0.35, forKey: "inputAmount")
                if let out = vib.outputImage { current = out }
            }
        case .grayscale:
            let mono = CIFilter.photoEffectMono()
            mono.inputImage = current
            if let out = mono.outputImage { current = out }
        case .blackAndWhite:
            let noir = CIFilter.colorControls()
            noir.inputImage = current
            noir.saturation = 0.0
            noir.brightness = Float(adjustments.brightness)
            noir.contrast = Float(max(1.2, adjustments.contrast * 1.15))
            if let out = noir.outputImage {
                current = out
            }
            if let matrix = CIFilter(name: "CIColorClamp") {
                matrix.setValue(current, forKey: kCIInputImageKey)
                matrix.setValue(CIVector(x: 0.0, y: 0.0, z: 0.0, w: 0.0), forKey: "inputMinComponents")
                matrix.setValue(CIVector(x: 1.0, y: 1.0, z: 1.0, w: 1.0), forKey: "inputMaxComponents")
                if let out = matrix.outputImage { current = out }
            }
        case .lighten:
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = current
            exp.ev = Float(0.35 * max(0.2, adjustments.shadowRemoval))
            if let out = exp.outputImage { current = out }
        }

        // Color controls (skip duplicate pass for B&W)
        if adjustments.preset != .blackAndWhite {
            let colorControls = CIFilter.colorControls()
            colorControls.inputImage = current
            colorControls.brightness = Float(adjustments.brightness)
            colorControls.contrast = Float(adjustments.contrast)
            if adjustments.preset == .magicColor {
                colorControls.saturation = 1.15
            }
            if let out = colorControls.outputImage { current = out }
        }

        // Sharpness
        if adjustments.sharpness > 0.01 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = current
            sharpen.sharpness = Float(adjustments.sharpness)
            sharpen.radius = 1.6
            if let out = sharpen.outputImage { current = out }
        }

        return current
    }

    // MARK: - Annotation Compositing

    func compositeAnnotations(_ annotations: PageAnnotations, onto baseImage: UIImage) -> UIImage {
        let size = baseImage.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            baseImage.draw(in: CGRect(origin: .zero, size: size))

            // 1. Redactions / Blur boxes
            for redaction in annotations.redactions {
                let rect = CGRect(
                    x: redaction.origin.x * size.width,
                    y: redaction.origin.y * size.height,
                    width: redaction.size.x * size.width,
                    height: redaction.size.y * size.height
                ).standardized.intersection(CGRect(origin: .zero, size: size))
                guard !rect.isNull, rect.width > 1, rect.height > 1 else { continue }

                switch redaction.style {
                case .solidBlack:
                    cg.setFillColor(UIColor.black.cgColor)
                    cg.fill(rect)
                case .blur:
                    if let blurred = blurredCrop(from: baseImage, rect: rect) {
                        cg.saveGState()
                        cg.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 4).cgPath)
                        cg.clip()
                        blurred.draw(in: rect)
                        cg.restoreGState()
                    }
                }
            }

            // 2. Highlighters first (behind pen strokes)
            for stroke in annotations.strokes where stroke.isHighlighter {
                drawStroke(stroke, in: cg, canvasSize: size)
            }

            // 3. Shapes
            for shape in annotations.shapes {
                drawShape(shape, in: cg, canvasSize: size)
            }

            // 4. Pen strokes
            for stroke in annotations.strokes where !stroke.isHighlighter {
                drawStroke(stroke, in: cg, canvasSize: size)
            }

            // 5. Text boxes
            for box in annotations.textBoxes {
                let fontSize = max(12, box.relativeFontSize * size.width)
                let font = UIFont.systemFont(ofSize: fontSize, weight: .semibold)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor(hex: box.colorHex)
                ]
                let nsText = NSString(string: box.text)
                let measured = nsText.boundingRect(
                    with: CGSize(width: size.width * 0.8, height: size.height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: attrs,
                    context: nil
                )
                let padding = fontSize * 0.35
                let boxRect = CGRect(
                    x: box.center.x * size.width - measured.width / 2 - padding,
                    y: box.center.y * size.height - measured.height / 2 - padding * 0.6,
                    width: measured.width + padding * 2,
                    height: measured.height + padding * 1.2
                )
                if let bgHex = box.backgroundHex {
                    cg.saveGState()
                    let path = UIBezierPath(roundedRect: boxRect, cornerRadius: 6)
                    UIColor(hex: bgHex).withAlphaComponent(0.85).setFill()
                    path.fill()
                    cg.restoreGState()
                }
                nsText.draw(in: boxRect.insetBy(dx: padding, dy: padding * 0.6), withAttributes: attrs)
            }

            // 6. Placed signatures
            for placement in annotations.signatures {
                guard let sigImage = DocumentStorageService.shared.loadSignatureImage(fileName: placement.imageFileName) else {
                    continue
                }
                let w = placement.relativeWidth * size.width
                let h = w * placement.aspectRatio
                let center = CGPoint(x: placement.center.x * size.width, y: placement.center.y * size.height)
                cg.saveGState()
                cg.translateBy(x: center.x, y: center.y)
                cg.rotate(by: CGFloat(placement.rotationDegrees) * .pi / 180.0)
                sigImage.draw(in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
                cg.restoreGState()
            }
        }
    }

    private func blurredCrop(from image: UIImage, rect: CGRect) -> UIImage? {
        guard let cg = image.cgImage, let cropped = cg.cropping(to: rect.integral) else { return nil }
        let ci = CIImage(cgImage: cropped)
        let pixellate = CIFilter.pixellate()
        pixellate.inputImage = ci
        pixellate.scale = Float(max(12, min(rect.width, rect.height) / 5.5))
        guard let output = pixellate.outputImage,
              let resultCG = context.createCGImage(output, from: ci.extent) else {
            return nil
        }
        return UIImage(cgImage: resultCG)
    }

    private func drawStroke(_ stroke: InkStroke, in cg: CGContext, canvasSize: CGSize) {
        guard stroke.points.count >= 2 else { return }
        cg.saveGState()
        cg.setBlendMode(stroke.isHighlighter ? .multiply : .normal)
        cg.setStrokeColor(UIColor(hex: stroke.colorHex).withAlphaComponent(stroke.opacity).cgColor)
        cg.setLineWidth(max(1.5, stroke.relativeLineWidth * canvasSize.width))
        cg.setLineCap(stroke.isHighlighter ? .square : .round)
        cg.setLineJoin(.round)

        let path = CGMutablePath()
        let first = CGPoint(x: stroke.points[0].x * canvasSize.width, y: stroke.points[0].y * canvasSize.height)
        path.move(to: first)
        for pt in stroke.points.dropFirst() {
            path.addLine(to: CGPoint(x: pt.x * canvasSize.width, y: pt.y * canvasSize.height))
        }
        cg.addPath(path)
        cg.strokePath()
        cg.restoreGState()
    }

    private func drawShape(_ shape: ShapeAnnotation, in cg: CGContext, canvasSize: CGSize) {
        let start = CGPoint(x: shape.start.x * canvasSize.width, y: shape.start.y * canvasSize.height)
        let end = CGPoint(x: shape.end.x * canvasSize.width, y: shape.end.y * canvasSize.height)
        let rect = CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        let lineWidth = max(2, shape.relativeLineWidth * canvasSize.width)

        cg.saveGState()
        cg.setStrokeColor(UIColor(hex: shape.colorHex).cgColor)
        cg.setFillColor(UIColor(hex: shape.colorHex).withAlphaComponent(0.18).cgColor)
        cg.setLineWidth(lineWidth)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)

        switch shape.kind {
        case .rectangle:
            if shape.filled { cg.fill(rect) }
            cg.stroke(rect)
        case .ellipse:
            if shape.filled { cg.fillEllipse(in: rect) }
            cg.strokeEllipse(in: rect)
        case .line:
            cg.move(to: start)
            cg.addLine(to: end)
            cg.strokePath()
        case .arrow:
            cg.move(to: start)
            cg.addLine(to: end)
            cg.strokePath()
            let angle = atan2(end.y - start.y, end.x - start.x)
            let headLength = max(14, lineWidth * 4.2)
            let p1 = CGPoint(x: end.x - headLength * cos(angle - .pi / 6), y: end.y - headLength * sin(angle - .pi / 6))
            let p2 = CGPoint(x: end.x - headLength * cos(angle + .pi / 6), y: end.y - headLength * sin(angle + .pi / 6))
            cg.move(to: end)
            cg.addLine(to: p1)
            cg.move(to: end)
            cg.addLine(to: p2)
            cg.strokePath()
        }
        cg.restoreGState()
    }

    // MARK: - Watermark Compositing

    func compositeWatermark(_ config: WatermarkConfig, onto baseImage: UIImage) -> UIImage {
        guard config.isEnabled else { return baseImage }
        let size = baseImage.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true

        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            baseImage.draw(in: CGRect(origin: .zero, size: size))

            let wmImage: UIImage? = config.kind == .image
                ? config.imageFileName.flatMap { DocumentStorageService.shared.loadSignatureImage(fileName: $0) }
                : nil

            let fontSize = max(16, CGFloat(config.relativeSize) * size.width)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                .foregroundColor: UIColor(hex: config.colorHex).withAlphaComponent(config.opacity)
            ]
            let text = NSString(string: config.text.isEmpty ? "DOCLENS" : config.text)
            let textSize = text.size(withAttributes: attrs)
            let radians = CGFloat(config.rotationDegrees) * .pi / 180.0

            func drawStamp(at center: CGPoint) {
                cg.saveGState()
                cg.translateBy(x: center.x, y: center.y)
                cg.rotate(by: radians)
                if let wmImage {
                    let targetW = max(48, CGFloat(config.relativeSize) * size.width * 3.0)
                    let targetH = targetW * (wmImage.size.height / max(1, wmImage.size.width))
                    wmImage.draw(in: CGRect(x: -targetW / 2, y: -targetH / 2, width: targetW, height: targetH), blendMode: .normal, alpha: config.opacity)
                } else {
                    text.draw(at: CGPoint(x: -textSize.width / 2, y: -textSize.height / 2), withAttributes: attrs)
                }
                cg.restoreGState()
            }

            switch config.placement {
            case .tiled:
                let stepX = max(140, (wmImage != nil ? size.width * 0.34 : textSize.width + fontSize * 2.2))
                let stepY = max(120, (wmImage != nil ? size.height * 0.24 : textSize.height + fontSize * 3.2))
                var y: CGFloat = stepY * 0.35
                var row = 0
                while y < size.height + stepY {
                    var x: CGFloat = (row.isMultiple(of: 2) ? 0 : stepX * 0.5)
                    while x < size.width + stepX {
                        drawStamp(at: CGPoint(x: x, y: y))
                        x += stepX
                    }
                    y += stepY
                    row += 1
                }
            case .center:
                drawStamp(at: CGPoint(x: size.width / 2, y: size.height / 2))
            case .bottomRight:
                drawStamp(at: CGPoint(x: size.width * 0.78, y: size.height * 0.88))
            case .topRight:
                drawStamp(at: CGPoint(x: size.width * 0.78, y: size.height * 0.12))
            case .bottomLeft:
                drawStamp(at: CGPoint(x: size.width * 0.22, y: size.height * 0.88))
            }
        }
    }
}
