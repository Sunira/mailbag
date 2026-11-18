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
            RegisterWebView(url: kind.registerURL, postcardID: postcardID, fillsID: true, frontImageData: frontImageData, fill: $fill, photoAttached: $photoAttached, submitted: $submitted)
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

/// Postcrossing's upload page for a card that's still travelling, inside Mailbag, with
/// the front scan attached. Postcrossing only lets the sender add a picture until the
/// card is registered, and only the sender sees it until then. The user presses the
/// site's own Upload button; signing in is shared with the register page.
struct UploadPhotoSheet: View {
    let url: URL
    let postcardID: String
    let frontImageData: Data?

    @Environment(\.dismiss) private var dismiss
    @State private var fill: RegisterForm.FillState = .loading
    @State private var photoAttached = false
    @State private var submitted = false

    var body: some View {
        NavigationStack {
            RegisterWebView(url: url, postcardID: postcardID, fillsID: false, frontImageData: frontImageData, fill: $fill, photoAttached: $photoAttached, submitted: $submitted)
                .ignoresSafeArea(edges: .bottom)
                .safeAreaInset(edge: .top, spacing: 0) { banner }
                .navigationTitle("Upload to Postcrossing")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .mailbagFont(.label)
                    }
                }
        }
    }

    @ViewBuilder
    private var banner: some View {
        if let text = bannerText {
            Text(text)
                .mailbagFont(.caption)
                .foregroundStyle(photoAttached || submitted ? Palette.success : Palette.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.vertical, 10)
                .background(Palette.paper)
                .accessibilityAddTraits(.updatesFrequently)
        }
    }

    private var bannerText: String? {
        if submitted { return "Sent. Only you can see it on \(postcardID) until the card arrives." }
        if photoAttached { return "The front scan is attached to \(postcardID). Check it, then upload." }
        switch fill {
        case .loading, .filled: return nil
        case .notFound: return "Sign in if asked. If the scan isn’t attached, choose the photo yourself."
        }
    }
}

private struct RegisterWebView: UIViewRepresentable {
    let url: URL
    let postcardID: String
    /// False for the upload page, which already knows the card from its address.
    let fillsID: Bool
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

        // A form sent after we filled the ID (or attached the scan, on the upload page) is
        // the form we meant (sign-in happens before it ever loads), so that's when to say so.
        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .formSubmitted,
               parent.fillsID ? parent.fill == .filled : parent.photoAttached {
                parent.submitted = true
            }
            return .allow
        }

        // Every page that finishes loading gets a try, so it still works after
        // the site sends the user through its sign-in page and back.
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // Only the site we opened gets the ID or the scan, never a page a link led to.
            guard RegisterForm.isSameSite(webView.url, as: parent.url) else { return }
            guard parent.fillsID else {
                if !parent.photoAttached, !parent.submitted { attachPhoto(in: webView) }
                return
            }
            guard !parent.postcardID.isEmpty, parent.fill != .filled else { return }
            webView.evaluateJavaScript(RegisterForm.fillScript(for: parent.postcardID)) { [weak self] result, _ in
                guard let self else { return }
                let filled = (result as? Bool) == true
                self.parent.fill = filled ? .filled : .notFound
                if filled { self.attachPhoto(in: webView) }
            }
        }

        private func attachPhoto(in webView: WKWebView) {
            let site = parent.url
            guard let data = parent.frontImageData else {
                if !parent.fillsID { parent.fill = .notFound }
                return
            }
            let filename = "\(parent.postcardID).jpg"
            Task { [weak self] in
                // Re-encoded smaller off the main actor, so the upload and the script stay light.
                let base64 = await Task.detached(priority: .userInitiated) { () -> String? in
                    guard let image = UIImage(data: data) else { return nil }
                    return ImageProcessing.storageData(for: image, maxDimension: RegisterForm.photoMaxDimension)?
                        .base64EncodedString()
                }.value
                // The page may have moved on while the scan was being prepared.
                guard let self, let base64, RegisterForm.isSameSite(webView.url, as: site) else { return }
                let result = try? await webView.evaluateJavaScript(RegisterForm.attachScript(base64JPEG: base64, filename: filename))
                let attached = (result as? Bool) == true
                self.parent.photoAttached = attached
                if !self.parent.fillsID { self.parent.fill = attached ? .filled : .notFound }
            }
        }
    }
}

/// The page script, kept pure so it can be tested.
enum RegisterForm {
    enum FillState: Equatable { case loading, filled, notFound }

    /// Whether `page` is on the same site as `start` (the register or upload page we
    /// opened), including its subdomains, e.g. www.postcrossing.com and postcrossing.com.
    /// Pure, so it's tested.
    static func isSameSite(_ page: URL?, as start: URL) -> Bool {
        guard let host = page?.host()?.lowercased(), page?.scheme == "https",
              let startHost = start.host()?.lowercased() else { return false }
        func site(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
        let base = site(startHost)
        return site(host) == base || host.hasSuffix("." + base)
    }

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
    /// Postcrossing's register form has no photo field; its travelling-card upload page has
    /// `#upload_traveling_postcard_file` (checked 2026-11-16). Otherwise it takes the page's
    /// one image file field, never one in a
    /// form with a password field. File fields are often hidden behind a styled button,
    /// so visibility isn't checked.
    static func attachScript(base64JPEG: String, filename: String) -> String {
        """
        (function(base64, name) {
          let input = document.getElementById('id_image') || document.getElementById('upload_traveling_postcard_file');
          if (!input || input.type !== 'file') {
            const fields = Array.from(document.querySelectorAll('input[type=file]')).filter(field => {
              if (field.disabled) return false;
              if (field.form && field.form.querySelector('input[type=password]')) return false;
              const accept = (field.getAttribute('accept') || '').toLowerCase();
              return accept === '' || /image|jpe?g/.test(accept);
            });
            if (fields.length !== 1) return false;
            input = fields[0];
          }
          if (input.files.length > 0) return false;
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
