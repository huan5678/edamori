import MindBridgeCore
import WebKit

/// Sets a LaTeX formula: MindBridgeCore turns it into MathML, WebKit lays
/// that out, and its PDF becomes an SVG like every other vector picture.
///
/// The deprecated WebView on purpose: it works inside our own process.
/// The processes of a WKWebView crash at launch in an App Sandbox without
/// the network entitlement, which this app has no other use for.
@MainActor
final class EquationRenderer: NSObject, WebFrameLoadDelegate {
    struct Picture {
        let svg: Data
        let size: LayoutSize
    }

    private let view: WebView
    private var loaded: CheckedContinuation<Void, Error>?

    override init() {
        view = WebView(frame: CGRect(x: 0, y: 0, width: 2_000, height: 1_000))
        view.preferences = WebPreferences(identifier: "equations")
        view.preferences.isJavaScriptEnabled = false
        view.preferences.privateBrowsingEnabled = true
        view.drawsBackground = false
        super.init()
        view.frameLoadDelegate = self
    }

    /// Black on nothing; topics tint it with the colour of their text.
    func render(_ latex: String, fontSize: Double) async throws -> Picture {
        let math = try MathML.convert(latex: latex)
        // One formula at a time in this view.
        loaded?.resume(throwing: CancellationError())
        loaded = nil
        let page = """
        <!DOCTYPE html><meta charset="utf-8"><style>
        html, body { margin: 0; background: transparent; }
        #box { display: inline-block; padding: 2px; }
        math { font: \(fontSize)px "STIX Two Math", math; color: black; }
        mtext { font-family: "STIX Two Text", "PingFang TC", serif; }
        mtable.left > mtr > mtd { text-align: left; }
        mtable.align > mtr > mtd:nth-child(odd) { text-align: right; padding-right: 0; }
        mtable.align > mtr > mtd:nth-child(even) { text-align: left; padding-left: 0; }
        </style><div id="box">\(math)</div>
        """
        try await withCheckedThrowingContinuation { continuation in
            loaded = continuation
            view.mainFrame.loadHTMLString(page, baseURL: nil)
        }
        try Task.checkCancellation()
        guard let box = view.mainFrameDocument?.getElementById("box")?.boundingBox(), !box.isEmpty,
              box.width < 1_990, box.height < 990 else { throw MathML.Problem(message: "公式太大，請拆成幾個主題") }
        let size = CGSize(width: ceil(box.width), height: ceil(box.height))
        let data = view.mainFrame.frameView.documentView.dataWithPDF(inside: CGRect(origin: .zero, size: size))
        guard let provider = CGDataProvider(data: data as CFData), let sheet = CGPDFDocument(provider)?.page(at: 1)
        else { throw CocoaError(.fileWriteUnknown) }
        // WebKit paints the page white first; topics tint everything that is not clear.
        let svg = try SVGConverter.svg(sheet, title: latex, description: "").split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !($0.hasPrefix("<path d=\"M0 0L") && $0.hasSuffix("Z\" fill=\"#FFFFFF\"/>")) }.joined(separator: "\n")
        return Picture(svg: Data(svg.utf8), size: LayoutSize(width: size.width, height: size.height))
    }

    nonisolated func webView(_ sender: WebView!, didFinishLoadFor frame: WebFrame!) {
        MainActor.assumeIsolated { loaded?.resume(); loaded = nil }
    }

    nonisolated func webView(_ sender: WebView!, didFailLoadWithError error: Error!, for frame: WebFrame!) {
        MainActor.assumeIsolated { loaded?.resume(throwing: error); loaded = nil }
    }
}
