import SwiftUI
import VisionKit

/// Native VisionKit `VNDocumentCameraViewController` bridge for Apple's built-in scanner sheet.
struct DocumentCameraRepresentable: UIViewControllerRepresentable {
    let onScanCompleted: ([UIImage]) -> Void
    let onCancel: () -> Void
    var onError: ((Error) -> Void)?

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCameraRepresentable

        init(parent: DocumentCameraRepresentable) {
            self.parent = parent
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            var images: [UIImage] = []
            for idx in 0..<scan.pageCount {
                images.append(scan.imageOfPage(at: idx))
            }
            parent.onScanCompleted(images)
        }

        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            parent.onCancel()
        }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.onError?(error)
        }
    }
}
