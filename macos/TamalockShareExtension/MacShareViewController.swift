import AppKit
import TamalockGlassUI
import SwiftUI

/// Thin macOS Share Extension host delegating to `TamalockGlassUI.ShareToTamalockView`.
@objc(MacShareViewController)
final class MacShareViewController: NSViewController {
    override func loadView() {
        let attachments = (extensionContext?.inputItems as? [NSExtensionItem] ?? [])
            .flatMap { $0.attachments ?? [] }

        let rootView = ShareToTamalockView(
            attachments: attachments,
            onDone: { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
            },
            onCancel: { [weak self] in
                self?.extensionContext?.cancelRequest(
                    withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
                )
            }
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: 420, height: 480)
        self.view = hosting
    }
}
