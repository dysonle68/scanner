import SwiftUI

/// Interactive image filter & enhancement studio with instant presets
/// (Original, Magic Color, B&W, Grayscale, Lighten) and fine-tuning sliders.
struct FilterEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let baseImage: UIImage
    @State private var adjustments: PageAdjustments
    let onApply: (PageAdjustments) -> Void

    @State private var previewImage: UIImage
    @State private var presetThumbnails: [ImageFilterPreset: UIImage] = [:]
    @State private var showFineTune = false

    private let previewBase: UIImage

    init(baseImage: UIImage, initialAdjustments: PageAdjustments, onApply: @escaping (PageAdjustments) -> Void) {
        self.baseImage = baseImage
        let scaled = baseImage.resized(maxLongEdge: 1200)
        self.previewBase = scaled
        self._adjustments = State(initialValue: initialAdjustments)
        self._previewImage = State(initialValue: ImageProcessingService.shared.processImage(scaled, adjustments: initialAdjustments))
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Live preview area
                ZStack {
                    Color(.systemGroupedBackground)
                    Image(uiImage: previewImage)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                        .padding(18)
                }

                // Controls panel
                VStack(spacing: 16) {
                    // Instant Preset Strip
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(ImageFilterPreset.allCases) { preset in
                                let isSelected = adjustments.preset == preset
                                Button {
                                    adjustments = preset.defaultAdjustments
                                    refreshPreview()
                                    HapticService.selection()
                                } label: {
                                    VStack(spacing: 6) {
                                        Group {
                                            if let thumb = presetThumbnails[preset] {
                                                Image(uiImage: thumb)
                                                    .resizable()
                                                    .scaledToFill()
                                            } else {
                                                Image(systemName: preset.iconName)
                                                    .font(.title3)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .frame(width: 64, height: 78)
                                        .background(Color(.tertiarySystemGroupedBackground))
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8)
                                                .stroke(isSelected ? DocLensTheme.primary : Color.clear, lineWidth: 2.5)
                                        )
                                        Text(preset.displayName)
                                            .font(.caption2.weight(isSelected ? .bold : .medium))
                                            .foregroundStyle(isSelected ? DocLensTheme.primary : .primary)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal)
                    }

                    // Toggle Fine-Tuning Sliders
                    DisclosureGroup("Fine-Tune Adjustments", isExpanded: $showFineTune) {
                        VStack(spacing: 10) {
                            sliderRow(title: "Brightness", icon: "sun.max", value: $adjustments.brightness, range: -0.4...0.4)
                            sliderRow(title: "Contrast", icon: "circle.lefthalf.filled", value: $adjustments.contrast, range: 0.6...1.9)
                            sliderRow(title: "Sharpness", icon: "triangle", value: $adjustments.sharpness, range: 0.0...1.6)
                            sliderRow(title: "Shadow Cleanup", icon: "wand.and.rays", value: $adjustments.shadowRemoval, range: 0.0...1.0)
                        }
                        .padding(.top, 8)
                    }
                    .font(.subheadline.weight(.semibold))
                    .tint(DocLensTheme.primary)
                    .padding(.horizontal)
                }
                .padding(.vertical, 14)
                .background(Color(.secondarySystemGroupedBackground))
            }
            .navigationTitle("Enhance Filter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(adjustments)
                        HapticService.notify(.success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                generatePresetThumbnails()
            }
        }
    }

    private func sliderRow(title: String, icon: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(title)
                .font(.caption)
                .frame(width: 98, alignment: .leading)
            Slider(value: value, in: range)
                .tint(DocLensTheme.primary)
                .onChange(of: value.wrappedValue) { _, _ in
                    refreshPreview()
                }
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }

    private func refreshPreview() {
        let current = adjustments
        let source = previewBase
        previewImage = ImageProcessingService.shared.processImage(source, adjustments: current)
    }

    private func generatePresetThumbnails() {
        var thumbs: [ImageFilterPreset: UIImage] = [:]
        for preset in ImageFilterPreset.allCases {
            thumbs[preset] = ImageProcessingService.shared.renderPresetThumbnail(previewBase, preset: preset)
        }
        presetThumbnails = thumbs
    }
}
