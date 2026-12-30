import Flutter
import TamalockCore
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Purge any stale shared session keys, redact/evict File Provider domains,
    // and wipe orphaned temp plaintext from a prior crash / Jetsam kill.
    FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains()
    ApplePlatformBridge.purgeAllTempStaging()
    PrivacyOverlay.shared.install()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func applicationWillTerminate(_ application: UIApplication) {
    FileProviderDomainSync.shared.lockAndRedactAllRegisteredDomains(waitForCompletion: true)
    ApplePlatformBridge.purgeAllTempStaging()
    super.applicationWillTerminate(application)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let platformRegistrar = engineBridge.pluginRegistry.registrar(forPlugin: "ApplePlatformBridge") {
      ApplePlatformBridge.register(with: platformRegistrar)
    }
  }
}
