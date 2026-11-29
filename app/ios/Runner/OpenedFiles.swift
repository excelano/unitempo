// Author: David M. Anderson
// Built with AI assistance (Claude, Anthropic)

import Flutter
import Foundation

final class OpenedFiles {
  private var pending: [[String: String]] = []
  private var channel: FlutterMethodChannel?
  private var dartReady = false
  private let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Inbox", isDirectory: true)

  func register(with messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "com.excelano.unitempo/files", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "take" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self.pending)
      self.pending.removeAll()
      self.dartReady = true
    }
    self.channel = channel
  }

  func take(_ urls: [URL]) {
    let items = urls.compactMap(read)
    guard !items.isEmpty else { return }
    if dartReady {
      channel?.invokeMethod("open", arguments: items)
    } else {
      pending += items
    }
  }

  private func read(_ url: URL) -> [String: String]? {
    guard url.isFileURL else { return nil }
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    if url.standardizedFileURL.path.hasPrefix(inbox.standardizedFileURL.path) {
      try? FileManager.default.removeItem(at: url)
    }
    return ["content": text]
  }
}
