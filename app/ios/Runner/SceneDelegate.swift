// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    openedFiles?.take(connectionOptions.urlContexts.map(\.url))
  }

  override func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    super.scene(scene, openURLContexts: URLContexts)
    openedFiles?.take(URLContexts.map(\.url))
  }

  private var openedFiles: OpenedFiles? {
    (UIApplication.shared.delegate as? AppDelegate)?.openedFiles
  }
}
