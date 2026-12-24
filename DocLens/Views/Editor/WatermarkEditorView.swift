import SwiftUI
import PhotosUI

/// Configures custom text or image watermarks (tiled diagonal grid or corner placement).
struct WatermarkEditorView: View {
    @Environment(\.dismiss) private var dismiss

    let previewBaseImage: UIImage
    @State private var config: WatermarkConfig
    let onApply: (WatermarkConfig) -> Void

    @State private var selectedPhoto: PhotosPickerItem?

    init(previewBaseImage: UIImage, initialConfig: WatermarkConfig, onApply: @escaping (WatermarkConfig) -> Void) {
        self.previewBaseImage = previewBaseImage.resized(maxLongEdge: 900)
        self._config = State(initialValue: initialConfig)
        self.onApply = onApply
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Live Watermark Preview
                let rendered = ImageProcessingService.shared.compositeWatermark(config, onto: previewBaseImage)
                ZStack {
                    Color(.systemGroupedBackground)
                    Image(uiImage: rendered)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                        .padding(16)
                }
                .frame(maxHeight: 340)

                // Settings Form
                Form {
                    Section {
                        Toggle("Enable Watermark", isOn: $config.isEnabled)
                            .tint(DocLensTheme.primary)
                    }

                    if config.isEnabled {
                        Section("Content") {
                            Picker("Type", selection: $config.kind) {
                                Text("Text").tag(WatermarkConfig.Kind.text)
                                Text("Image / Logo").tag(WatermarkConfig.Kind.image)
                            }
                            .pickerStyle(.segmented)

                            if config.kind == .text {
                                TextField("Watermark text", text: $config.text)
                                HStack(spacing: 12) {
                                    Text("Color")
                                    Spacer()
                                    ForEach(DocLensTheme.inkPalette, id: \.self) { hex in
                                        Circle()
                                            .fill(Color(hex: hex))
                                            .frame(width: 24, height: 24)
                                            .overlay(
                                                Circle()
                                                    .stroke(DocLensTheme.primary, lineWidth: config.colorHex == hex ? 2.5 : 0)
                                                    .padding(-3)
                                            )
                                            .onTapGesture {
                                                config.colorHex = hex
                                                HapticService.selection()
                                            }
                                    }
                                }
                            } else {
                                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                    Label(
                                        config.imageFileName == nil ? "Choose Watermark Image" : "Change Watermark Image",
                                        systemImage: "photo.badge.plus"
                                    )
                                }
                            }
                        }

                        Section("Layout & Style") {
                            Picker("Placement", selection: $config.placement) {
                                ForEach(WatermarkConfig.Placement.allCases) { place in
                                    Text(place.displayName).tag(place)
                                }
                            }

                            VStack(alignment: .leading) {
                                HStack {
                                    Text("Opacity")
                                    Spacer()
                                    Text("\(Int(config.opacity * 100))%")
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $config.opacity, in: 0.05...0.75)
                                    .tint(DocLensTheme.primary)
                            }

                            VStack(alignment: .leading) {
                                HStack {
                                    Text("Size")
                                    Spacer()
                                    Text("\(Int(config.relativeSize * 1000))%")
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $config.relativeSize, in: 0.03...0.14)
                                    .tint(DocLensTheme.primary)
                            }

                            VStack(alignment: .leading) {
                                HStack {
                                    Text("Angle")
                                    Spacer()
                                    Text("\(Int(config.rotationDegrees))°")
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: $config.rotationDegrees, in: -60...60, step: 5)
                                    .tint(DocLensTheme.primary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Watermark")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        onApply(config)
                        HapticService.notify(.success)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let fileName = try? DocumentStorageService.shared.saveWatermarkImage(image) {
                        config.imageFileName = fileName
                        config.kind = .image
                    }
                }
            }
        }
    }
}
