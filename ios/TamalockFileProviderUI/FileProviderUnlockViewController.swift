import FileProvider
import FileProviderUI
import TamalockCore
import TamalockGlassUI
import SwiftUI
import UIKit

/// Thin iOS Files File Provider UI host delegating to `TamalockGlassUI.InlineFilesUnlockView`.
final class FileProviderUnlockViewController: FPUIActionExtensionViewController {
    private var hostingController: UIHostingController<InlineFilesUnlockView>?

    override func prepare(forError error: Error) {
        presentInlineUnlock()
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
        presentInlineUnlock()
    }

    private func presentInlineUnlock() {
        guard let boxId = extensionContext.domainIdentifier?.rawValue else {
            extensionContext.cancelRequest(
                withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError)
            )
            return
        }

        let rootView = InlineFilesUnlockView(
            boxId: boxId,
            subtitle: "Unlock in Files",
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

        let host = UIHostingController(rootView: rootView)
        host.view.backgroundColor = .clear
        view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        self.hostingController = host
    }
}
