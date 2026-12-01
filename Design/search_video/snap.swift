// Renders HTML pages to transparent PNGs of an exact pixel size with WebKit (1 CSS px = 1 image px).
// usage: swift snap.swift jobs.txt     (lines: <htmlPath>\t<pngPath>\t<width>\t<height>)
import AppKit
import WebKit

let jobs: [(String, String, Int, Int)] = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
    .split(separator: "\n").map { line in
        let p = line.split(separator: "\t").map(String.init)
        return (p[0], p[1], Int(p[2])!, Int(p[3])!)
    }

final class Snapper: NSObject, WKNavigationDelegate {
    var index = 0
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
    let web = WKWebView(frame: .init(x: 0, y: 0, width: 100, height: 100))

    override init() {
        super.init()
        web.setValue(false, forKey: "drawsBackground")
        web.navigationDelegate = self
        window.contentView = web
    }

    func next() {
        guard index < jobs.count else { exit(0) }
        let (html, _, w, h) = jobs[index]
        window.setContentSize(.init(width: w, height: h))
        web.setFrameSize(.init(width: w, height: h))
        web.loadFileURL(URL(fileURLWithPath: html), allowingReadAccessTo: URL(fileURLWithPath: "/"))
    }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
        let (_, out, w, h) = jobs[index]
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            let config = WKSnapshotConfiguration()
            config.rect = .init(x: 0, y: 0, width: w, height: h)
            config.snapshotWidth = NSNumber(value: Double(w) / (NSScreen.main?.backingScaleFactor ?? 1))
            view.takeSnapshot(with: config) { image, error in
                guard let image, let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                    fatalError("snapshot failed: \(String(describing: error))")
                }
                let rep = NSBitmapImageRep(cgImage: cg)
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
                print("rendered \(out) \(cg.width)x\(cg.height)")
                self.index += 1
                self.next()
            }
        }
    }
}

let snapper = Snapper()
snapper.next()
RunLoop.main.run()
