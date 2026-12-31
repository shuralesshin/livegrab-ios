import SwiftUI
import WebKit

/// 网页嗅探：内置 WKWebView + JS 钩子，截获 JS 播放器算出来的真实地址
struct WebSniffView: View {
    let initialURL: String
    let onPick: (_ media: String, _ pageURL: String, _ referer: String, _ cookie: String, _ live: Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = SniffModel()
    @State private var address = ""
    @State private var busy = false
    @State private var hint = "在下面打开视频页并点播放，App 会自动截获地址"

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    TextField("输入或粘贴网页地址", text: $address)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onSubmit { load(address) }
                    Button("打开") { load(address) }
                        .buttonStyle(.borderedProminent)
                }
                .padding(12)

                SniffWebView(model: model)
                    .overlay(alignment: .topTrailing) {
                        if model.loading {
                            ProgressView().padding(12)
                        }
                    }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("截获到 \(model.captured.count) 个媒体地址")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(hint)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button("清空") { model.captured.removeAll() }
                            .font(.caption)
                    }
                    .padding(.horizontal, 12)

                    List(model.captured, id: \.self) { url in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kindLabel(url)).font(.caption.weight(.semibold))
                                Text(url)
                                    .font(.system(size: 10, design: .monospaced))
                                    .lineLimit(1)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("下载 / 录制") { pick(url) }
                                .font(.caption)
                                .buttonStyle(.bordered)
                                .disabled(busy)
                        }
                    }
                    .listStyle(.plain)
                    .frame(height: 220)
                }
                .padding(.vertical, 8)
                .background(Color(.secondarySystemGroupedBackground))
            }
            .navigationTitle("网页嗅探")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onAppear {
                address = initialURL
                model.onCaptured = { url in
                    if model.captured.count == 1 {
                        hint = "已截获 \(kindLabel(url)) 地址"
                    }
                }
                if !initialURL.isEmpty { load(initialURL) }
            }
        }
    }

    private func load(_ target: String) {
        var value = target.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return }
        if value.contains("://") && !value.hasPrefix("http") {
            if let range = value.range(of: "http") { value = String(value[range.lowerBound...]) }
        }
        if !value.hasPrefix("http") {
            value = "https://" + value
        }
        guard let url = URL(string: value) else { return }
        address = value
        model.load(url)
    }

    private func kindLabel(_ url: String) -> String {
        let lower = url.lowercased()
        if lower.contains(".m3u8") { return "HLS" }
        if lower.contains(".flv") { return "FLV" }
        if lower.contains(".mp4") { return "MP4" }
        if lower.contains(".webm") { return "WEBM" }
        return "媒体"
    }

    private func pick(_ url: String) {
        busy = true
        Task {
            let pageURL = model.pageURL
            let referer = pageURL.isEmpty ? url : pageURL
            let cookie = await model.cookies(for: url)
            var live = url.lowercased().contains(".flv")
            if url.lowercased().contains(".m3u8"),
               let probe = await PlaylistProber.probe(
                   url: url,
                   headers: ["Referer": referer, "Cookie": cookie]
               ) {
                live = !probe.endList
            }
            await MainActor.run {
                busy = false
                onPick(url, pageURL, referer, cookie, live)
            }
        }
    }
}

// MARK: - WKWebView

private let snifferJS = """
(function () {
  function report(u) {
    try {
      if (!u) return;
      u = String(u);
      if (u.indexOf('blob:') === 0 || u.indexOf('data:') === 0) return;
      window.webkit.messageHandlers.livegrab.postMessage(u);
    } catch (e) {}
  }
  try {
    var of = window.fetch;
    window.fetch = function (input) {
      try { report(typeof input === 'string' ? input : (input && input.url)); } catch (e) {}
      return of.apply(this, arguments);
    };
  } catch (e) {}
  try {
    var oo = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (method, url) {
      try { report(url); } catch (e) {}
      return oo.apply(this, arguments);
    };
  } catch (e) {}
  document.addEventListener('loadedmetadata', function (event) {
    var el = event.target;
    if (el && (el.currentSrc || el.src)) report(el.currentSrc || el.src);
  }, true);
  document.addEventListener('play', function (event) {
    var el = event.target;
    if (el && (el.currentSrc || el.src)) report(el.currentSrc || el.src);
  }, true);
})();
"""

final class SniffModel: NSObject, ObservableObject, WKScriptMessageHandler, WKNavigationDelegate {
    @Published var captured: [String] = []
    @Published var loading = false
    @Published var pageURL = ""
    var onCaptured: ((String) -> Void)?

    weak var webView: WKWebView?

    private let mediaSuffixes = [".m3u8", ".mp4", ".flv", ".webm", ".m4a", ".mp3", ".mov"]
    private let queue = DispatchQueue(label: "livegrab.sniff")

    func load(_ url: URL) {
        webView?.load(URLRequest(url: url))
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String, looksLikeMedia(text) else { return }
        queue.sync {
            if !captured.contains(text) {
                captured.insert(text, at: 0)
                onCaptured?(text)
                Log.shared.info("嗅探到媒体：\(text)")
            }
        }
    }

    private func looksLikeMedia(_ url: String) -> Bool {
        let lower = url.lowercased()
        if lower.hasPrefix("blob:") || lower.hasPrefix("data:") { return false }
        let path = lower.components(separatedBy: "?").first ?? lower
        return mediaSuffixes.contains { path.hasSuffix($0) }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        pageURL = webView.url?.absoluteString ?? ""
        // 兜底：把 DOM 里的 video/source/audio 地址也报上来
        let script = """
        (function(){
          try {
            document.querySelectorAll('video,source,audio').forEach(function(el){
              if (el.src) { window.webkit.messageHandlers.livegrab.postMessage(el.src); }
              if (el.currentSrc) { window.webkit.messageHandlers.livegrab.postMessage(el.currentSrc); }
            });
          } catch (e) {}
        })();
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        Log.shared.warn("嗅探页加载失败：\(error.localizedDescription)")
    }

    // MARK: Cookie

    func cookies(for mediaURL: String) async -> String {
        await withCheckedContinuation { continuation in
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
                let pageHost = URL(string: self.pageURL)?.host ?? ""
                let mediaHost = URL(string: mediaURL)?.host ?? ""
                var result: [String] = []
                for cookie in cookies {
                    let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                    if domain.isEmpty { continue }
                    if pageHost.hasSuffix(domain) || mediaHost.hasSuffix(domain) {
                        result.append("\(cookie.name)=\(cookie.value)")
                    }
                }
                continuation.resume(returning: result.joined(separator: "; "))
            }
        }
    }
}

struct SniffWebView: UIViewRepresentable {
    @ObservedObject var model: SniffModel

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let controller = WKUserContentController()
        controller.addUserScript(
            WKUserScript(source: snifferJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        )
        controller.add(model, name: "livegrab")
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = model
        webView.customUserAgent = Http.desktopUA
        webView.allowsBackForwardNavigationGestures = true
        model.webView = webView
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
