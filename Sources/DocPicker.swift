import UIKit
import UniformTypeIdentifiers

/// Presents UIKit's document picker directly. It copies the chosen file into
/// the app's sandbox (asCopy), which avoids SwiftUI fileImporter quirks.
final class DocPicker: NSObject, UIDocumentPickerDelegate {
    static let shared = DocPicker()
    private var onPick: ((URL) -> Void)?

    func present(onPick: @escaping (URL) -> Void) {
        self.onPick = onPick
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        vc.delegate = self
        vc.allowsMultipleSelection = false
        topViewController()?.present(vc, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let cb = onPick
        onPick = nil
        DispatchQueue.main.async { cb?(url) }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onPick = nil
    }

    private func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
        var vc = window?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}
