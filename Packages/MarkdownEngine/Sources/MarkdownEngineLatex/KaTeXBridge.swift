//
//  KaTeXBridge.swift
//  MarkdownEngineLatex
//
//  Full LaTeX math through KaTeX (bundled, MIT) in an offscreen WKWebView, for
//  formulas SwiftMath cannot parse or would draw wrongly (\boxed, \color,
//  \cancel, …). Rendering is asynchronous: `cached` answers at once from memory,
//  `request` queues the formula and posts `didRender` when its image is ready.
//

import Foundation
import WebKit
import MarkdownEngine
#if os(macOS)
import AppKit
#else
import UIKit
#endif

@MainActor
enum KaTeXBridge {
    nonisolated static let didRender = Notification.Name("MarkdownEngineLatex.katexDidRender")

    nonisolated struct Key: Hashable {
        let latex: String
        let display: Bool
        let fontSize: CGFloat
        let color: String
    }

    private static var cache: [Key: LatexRenderResult] = [:]
    private static var failed: Set<Key> = []
    private static var queue: [Key] = []
    private static var queued: Set<Key> = []
    private static var isPumping = false
    private static var page: Page?

    static func cached(_ key: Key) -> LatexRenderResult? { cache[key] }

    static func request(_ key: Key) {
        guard cache[key] == nil, !failed.contains(key), !queued.contains(key) else { return }
        queued.insert(key)
        queue.append(key)
        pump()
    }

    static func clear() { cache.removeAll(); failed.removeAll() }

    private static func pump() {
        guard !isPumping, !queue.isEmpty else { return }
        isPumping = true
        let key = queue.removeFirst()
        Task { @MainActor in
            let page = self.page ?? Page()
            self.page = page
            if let result = await page.render(key) {
                cache[key] = result
                NotificationCenter.default.post(name: didRender, object: nil)
            } else {
                failed.insert(key)
            }
            queued.remove(key)
            isPumping = false
            pump()
        }
    }

    /// "#rrggbb" for a theme color.
    #if os(macOS)
    nonisolated static func hex(_ color: NSColor) -> String {
        let c = color.usingColorSpace(.sRGB) ?? .black
        return String(format: "#%02x%02x%02x", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
    #else
    nonisolated static func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
    }
    #endif

    /// The offscreen web page that typesets and snapshots formulas.
    private final class Page: NSObject, WKNavigationDelegate {
        private let webView: WKWebView
        private var loaded: [CheckedContinuation<Void, Never>] = []
        private var isLoaded = false
        #if os(macOS)
        private var host: NSWindow?
        #else
        private var host: UIWindow?
        #endif
        private static let canvas = CGSize(width: 4000, height: 1200)

        override init() {
            let config = WKWebViewConfiguration()
            webView = WKWebView(frame: CGRect(origin: .zero, size: Self.canvas), configuration: config)
            super.init()
            webView.navigationDelegate = self
            #if os(macOS)
            webView.setValue(false, forKey: "drawsBackground")
            let window = NSWindow(contentRect: CGRect(x: -30000, y: -30000, width: Self.canvas.width, height: Self.canvas.height),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.backgroundColor = .clear
            window.contentView = webView
            window.orderFrontRegardless()
            host = window
            #else
            webView.isOpaque = false
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                let window = UIWindow(windowScene: scene)
                window.frame = CGRect(x: 0, y: 0, width: Self.canvas.width, height: Self.canvas.height)
                window.windowLevel = UIWindow.Level(rawValue: -1000)
                window.isUserInteractionEnabled = false
                window.backgroundColor = .clear
                webView.frame = window.bounds
                window.addSubview(webView)
                window.isHidden = false
                host = window
            }
            #endif
            if let dir = Bundle.module.url(forResource: "KaTeX", withExtension: nil) {
                webView.loadFileURL(dir.appendingPathComponent("index.html"), allowingReadAccessTo: dir)
            }
        }

        
        
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            let waiting = loaded
            loaded = []
            waiting.forEach { $0.resume() }
        }

        private func waitUntilLoaded() async {
            if isLoaded { return }
            await withCheckedContinuation { loaded.append($0) }
        }

        func render(_ key: Key) async -> LatexRenderResult? {
            await waitUntilLoaded()
            let script = "return await window.renderFormula(latex, display, size, color);"
            let arguments: [String: Any] = ["latex": key.latex, "display": key.display, "size": Double(key.fontSize), "color": key.color]
            let raw: Any?
            do { raw = try await webView.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page) } catch { return nil }
            guard let value = raw,
                  let info = value as? [String: Any],
                  let x = (info["x"] as? NSNumber)?.doubleValue, let y = (info["y"] as? NSNumber)?.doubleValue,
                  let w = (info["w"] as? NSNumber)?.doubleValue, let h = (info["h"] as? NSNumber)?.doubleValue,
                  let baseline = (info["baseline"] as? NSNumber)?.doubleValue,
                  w > 0, h > 0 else { return nil }
            let rect = CGRect(x: floor(x), y: floor(y), width: ceil(w) + 1, height: ceil(h) + 1)
            #if os(macOS)
            let snapshot = WKSnapshotConfiguration()
            snapshot.rect = rect
            snapshot.snapshotWidth = NSNumber(value: Double(rect.width))
            guard let image = try? await webView.takeSnapshot(configuration: snapshot) else { return nil }
            #else
            // A snapshot comes back opaque on iOS; a PDF keeps the background transparent.
            let pdfConfig = WKPDFConfiguration()
            pdfConfig.rect = rect
            guard let data = try? await webView.pdf(configuration: pdfConfig),
                  let provider = CGDataProvider(data: data as CFData),
                  let document = CGPDFDocument(provider),
                  let page = document.page(at: 1) else { return nil }
            let box = page.getBoxRect(.mediaBox)
            guard box.width > 0, box.height > 0 else { return nil }
            let format = UIGraphicsImageRendererFormat.default()
            format.opaque = false
            let image = UIGraphicsImageRenderer(size: rect.size, format: format).image { ctx in
                let cg = ctx.cgContext
                cg.translateBy(x: 0, y: rect.height)
                cg.scaleBy(x: rect.width / box.width, y: -rect.height / box.height)
                cg.drawPDFPage(page)
            }
            #endif
            return LatexRenderResult(image: image, size: rect.size, baselineOffset: CGFloat(baseline))
        }
    }
}

/// Runs `body` on the main actor, from any thread (the engine may render off it).
func onMainActor<T>(_ body: @MainActor () -> T) -> T {
    if Thread.isMainThread { return MainActor.assumeIsolated(body) }
    return DispatchQueue.main.sync { MainActor.assumeIsolated(body) }
}
