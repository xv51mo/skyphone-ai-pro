import SwiftUI
import WebKit
import Vision
import PhotosUI

/// This surface is intentionally separate from live phone control. It never
/// sends remote input or shares the imported screenshot with a service.
@MainActor private final class ChessPracticeBrowser: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    private(set) var loaded = false

    override init() {
        super.init()
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = false
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "ChessPractice") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        } else {
            web.loadHTMLString("<p>Chess assets missing. Rebuild with Scripts/prepare-chess-pro.py.</p>", baseURL: nil)
        }
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded = true }
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url, url.isFileURL || url.absoluteString == "about:blank" else { return .cancel }
        return .allow
    }
    func propose(_ fen: String) async throws {
        _ = try await web.callAsyncJavaScript("window.importRecognizedFEN(fen);", arguments: ["fen": fen], in: nil, contentWorld: .page)
    }
    func stop() { web.evaluateJavaScript("document.getElementById('stop')?.click()", completionHandler: nil) }
}

private struct ChessPracticeWeb: UIViewRepresentable {
    let browser: ChessPracticeBrowser
    func makeUIView(context: Context) -> WKWebView { browser.web }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct ChessPracticePro: View {
    @State private var browser = ChessPracticeBrowser()
    @State private var photo: PhotosPickerItem?
    @State private var status = ""
    @State private var reading = false
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label("Read FEN from image", systemImage: "text.viewfinder")
                        .font(.subheadline.weight(.semibold))
                }.disabled(reading)
                Spacer()
                if reading { ProgressView() }
            }.padding(.horizontal)
            if !status.isEmpty {
                Text(status).font(.caption).foregroundStyle(.secondary).padding(.horizontal)
            }
            ChessPracticeWeb(browser: browser)
        }
        .navigationTitle("Chess Practice")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: photo) {
            guard let photo else { return }
            reading = true
            defer { reading = false }
            do {
                guard let data = try await photo.loadTransferable(type: Data.self), data.count <= 25_000_000 else {
                    status = "Could not read this image (maximum 25 MB)."; return
                }
                let candidate = try await Task.detached(priority: .userInitiated) {
                    try ChessFENOCR.recognize(data)
                }.value
                try Task.checkCancellation()
                guard let candidate else {
                    status = "No unique FEN text found. Use the manual board editor for images of pieces."; return
                }
                try await browser.propose(candidate)
                status = "FEN text recognized. Review it before loading."
            } catch is CancellationError { return }
            catch { status = "Image recognition failed. Use the manual board editor." }
        }
        .onDisappear { browser.stop() }
        .onChange(of: phase) { _, value in if value != .active { browser.stop() } }
    }
}

private enum ChessFENOCR {
    static func recognize(_ data: Data) throws -> String? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(data: data, options: [:]).perform([request])
        let text = (request.results ?? []).compactMap { observation -> String? in
            guard let candidate = observation.topCandidates(1).first, candidate.confidence >= 0.75 else { return nil }
            return candidate.string
        }.joined(separator: " ")
        let pattern = #"(?<![A-Za-z0-9/])(?:[prnbqkPRNBQK1-8]{1,8}/){7}[prnbqkPRNBQK1-8]{1,8}\s+[wb]\s+(?:-|K?Q?k?q?)\s+(?:-|[a-h][36])\s+\d+\s+[1-9]\d*(?!\d)"#
        let regex = try NSRegularExpression(pattern: pattern)
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let candidates = Set(matches.compactMap { match -> String? in
            guard let range = Range(match.range, in: text) else { return nil }
            return text[range].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        })
        return candidates.count == 1 ? candidates.first : nil
    }
}
