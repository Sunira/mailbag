import SwiftUI
import WebKit

extension CardID.Kind: Identifiable {
    var id: Self { self }
}

/// The site's register page inside Mailbag, with the card's ID filled in.
/// The user checks it and submits; signing in happens once, since the default
/// website data store keeps cookies between launches. The site's own Register
/// button is the only big button here: marking the card is a small toolbar
/// action, and the banner points to it once the form has been sent.
struct RegisterSheet: View {
    let kind: CardID.Kind
    let postcardID: String
    /// The front scan, attached for sites whose form takes a photo (Cardzilla).
    let frontImageData: Data?
    let markRegistered: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var fill: RegisterForm.FillState = .loading
    @State private var photoAttached = false
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            RegisterWebView(url: kind.registerURL, postcardID: postcardID, frontImageData: frontImageData, fill: $fill, photoAttached: $photoAttached, submitted: $submitted)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top, spacing: 0) { banner }
                .navigationTitle(kind.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .mailbagFont(.label)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Mark registered") {
                            markRegistered()
                            dismiss()
                        }
                        .mailbagFont(.label)
                        .accessibilityHint("Marks this card as registered in Mailbag and closes the page")
                    }
                }
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let text = bannerText {
            Text(text)
                .mailbagFont(.caption)
                .foregroundStyle(fill == .filled || submitted ? Palette.success : Palette.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(Palette.paper)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var bannerText: String? {
        if submitted { return "Sent. Once \(kind.title) confirms it, tap Mark registered." }
        guard !postcardID.isEmpty else { return nil }
        switch fill {
        case .loading: return nil
        case .filled where photoAttached: return "\(postcardID) and the front scan are filled in. Check them, then submit."
        case .filled: return "\(postcardID) is filled in. Check it, then submit."
        case .notFound: return "Sign in if asked. The ID is copied, so you can paste it if it isn’t filled in."
        }
    }
}

private struct RegisterWebView: UIViewRepresentable {
    let url: URL
    let postcardID: String
    let frontImageData: Data?
    @Binding var fill: RegisterForm.FillState
    @Binding var photoAttached: Bool
    @Binding var submitted: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()  // persistent, so the sign-in sticks
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: RegisterWebView

        init(_ parent: RegisterWebView) { self.parent = parent }

        // A form sent after we filled the ID is the register form (sign-in happens before
        // the form ever loads), so that's when to point at Mark registered.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .formSubmitted, parent.fill == .filled {
                parent.submitted = true
            }
            return .allow
        }

        // Every page that finishes loading gets a try, so it still works after
        // the site sends the user through its sign-in page and back.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard !parent.postcardID.isEmpty, parent.fill != .filled else { return }
            webView.evaluateJavaScript(RegisterForm.fillScript(for: parent.postcardID)) { [weak self] result, _ in
                guard let self else { return }
                let filled = (result as? Bool) == true
                self.parent.fill = filled ? .filled : .notFound
                if filled { self.attachPhoto(in: webView) }
            }
        }

        private func attachPhoto(in webView: WKWebView) {
            guard let data = parent.frontImageData else { return }
            let filename = "\(parent.postcardID).jpg"
            Task { [weak self] in
                // Re-encoded smaller off the main actor, so the upload and the script stay light.
                let base64 = await Task.detached(priority: .userInitiated) { () -> String? in
                    guard let image = UIImage(data: data) else { return nil }
                    return ImageProcessing.storageData(for: image, maxDimension: RegisterForm.photoMaxDimension)?
                        .base64EncodedString()
                }.value
                guard let base64 else { return }
                let result = try? await webView.evaluateJavaScript(RegisterForm.attachScript(base64JPEG: base64, filename: filename))
                self?.parent.photoAttached = (result as? Bool) == true
            }
        }
    }
}

/// The page script, kept pure so it can be tested.
enum RegisterForm {
    enum FillState: Equatable { case loading, filled, notFound }

