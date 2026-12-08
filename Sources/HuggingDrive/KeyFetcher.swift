import SwiftUI
import WebKit
import HuggingDriveCore

/// A window onto Hugging Face's own Access Tokens page. The person signs in there, on
/// Hugging Face's page, and chooses "Generate S3 credentials". When the new key pair
/// appears on the page, it is copied into the add-drive form. The app looks only for
/// that key pair; it does not read what is typed into the sign-in form.
struct KeyFetcherSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// The bucket typed into the add-drive form, if it reads as one.
    var bucket: (namespace: String, bucket: String)?
    var onKeys: (_ accessKey: String, _ secretKey: String) -> Void
    @State private var page = URL(string: "https://huggingface.co/settings/tokens")!

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Get keys from Hugging Face").font(.system(size: 16, weight: .semibold))
                Text(steps).font(.system(size: 12.5)).foregroundStyle(.secondary).lineSpacing(2)
                Text("The keys are filled in for you as soon as they appear. If they are not, copy the AWS access key ID and AWS secret access key into the form yourself.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    if let bucket {
                        Button("New Token for \(bucket.bucket)") {
                            page = Drive.tokenFormURL(namespace: bucket.namespace, bucket: bucket.bucket)
                        }
                    }
                    Button("My Tokens") { page = URL(string: "https://huggingface.co/settings/tokens")! }
                }
                .padding(.top, 2)
            }
            .padding(16)
            Divider()
            TokenPage(page: page) { access, secret in onKeys(access, secret); dismiss() }
            Divider()
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }.padding(12)
        }
        .frame(width: 760, height: 700)
    }

    private var steps: String {
        if let bucket {
            return "1. Sign in below.\n2. Click New Token for \(bucket.bucket). The form opens already set to read and write this one bucket: check it and click Create token. You do not need to copy the token.\n3. Click My Tokens, open the new token's ⋮ menu and choose Generate S3 credentials."
        }
        return "1. Sign in below.\n2. Create a token that may read and write your bucket. For a fine-grained token, select the bucket (or its organization and resource group) and give it write access.\n3. Open the token's ⋮ menu and choose Generate S3 credentials."
    }
}

struct TokenPage: NSViewRepresentable {
    var page: URL
    var onKeys: (String, String) -> Void

    /// Finds an S3 key pair shown on the page: an id starting HFAK and the secret shown with
    /// it. Returns nothing until both are present. A page holds other long values too (hidden
    /// form fields, tokens), so only values the person can see count, and of those the one
    /// that sits closest to the id on the page is taken as its secret.
    static let finder = """
    (() => {
      const text = e => (e.value || (e.children.length ? '' : e.textContent) || '').trim();
      const visible = e => e.type !== 'hidden' && e.getClientRects().length > 0
        && getComputedStyle(e).visibility !== 'hidden';
      const shown = [...document.querySelectorAll('input, textarea, code, pre, span, div, p, td')].filter(visible);
      const idElement = shown.find(e => /^HFAK[A-Za-z0-9]{8,}$/.test(text(e)));
      if (!idElement) return null;
      const id = text(idElement);
      const looksSecret = v => v !== id && !v.startsWith('HFAK') && !v.startsWith('hf_')
        && /^[A-Za-z0-9+\\/=_-]{24,}$/.test(v);
      // Walk up from the id; the first enclosing block that also shows a secret-like value wins.
      for (let box = idElement.parentElement; box; box = box.parentElement) {
        const found = shown.filter(e => box.contains(e) && looksSecret(text(e)));
        const values = [...new Set(found.map(text))];
        if (values.length === 1) return JSON.stringify({ id, secret: values[0] });
        if (values.length > 1) return null;   // cannot tell which is the secret: leave it to the person
      }
      return null;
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
        context.coordinator.asked = page
        view.load(URLRequest(url: page))
        context.coordinator.watch(view)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.asked != page else { return }
        context.coordinator.asked = page
        view.load(URLRequest(url: page))
    }
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) { coordinator.timer?.invalidate() }

    @MainActor final class Coordinator {
        var timer: Timer?
        var asked: URL?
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
