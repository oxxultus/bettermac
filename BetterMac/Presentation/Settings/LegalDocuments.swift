import SwiftUI
import WebKit

enum LegalDocument: String, Identifiable {
    case privacy, terms

    var id: String { rawValue }
    var title: String { self == .privacy ? "개인정보 처리방침" : "이용약관" }
    var file: URL? { Bundle.main.url(forResource: rawValue, withExtension: "html") }
}

struct LegalSheet: View {
    let document: LegalDocument
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            if let file = document.file {
                OfflineDocument(file: file)
            } else {
                ContentUnavailableView("문서를 열 수 없습니다", systemImage: "doc",
                                       description: Text("앱에 포함된 문서를 찾지 못했습니다."))
            }
            Divider()
            HStack {
                Label("앱에 포함된 문서 · 외부 링크는 브라우저에서 열립니다.", systemImage: "doc.text")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(14)
        }
        .frame(width: 610, height: 550)
    }
}

private struct OfflineDocument: NSViewRepresentable {
    let file: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        view.loadFileURL(file, allowingReadAccessTo: file.deletingLastPathComponent())
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { return decisionHandler(.cancel) }
            if url.isFileURL, [LegalDocument.privacy.file?.path, LegalDocument.terms.file?.path].contains(url.path) {
                return decisionHandler(.allow)
            }
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, url.scheme == "https" {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
