import Cocoa
import FlutterMacOS
import TamalockCore

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationDidFinishLaunching(_ notification: Notification) {
    // Purge any stale shared session keys, redact/evict File Provider domains,
    // and wipe orphaned temp plaintext from a prior crash / force-quit.
    FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains()
    ApplePlatformBridgeMac.purgeAllTempStaging()
    super.applicationDidFinishLaunching(notification)
  }

  override func applicationWillTerminate(_ notification: Notification) {
    FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains(waitForCompletion: true)
    ApplePlatformBridgeMac.purgeAllTempStaging()
    super.applicationWillTerminate(notification)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
