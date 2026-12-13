import Social
import UIKit

/// Collects the link (or text) from the share sheet, drops it into the App
/// Group, and opens the app, which analyzes it on launch or activation.
final class ShareViewController: SLComposeServiceViewController {
    override func isContentValid() -> Bool { true }

    override func didSelectPost() {
        let message = contentText ?? ""
        let group = Bundle.main.object(forInfoDictionaryKey: "AppGroupId") as? String
        let defaults = group.flatMap(UserDefaults.init(suiteName:)) ?? .standard

        var participants = 0
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let attachments = items.compactMap(\.attachments).flatMap { $0 }
        for attachment in attachments
        where attachment.hasItemConformingToTypeIdentifier("public.url") {
            participants += 1
            attachment.loadItem(forTypeIdentifier: "public.url") { item, _ in
                let text = message
                + ((item as? URL)?.absoluteString ?? (item as? String ?? ""))
                + "\n"
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Self.enqueue(text, defaults: defaults)
                }
                if participants == attachments.count { self.finish(defaults: defaults) }
            }
        }

        if attachments.isEmpty || participants == 0 {
            Self.enqueue(message, defaults: defaults)
            finish(defaults: defaults)
        }
    }

    override func configurationItems() -> [Any]! { [] }

    private static func enqueue(_ text: String, defaults: UserDefaults) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        var pending = defaults.stringArray(forKey: "share.pendingTexts") ?? []
        pending.append(value)
        defaults.set(Array(pending.suffix(20)), forKey: "share.pendingTexts")
    }

    private func finish(defaults: UserDefaults) {
        defaults.synchronize()
        DispatchQueue.main.async {
            self.openApp()
            self.extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
        }
    }

    private func openApp() {
        guard let bundleId = Bundle.main.bundleIdentifier else { return }
        let host = bundleId.replacingOccurrences(of: ".ShareExtension", with: "")
        guard let url = URL(string: "sharewithme://import") else { return }
        var responder: UIResponder? = self
        let selector = NSSelectorFromString("openURL:")
        while let current = responder {
            if current.responds(to: selector) {
                current.perform(selector, with: url)
                return
            }
            responder = current.next
        }
        _ = host
    }
}
