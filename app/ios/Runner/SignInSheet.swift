// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import AuthenticationServices
import Flutter
import UIKit

final class SignInSheet: NSObject, ASWebAuthenticationPresentationContextProviding {
  private var session: ASWebAuthenticationSession?

  func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "com.excelano.unitempo/sign-in-sheet", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard call.method == "authenticate",
          let arguments = call.arguments as? [String: String],
          let url = arguments["url"].flatMap(URL.init(string:)),
          let scheme = arguments["callbackScheme"]
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        self?.authenticate(url, scheme, result)
      }
  }

  private func authenticate(_ url: URL, _ scheme: String, _ result: @escaping FlutterResult) {
    let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) {
      [weak self] callback, error in
      DispatchQueue.main.async {
        self?.session = nil
        if let callback {
          result(callback.absoluteString)
        } else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
          result(FlutterError(code: "cancelled", message: nil, details: nil))
        } else {
          result(FlutterError(code: "failed", message: error?.localizedDescription, details: nil))
        }
      }
    }
    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = true
    self.session = session
    if !session.start() {
      self.session = nil
      result(FlutterError(code: "failed", message: "The sign-in sheet did not open.", details: nil))
    }
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
  }
}