    /// JavaScript that fills the register form and returns true, or returns false.
    ///
    /// Postcrossing splits the ID into two fields (checked 2026-10-25): `#receive_country_code`
    /// for "DE" and `#receive_number` for "1234567". Cardzilla takes the whole ID in
    /// `#id_full_number`. If a site changes its form, it falls back to a field whose name,
    /// id, placeholder or label mentions a postcard ID, and never one in a form with a
    /// password field, so a sign-in page is left alone.
    static func fillScript(for postcardID: String) -> String {
        let (country, number) = split(postcardID)
        return """
        (function(value, country, number) {
          const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
          const put = (field, text) => {
            setter.call(field, text);
            field.dispatchEvent(new Event('input', { bubbles: true }));
            field.dispatchEvent(new Event('change', { bubbles: true }));
          };
          const countryField = document.getElementById('receive_country_code');
          const numberField = document.getElementById('receive_number');
          if (countryField && numberField && country && number) {
            put(countryField, country);
            put(numberField, number);
            numberField.focus();
            return true;
          }
          const fullNumberField = document.getElementById('id_full_number');
          if (fullNumberField) {
            put(fullNumberField, value);
            fullNumberField.focus();
            return true;
          }
          const hint = /postcard|card[_ -]?id|^id$|^code$|postcard_?code/i;
          const skip = /user|login|email|search|name|pass/i;
          const fields = Array.from(document.querySelectorAll('input')).filter(input => {
            const type = (input.getAttribute('type') || 'text').toLowerCase();
            if (!['text', 'search', ''].includes(type)) return false;
            if (input.offsetParent === null || input.disabled || input.readOnly) return false;
            if (input.form && input.form.querySelector('input[type=password]')) return false;
            const label = input.labels && input.labels[0] ? input.labels[0].textContent : '';
            const words = [input.name, input.id, input.placeholder, input.getAttribute('aria-label'), label];
            if (words.some(word => word && skip.test(word) && !/postcard/i.test(word))) return false;
            return words.some(word => word && hint.test(word.trim()));
          });
          const field = fields[0];
          if (!field) return false;
          put(field, value);
          field.focus();
          return true;
        })(\(jsonString(postcardID)), \(jsonString(country)), \(jsonString(number)));
        """
    }

    /// "DE-1234567" → ("DE", "1234567"), for forms that ask for the two parts separately.
    /// Only Postcrossing IDs split; anything else gives empty parts.
    static func split(_ postcardID: String) -> (country: String, number: String) {
        guard CardID.kind(of: postcardID) == .postcrossing else { return ("", "") }
        let parts = postcardID.uppercased().split(separator: "-", maxSplits: 1)
        return (String(parts[0]), String(parts[1]))
    }

    /// Long edge of the photo sent with the register form.
    static let photoMaxDimension: CGFloat = 1600

    /// JavaScript that puts a JPEG into the form's photo field and returns true, or
    /// returns false when there's none. Cardzilla's is `#id_image` (checked 2026-10-25);
    /// Postcrossing's register form has no photo field.
    static func attachScript(base64JPEG: String, filename: String) -> String {
        """
        (function(base64, name) {
          const input = document.getElementById('id_image');
          if (!input || input.type !== 'file' || input.files.length > 0) return false;
          const bytes = Uint8Array.from(atob(base64), c => c.charCodeAt(0));
          const transfer = new DataTransfer();
          transfer.items.add(new File([bytes], name, { type: 'image/jpeg' }));
          input.files = transfer.files;
          input.dispatchEvent(new Event('input', { bubbles: true }));
          input.dispatchEvent(new Event('change', { bubbles: true }));
          return input.files.length > 0;
        })(\(jsonString(base64JPEG)), \(jsonString(filename)));
        """
    }

    /// A JavaScript string literal for the ID, safely escaped.
    static func jsonString(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
