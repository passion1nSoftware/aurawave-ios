import SwiftUI
import WebKit

/// Native WKWebView wrapper configured for inline & off-screen background audio inside AuraWave.
struct YouTubePlayerWebView: UIViewRepresentable {
    @Binding var currentURL: URL
    @Binding var pageTitle: String
    let onPlaybackDetected: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true

        // Prevent YouTube mobile web JS from pausing playback when the screen locks
        let keepAliveScript = """
        (function() {
          try {
            Object.defineProperty(document, 'hidden', { get: function() { return false; } });
            Object.defineProperty(document, 'visibilityState', { get: function() { return 'visible'; } });
            document.addEventListener('visibilitychange', function(e) {
              e.stopImmediatePropagation();
            }, true);
            window.addEventListener('pagehide', function(e) {
              e.stopImmediatePropagation();
            }, true);
          } catch (e) {}
        })();
        """
        let userScript = WKUserScript(source: keepAliveScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(userScript)

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.6 Mobile/15E148 Safari/604.1"
        webView.load(URLRequest(url: currentURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if uiView.url?.absoluteString != currentURL.absoluteString && context.coordinator.lastRequestedURL != currentURL {
            context.coordinator.lastRequestedURL = currentURL
            uiView.load(URLRequest(url: currentURL))
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: YouTubePlayerWebView
        var lastRequestedURL: URL?

        init(_ parent: YouTubePlayerWebView) {
            self.parent = parent
            self.lastRequestedURL = parent.currentURL
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            let title = webView.title ?? "Online Music"
            DispatchQueue.main.async {
                self.parent.pageTitle = title
                if let loaded = webView.url {
                    self.parent.currentURL = loaded
                    self.lastRequestedURL = loaded
                }
                if title.lowercased().contains("youtube") && title != "YouTube" {
                    self.parent.onPlaybackDetected(title)
                }
            }
        }
    }
}

struct OnlineMusicView: View {
    @EnvironmentObject var audio: AuraAudioManager
    @State private var searchQuery: String = ""
    @State private var webURL: URL = URL(string: "https://m.youtube.com")!
    @State private var currentPageTitle: String = "YouTube Music"
    @State private var showBookmarks: Bool = false

    private let waveQuickPills: [(String, Double)] = [
        ("40Hz Gamma", 40), ("10Hz Alpha", 10), ("6Hz Theta", 6), ("2.5Hz Delta", 2.5)
    ]

    var body: some View {
        VStack(spacing: 10) {
            // Search / Paste Link Bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.white.opacity(0.5))
                    TextField("Search song or paste YouTube link...", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.subheadline)
                        .submitLabel(.search)
                        .onSubmit { openSearchOrLink() }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color.white.opacity(0.08))
                .clipShape(Capsule())

                Button("Go") { openSearchOrLink() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.white)
                    .clipShape(Capsule())

                Button {
                    showBookmarks.toggle()
                } label: {
                    Image(systemName: "bookmark.fill")
                        .foregroundColor(showBookmarks ? .yellow : .white)
                        .padding(9)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Circle())
                }
            }
            .padding(.horizontal, 16)

            // Layer Binaural Wave Strip + Save Bookmark
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        audio.addOnlineBookmark(title: currentPageTitle, urlString: webURL.absoluteString)
                    } label: {
                        Label("Save Song", systemImage: "star.fill")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.yellow.opacity(0.24))
                            .foregroundColor(Color(red: 1.0, green: 0.91, blue: 0.65))
                            .clipShape(Capsule())
                    }

                    Button(audio.layerWaveWithMusic ? "Wave: ON" : "Wave: OFF") {
                        audio.layerWaveWithMusic.toggle()
                        audio.activateOnlineSession(title: currentPageTitle)
                    }
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(audio.layerWaveWithMusic ? Color.green.opacity(0.32) : Color.white.opacity(0.08))
                    .clipShape(Capsule())

                    ForEach(waveQuickPills, id: \.0) { label, hz in
                        Button("+ \(label)") {
                            audio.layerBeatHz = hz
                            audio.layerWaveWithMusic = true
                            audio.activateOnlineSession(title: currentPageTitle)
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background((audio.layerWaveWithMusic && audio.layerBeatHz == hz) ? Color.cyan.opacity(0.3) : Color.white.opacity(0.08))
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 16)
            }

            if showBookmarks {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(audio.onlineBookmarks) { bm in
                            HStack {
                                Button {
                                    if let u = URL(string: bm.urlString) {
                                        webURL = u
                                        showBookmarks = false
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(bm.title)
                                            .font(.subheadline.bold())
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                        Text(bm.urlString)
                                            .font(.caption2)
                                            .foregroundColor(.white.opacity(0.5))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                Button {
                                    audio.removeOnlineBookmark(bm)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundColor(.red.opacity(0.75))
                                        .padding(6)
                                }
                            }
                            .padding(12)
                            .glassCard()
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 150)
                }
            } else {
                YouTubePlayerWebView(currentURL: $webURL, pageTitle: $currentPageTitle) { title in
                    audio.activateOnlineSession(title: title)
                }
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1)
                )
                .padding(.horizontal, 12)
                .padding(.bottom, 92)
            }
        }
        .onAppear { applyPendingSearchIfNeeded() }
        .onChange(of: audio.pendingOnlineSearch) { _ in applyPendingSearchIfNeeded() }
    }

    private func applyPendingSearchIfNeeded() {
        let q = audio.pendingOnlineSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searchQuery = q
        audio.pendingOnlineSearch = ""
        openSearchOrLink()
    }

    private func openSearchOrLink() {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        if q.lowercased().hasPrefix("http://") || q.lowercased().hasPrefix("https://"),
           let direct = URL(string: q) {
            webURL = direct
        } else if let encoded = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                  let searchURL = URL(string: "https://m.youtube.com/results?search_query=\(encoded)") {
            webURL = searchURL
        }
        showBookmarks = false
    }
}
