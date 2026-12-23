import AppKit
import FileProvider
import FileProviderUI
import TamalockCore
import TamalockGlassUI
import SwiftUI

/// Thin macOS Finder File Provider UI host delegating to `TamalockGlassUI.InlineFilesUnlockView`.
final class MacFileProviderUnlockViewController: FPUIActionExtensionViewController {
    override func prepare(forError error: Error) {
        presentUnlock()
    }

    override func prepare(
        forAction actionIdentifier: String,
        itemIdentifiers: [NSFileProviderItemIdentifier]
    ) {
        if actionIdentifier == "com.aokazenozomi.tamalock.lockBox",
           let boxId = extensionContext.domainIdentifier?.rawValue {
            FileProviderDomainSync.shared.notifyBoxLocked(boxId: boxId) { [weak self] in
                DispatchQueue.main.async {
                    self?.extensionContext.completeRequest()
                }
            }
            return
        }
        presentUnlock()
    }

    private func presentUnlock() {
        guard let boxId = extensionContext.domainIdentifier?.rawValue else {
            extensionContext.cancelRequest(
                withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
            )
            return
        }

        let rootView = InlineFilesUnlockView(
            boxId: boxId,
            subtitle: "Unlock in Finder",
            onUnlocked: { [weak self] boxName in
                FileProviderDomainSync.shared.signalBoxChanged(boxId: boxId, boxName: boxName)
                VaultDarwinNotifier.postVaultStateChanged()
                self?.extensionContext.completeRequest()
            },
            onCancel: { [weak self] in
                self?.extensionContext.cancelRequest(
                    withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
                )
            }
        )
        let host = NSHostingView(rootView: rootView)
        host.frame = NSRect(x: 0, y: 0, width: 420, height: 320)
        self.view = host
    }
}
