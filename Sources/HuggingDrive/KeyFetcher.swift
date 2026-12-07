import SwiftUI
import WebKit

/// A window onto Hugging Face's own Access Tokens page. The person signs in there, on
/// Hugging Face's page, and chooses "Generate S3 credentials". When the new key pair
/// appears on the page, it is copied into the add-drive form. The app looks only for
/// that key pair; it does not read what is typed into the sign-in form.
struct KeyFetcherSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onKeys: (_ accessKey: String, _ secretKey: String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Get keys from Hugging Face").font(.system(size: 16, weight: .semibold))
                Text("1. Sign in below.\n2. If you have no token yet, click Create new token and give it Write access.\n3. Open the token's ⋮ menu and choose Generate S3 credentials.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(2)
                Text("The keys are filled in for you as soon as they appear. If they are not, copy them into the form yourself.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(16)
            Divider()
            TokenPage { access, secret in onKeys(access, secret); dismiss() }
            Divider()
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12)
        }
        .frame(width: 760, height: 680)
    }
}

struct TokenPage: NSViewRepresentable {
    var onKeys: (String, String) -> Void

    /// Finds an S3 key pair shown on the page: an id starting HFAK and, beside it, one
    /// other long secret-like value. Returns nothing until both are present.
    static let finder = """
    (() => {
      const values = [...document.querySelectorAll('input, textarea, code, pre')]
        .map(e => (e.value || e.textContent || '').trim());
      // The id may be plain text or inside an input box.
      const everything = document.body.innerText + ' ' + values.join(' ');
      const ids = everything.match(/HFAK[A-Za-z0-9]{8,}/g) || [];
      if (!ids.length) return null;
      const id = values.find(v => /^HFAK[A-Za-z0-9]{8,}$/.test(v)) || ids[ids.length - 1];
      const secret = values.find(v => v !== id && !v.startsWith('HFAK') && !v.startsWith('hf_')
        && /^[A-Za-z0-9+\\/=_-]{24,}$/.test(v));
      return secret ? JSON.stringify({ id, secret }) : null;
    })()
    """

    static func keys(fromFinderResult result: Any?) -> (String, String)? {
        guard let text = result as? String, let data = text.data(using: .utf8),
              let pair = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let id = pair["id"], let secret = pair["secret"] else { return nil }
        return (id, secret)
    }

    func makeCoordinator() -> Coordinator { Coordinator(onKeys: onKeys) }

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView(frame: .zero)
        view.load(URLRequest(url: URL(string: "https://huggingface.co/settings/tokens")!))
        context.coordinator.watch(view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) { coordinator.timer?.invalidate() }

    @MainActor final class Coordinator {
        var timer: Timer?
        let onKeys: (String, String) -> Void
        init(onKeys: @escaping (String, String) -> Void) { self.onKeys = onKeys }

        func watch(_ view: WKWebView) {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak view] _ in
                Task { @MainActor in
                    guard let self, let view else { return }
                    view.evaluateJavaScript(TokenPage.finder) { result, _ in
                        guard let (access, secret) = TokenPage.keys(fromFinderResult: result) else { return }
                        self.timer?.invalidate()
                        self.onKeys(access, secret)
                    }
                }
            }
        }
    }
}
