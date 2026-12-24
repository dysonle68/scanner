import SwiftUI

/// Async thumbnail view backed by `DocumentStorageService`'s NSCache + ImageIO downsampling.
/// Supports both plain and AES-GCM encrypted vaulted pages seamlessly.
struct DocumentThumbnailView: View {
    let page: ScanPage?
    let isVaulted: Bool
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    Color(.tertiarySystemGroupedBackground)
                    Image(systemName: isVaulted ? "lock.doc" : "doc.text")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .task(id: "\(page?.id.uuidString ?? "nil")_\(isVaulted)_\(page?.rotationDegrees ?? 0)_\(page?.adjustments.preset.rawValue ?? "")") {
            guard let page else {
                image = nil
                return
            }
            let vaulted = isVaulted
            let loaded = await Task.detached(priority: .userInitiated) {
                DocumentStorageService.shared.loadThumbnail(for: page, isVaulted: vaulted)
            }.value
            image = loaded
        }
    }
}
