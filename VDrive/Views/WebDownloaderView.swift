import SwiftUI
import WebKit

final class WebBrowserModel: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandler {
    @Published var urlString: String = "https://www.google.com"
    @Published var pageTitle: String = "Web"
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var detectedVideos: [DetectedWebVideo] = []
    @Published var statusBanner: String?

    let webView: WKWebView

    var mainVideo: DetectedWebVideo? {
        detectedVideos.max(by: { $0.score < $1.score })
    }

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let ucc = WKUserContentController()
        let js = Self.snifferScript
        ucc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        config.userContentController = ucc

        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init()
        ucc.add(self, name: "vdriveVideo")
        webView.navigationDelegate = self
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 15_8 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.6 Mobile/15E148 Safari/604.1"
        load(urlString)
    }

    func load(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let target: URL?
        if trimmed.contains(".") && !trimmed.contains(" ") {
            let withScheme = trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") ? trimmed : "https://\(trimmed)"
            target = URL(string: withScheme)
        } else {
            let q = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
            target = URL(string: "https://www.google.com/search?q=\(q)")
        }
        guard let url = target else { return }
        detectedVideos = []
        webView.load(URLRequest(url: url))
    }

    func rescan() {
        webView.evaluateJavaScript("window.__vdriveScan && window.__vdriveScan();", completionHandler: nil)
    }

    func downloadVideo(_ video: DetectedWebVideo, using dl: FastDownloadManager) {
        let pageURL = webView.url?.absoluteString ?? urlString
        let ua = webView.customUserAgent ?? ""
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let cookieHeader = cookies
                .filter { cookie in
                    guard let host = URL(string: video.url)?.host else { return false }
                    return host.hasSuffix(cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")

            var headers: [String: String] = [
                "Referer": pageURL,
                "User-Agent": ua
            ]
            if !cookieHeader.isEmpty {
                headers["Cookie"] = cookieHeader
            }

            let rawTitle = self.pageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTitle = rawTitle.isEmpty ? "web_video" : rawTitle.replacingOccurrences(of: "/", with: "_")
            let ext = video.isHLS ? "ts" : ((URL(string: video.url)?.pathExtension).flatMap { $0.isEmpty ? nil : $0 } ?? "mp4")
            let fileName = "\(safeTitle.prefix(48)).\(ext)"

            Task { @MainActor in
                dl.enqueueHTTPDownload(title: safeTitle, fileName: fileName, urlString: video.url, headers: headers)
                self.statusBanner = "Downloading in Live tab"
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                    self.statusBanner = nil
                }
            }
        }
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
        detectedVideos = []
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        urlString = webView.url?.absoluteString ?? urlString
        pageTitle = webView.title ?? "Web"
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
        rescan()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        isLoading = false
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any],
              let url = dict["url"] as? String,
              url.hasPrefix("http") else { return }

        let width = (dict["width"] as? NSNumber)?.intValue ?? 0
        let height = (dict["height"] as? NSNumber)?.intValue ?? 0
        let duration = (dict["duration"] as? NSNumber)?.doubleValue ?? 0
        let isHLS = url.lowercased().contains(".m3u8") || ((dict["mime"] as? String)?.lowercased().contains("mpegurl") ?? false)
        let title = (dict["title"] as? String) ?? pageTitle

        let item = DetectedWebVideo(
            id: url,
            url: url,
            title: title,
            width: width,
            height: height,
            duration: duration.isFinite ? duration : 0,
            isHLS: isHLS
        )

        if let idx = detectedVideos.firstIndex(where: { $0.url == url }) {
            if item.score > detectedVideos[idx].score {
                detectedVideos[idx] = item
            }
        } else {
            detectedVideos.append(item)
        }
    }

    private static let snifferScript = """
    (function() {
        if (window.__vdriveHooked) return;
        window.__vdriveHooked = true;

        function post(url, w, h, d, mime) {
            if (!url || typeof url !== 'string') return;
            if (url.startsWith('blob:') || url.startsWith('data:')) return;
            try {
                window.webkit.messageHandlers.vdriveVideo.postMessage({
                    url: url, width: w || 0, height: h || 0, duration: d || 0, mime: mime || '', title: document.title || ''
                });
            } catch (e) {}
        }

        function looksLikeVideo(u, mime) {
            var low = (u || '').toLowerCase();
            var m = (mime || '').toLowerCase();
            if (m.indexOf('video/') === 0 || m.indexOf('mpegurl') !== -1) return true;
            return /\\.(mp4|m3u8|webm|mov|mkv|ts)(\\?|#|$)/.test(low);
        }

        window.__vdriveScan = function() {
            var vids = document.querySelectorAll('video');
            for (var i = 0; i < vids.length; i++) {
                var v = vids[i];
                var u = v.currentSrc || v.src;
                if (u) post(u, v.videoWidth, v.videoHeight, v.duration, '');
                var srcs = v.querySelectorAll('source');
                for (var j = 0; j < srcs.length; j++) {
                    if (srcs[j].src) post(srcs[j].src, v.videoWidth, v.videoHeight, v.duration, srcs[j].type);
                }
            }
            var og = document.querySelector('meta[property="og:video"], meta[property="og:video:secure_url"]');
            if (og && og.content) post(og.content, 1280, 720, 0, '');
        };

        var origPlay = HTMLMediaElement.prototype.play;
        HTMLMediaElement.prototype.play = function() {
            var u = this.currentSrc || this.src;
            if (u) post(u, this.videoWidth, this.videoHeight, this.duration, '');
            setTimeout(window.__vdriveScan, 600);
            return origPlay.apply(this, arguments);
        };

        var origFetch = window.fetch;
        if (origFetch) {
            window.fetch = function(input, init) {
                var reqUrl = typeof input === 'string' ? input : (input && input.url ? input.url : '');
                if (looksLikeVideo(reqUrl, '')) post(reqUrl, 0, 0, 0, '');
                return origFetch.apply(this, arguments).then(function(resp) {
                    try {
                        var ct = resp.headers && resp.headers.get('content-type');
                        if (looksLikeVideo(resp.url || reqUrl, ct)) post(resp.url || reqUrl, 0, 0, 0, ct);
                    } catch (e) {}
                    return resp;
                });
            };
        }

        var origOpen = XMLHttpRequest.prototype.open;
        XMLHttpRequest.prototype.open = function(method, url) {
            if (looksLikeVideo(url, '')) post(url, 0, 0, 0, '');
            return origOpen.apply(this, arguments);
        };

        setInterval(window.__vdriveScan, 2500);
    })();
    """
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct WebDownloaderView: View {
    @StateObject private var browser = WebBrowserModel()
    @ObservedObject var dl: FastDownloadManager
    @State private var showAllDetected = false

    var body: some View {
        VStack(spacing: 0) {
            // Compact address bar
            HStack(spacing: 8) {
                Button { browser.webView.goBack() } label: {
                    Image(systemName: "chevron.left")
                        .foregroundColor(browser.canGoBack ? VDriveTheme.textPrimary : VDriveTheme.textDim)
                }
                .disabled(!browser.canGoBack)

                TextField("Search or enter website URL...", text: $browser.urlString)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .darkInput()
                    .onSubmit { browser.load(browser.urlString) }

                Button {
                    if browser.isLoading {
                        browser.webView.stopLoading()
                    } else {
                        browser.webView.reload()
                    }
                } label: {
                    Image(systemName: browser.isLoading ? "xmark" : "arrow.clockwise")
                        .foregroundColor(VDriveTheme.accent)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(VDriveTheme.surface)

            WebViewContainer(webView: browser.webView)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let main = browser.mainVideo {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(browser.statusBanner ?? "Main Video Ready")
                            .font(.caption.bold())
                            .foregroundColor(VDriveTheme.success)
                        Text(main.resolutionLabel)
                            .font(.caption2)
                            .foregroundColor(VDriveTheme.textDim)
                    }
                    Spacer()

                    if browser.detectedVideos.count > 1 {
                        Button("All (\(browser.detectedVideos.count))") {
                            showAllDetected = true
                        }
                        .font(.caption.bold())
                        .foregroundColor(VDriveTheme.textPrimary)
                    }

                    Button {
                        browser.downloadVideo(main, using: dl)
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle.fill")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(VDriveTheme.accent))
                            .foregroundColor(.black)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(VDriveTheme.surface)
                .overlay(Rectangle().fill(VDriveTheme.border).frame(height: 0.6), alignment: .top)
            }
        }
        .sheet(isPresented: $showAllDetected) {
            NavigationView {
                List(browser.detectedVideos.sorted { $0.score > $1.score }) { vid in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(vid.resolutionLabel)
                                .font(.subheadline.bold())
                            Text(vid.url)
                                .font(.caption2)
                                .foregroundColor(VDriveTheme.textDim)
                                .lineLimit(2)
                        }
                        Spacer()
                        Button("Download") {
                            browser.downloadVideo(vid, using: dl)
                            showAllDetected = false
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(VDriveTheme.accent)
                    }
                }
                .navigationTitle("Detected Videos")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showAllDetected = false }
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
