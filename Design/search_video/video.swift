// App Store search-result video (3:2): the header's sky and logo, with fried shrimp flying in and getting
// knocked away by obstacles that pop up, like the title screen (TitleScene in ebiFly/Views/TitleView.swift).
// 30fps, 10 s, seamless loop (everything is periodic in T). Drawn with CoreGraphics, encoded with AVAssetWriter.
//
// usage: swift video.swift <spritesDir> <outDir> [--stills]
import AVFoundation
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
let spritesDir = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])
let stillsOnly = args.contains("--stills")
let fontURL = spritesDir.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appendingPathComponent("fonts/DelaGothicOne-Regular.ttf")

let W = 3840, H = 2560
let fps = 30
let T = 10.0
let frames = Int(T) * fps
let INK = CGColor(srgbRed: 0x3a / 255, green: 0x24 / 255, blue: 0x18 / 255, alpha: 1)

// MARK: sprites

struct Sprite {
    let image: CGImage
    var w: CGFloat { CGFloat(image.width) }
    var h: CGFloat { CGFloat(image.height) }
    var head = CGPoint.zero, tail = CGPoint.zero
}

func load(_ name: String) -> Sprite {
    let url = spritesDir.appendingPathComponent("\(name).png")
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fatalError("missing \(url.path)")
    }
    return Sprite(image: img)
}

let meta = try! JSONSerialization.jsonObject(with: Data(contentsOf: spritesDir.appendingPathComponent("sprites.json"))) as! [String: [String: Any]]
func shrimpSprite(_ name: String) -> Sprite {
    var s = load(name)
    let m = meta[name]!
    let hd = m["head"] as! [Double], tl = m["tail"] as! [Double]
    s.head = CGPoint(x: hd[0], y: hd[1])
    s.tail = CGPoint(x: tl[0], y: tl[1])
    return s
}

let copyLayer = load("copy"), bird = load("bird"), plane = load("plane"), star = load("star")
let drop = load("oil-drop"), cloud = load("cloud"), moon = load("moon")

CTFontManagerRegisterFontsForURL(fontURL as CFURL, .process, nil)
let pon = CTFontCreateWithName("DelaGothicOne-Regular" as CFString, 150, nil)

// MARK: helpers (top-left origin, y down; positive angles turn clockwise)

func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(max(x, a), b) }
func easeOut(_ x: Double) -> Double { 1 - (1 - x) * (1 - x) }
func mod(_ x: Double, _ m: Double) -> Double { let r = x.truncatingRemainder(dividingBy: m); return r < 0 ? r + m : r }
func hash(_ n: Int) -> Double { // deterministic 0..1
    var x = UInt64(truncatingIfNeeded: n) &* 0x9E3779B97F4A7C15
    x ^= x >> 31; x = x &* 0xBF58476D1CE4E5B9; x ^= x >> 29
    return Double(x % 10_000) / 10_000
}
func dir(_ deg: Double) -> CGPoint { // heading in degrees, 0 = up, 90 = right
    let a = deg * .pi / 180
    return CGPoint(x: sin(a), y: -cos(a))
}
func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
func * (a: CGPoint, k: Double) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
func rotate(_ p: CGPoint, _ a: Double) -> CGPoint { CGPoint(x: p.x * cos(a) - p.y * sin(a), y: p.x * sin(a) + p.y * cos(a)) }

/// Draws `s` with its point `anchor` (sprite px) at `p`, scaled and turned around that point.
func draw(_ ctx: CGContext, _ s: Sprite, at p: CGPoint, anchor: CGPoint? = nil, scale: Double, angle: Double = 0,
          alpha: Double = 1, flip: Bool = false) {
    guard alpha > 0.001, scale > 0.001 else { return }
    let a = anchor ?? CGPoint(x: s.w / 2, y: s.h / 2)
    ctx.saveGState()
    ctx.translateBy(x: p.x, y: p.y)
    ctx.rotate(by: angle)
    ctx.scaleBy(x: flip ? -scale : scale, y: scale)
    ctx.setAlpha(alpha)
    // the context is flipped to y-down, so flip the image back upright inside its rect
    ctx.translateBy(x: -a.x, y: -a.y + s.h)
    ctx.scaleBy(x: 1, y: -1)
    ctx.draw(s.image, in: CGRect(x: 0, y: 0, width: s.w, height: s.h))
    ctx.restoreGState()
}

// MARK: scene

struct Hit {
    let shrimp: Sprite
    let scale: Double
    let obstacle: Sprite
    let obstacleWidth: Double
    let at: CGPoint          // obstacle centre
    let heading: Double      // degrees
    let time: Double         // moment of impact
    let flip: Bool
    var speed = 1350.0
    var travel = 2700.0      // px flown before the impact (starts off screen)
}

let hits: [Hit] = [
    Hit(shrimp: shrimpSprite("shrimp5-normal"), scale: 0.56, obstacle: bird, obstacleWidth: 330,
        at: CGPoint(x: 600, y: 1960), heading: 58, time: 1.9, flip: true, travel: 1900),
    Hit(shrimp: shrimpSprite("shrimp3-normal"), scale: 0.52, obstacle: bird, obstacleWidth: 300,
        at: CGPoint(x: 2720, y: 2000), heading: -72, time: 4.2, flip: false, travel: 1800),
    Hit(shrimp: shrimpSprite("shrimp4-crown"), scale: 0.52, obstacle: plane, obstacleWidth: 600,
        at: CGPoint(x: 3200, y: 430), heading: -24, time: 6.3, flip: false),
    Hit(shrimp: shrimpSprite("shrimp4-heart"), scale: 0.52, obstacle: bird, obstacleWidth: 300,
        at: CGPoint(x: 470, y: 440), heading: 14, time: 8.6, flip: true),
]

/// A shrimp that only flies by, behind the logo.
struct Pass { let shrimp: Sprite; let scale: Double; let from: CGPoint; let to: CGPoint; let start: Double; let duration: Double }
let passes: [Pass] = [
    Pass(shrimp: shrimpSprite("shrimp3-normal"), scale: 0.34, from: CGPoint(x: 1300, y: 2900), to: CGPoint(x: 2700, y: -500), start: 0.4, duration: 4.4),
    Pass(shrimp: shrimpSprite("shrimp3-normal"), scale: 0.3, from: CGPoint(x: 2500, y: 2900), to: CGPoint(x: 1100, y: -500), start: 5.6, duration: 4.8),
]

let stars: [(Double, Double, Double)] = [(230, 230, 110), (1300, 160, 76), (1820, 330, 60), (2100, 180, 88), (3200, 1000, 70),
                                        (150, 1030, 60), (3700, 1500, 66), (1100, 1900, 54), (3500, 760, 50)]
let clouds: [(Double, Double, Double)] = [(-320, 2200, 1040), (1200, 2330, 760), (2120, 2270, 840), (3000, 2040, 1120)]
let rayCenter = CGPoint(x: 1920, y: 1130)

func background(_ ctx: CGContext, _ t: Double) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    func c(_ hex: Int, _ a: Double = 1) -> CGColor {
        CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
    }
    let sky = CGGradient(colorsSpace: cs, colors: [c(0x2a63c8), c(0x5cc2ff), c(0xbfe8ff), c(0xffe9a8)] as CFArray, locations: [0, 0.5, 0.85, 1])!
    ctx.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: H), options: [])
    let glow = CGGradient(colorsSpace: cs, colors: [c(0xfff3b0, 0.9), c(0xfff3b0, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: rayCenter, startRadius: 0, endCenter: rayCenter, endRadius: 1750, options: [])
    // sunburst, turning one ray-step (18 deg) per loop so it wraps seamlessly
    ctx.setFillColor(c(0xffffff, 0.13))
    let turn = 18 * t / T
    for k in stride(from: 0.0, to: 360, by: 18) {
        let a0 = (k + turn) * .pi / 180, a1 = (k + 9 + turn) * .pi / 180
        ctx.move(to: rayCenter)
        ctx.addLine(to: CGPoint(x: rayCenter.x + 4600 * cos(a0), y: rayCenter.y + 4600 * sin(a0)))
        ctx.addLine(to: CGPoint(x: rayCenter.x + 4600 * cos(a1), y: rayCenter.y + 4600 * sin(a1)))
        ctx.closePath()
    }
    ctx.fillPath()
    for (i, (x, y, z)) in stars.enumerated() {
        let tw = 1 + 0.18 * sin(2 * .pi * (t / T * Double(2 + i % 3) + hash(i)))
        draw(ctx, star, at: CGPoint(x: x, y: y), scale: z / star.w * tw, angle: 0.25 * sin(2 * .pi * (t / T + hash(i + 50))))
    }
    draw(ctx, moon, at: CGPoint(x: 3600, y: 300), scale: 300 / moon.w, angle: 0.08 * sin(2 * .pi * t / T * 2))
    for (i, (x, y, w)) in clouds.enumerated() {
        let dx = 46 * sin(2 * .pi * (t / T * Double(1 + i % 2) + hash(i + 9)))
        draw(ctx, cloud, at: CGPoint(x: x + w / 2 + dx, y: y + w * 0.28), scale: w / cloud.w)
    }
}

/// Where a shrimp's sprite centre is for its head to be at `head` while pointing along `angle`.
func centre(_ s: Sprite, scale: Double, head: CGPoint, angle: Double) -> CGPoint {
    let off = rotate(CGPoint(x: s.head.x - s.w / 2, y: s.head.y - s.h / 2) * scale, angle)
    return head - off
}

func tailTip(_ s: Sprite, scale: Double, centre c: CGPoint, angle: Double) -> CGPoint {
    c + rotate(CGPoint(x: s.tail.x - s.w / 2, y: s.tail.y - s.h / 2) * scale, angle)
}

func wiggle(_ t: Double) -> Double { 0.06 * sin(2 * .pi * t / 1.25) }

/// Oil drops falling off the tail every 0.16 s, for a shrimp whose pose at time `te` is `pose(te)` (nil = not flying).
func trail(_ ctx: CGContext, _ s: Sprite, scale: Double, seed: Int, from start: Double, now: Double, until end: Double,
           pose: (Double) -> (CGPoint, Double)) {
    var k = Int(ceil((max(start, now - 0.6) - start) / 0.16))
    while true {
        let te = start + Double(k) * 0.16
        if te > now || te > end { break }
        let age = (now - te) / 0.6
        let (c, a) = pose(te)
        let side = (hash(seed * 1000 + k) - 0.5) * 40 * Double(s.w) / 124 * scale
        let p = tailTip(s, scale: scale, centre: c, angle: a) + rotate(CGPoint(x: side, y: 0), a)
        draw(ctx, drop, at: p, scale: 0.32 * (1 - 0.6 * age), angle: a + .pi, alpha: 1 - age)
        k += 1
    }
}

func flyer(_ ctx: CGContext, _ h: Hit, _ t: Double, _ idx: Int) {
    let d = dir(h.heading)
    let reach = h.obstacleWidth * 0.36 + 60 * h.scale * 4 * 0.9 // head stops this far from the obstacle centre
    let contact = h.at - d * reach
    let start = h.time - h.travel / h.speed
    let a0 = h.heading * .pi / 180
    func pose(_ te: Double) -> (CGPoint, Double) {
        let a = a0 + wiggle(te)
        let head = contact - d * (h.speed * (h.time - te))
        return (centre(h.shrimp, scale: h.scale, head: head, angle: a), a)
    }
    // shift time into this flyer's loop so a hit near the end of the loop carries over into its start
    var lt = t
    if lt < start { lt += T }
    trail(ctx, h.shrimp, scale: h.scale, seed: idx, from: start, now: lt, until: h.time, pose: pose)
    if lt < h.time {
        let (c, a) = pose(lt)
        draw(ctx, h.shrimp, at: c, scale: h.scale, angle: a)
        return
    }
    // knocked away: bounce back off the obstacle, a little upward, spinning, shrinking, fading
    let x = (lt - h.time) / 1.0
    guard x <= 1 else { return }
    let (c0, a) = pose(h.time)
    var away = c0 - h.at
    let len = max(1, hypot(away.x, away.y))
    away = away * (1 / len)
    let target = c0 + away * 1700 + CGPoint(x: 0, y: -520)
    let c = c0 + (target - c0) * easeOut(x)
    let spin = (away.x >= 0 ? 1.0 : -1.0) * 4 * .pi * easeOut(x)
    draw(ctx, h.shrimp, at: c, scale: h.scale * (1 - 0.4 * x), angle: a + spin, alpha: 1 - clamp((x - 0.55) / 0.45))
}

func obstacle(_ ctx: CGContext, _ h: Hit, _ t: Double) {
    let pop = h.time - 1.15
    var lt = t
    if lt < pop - 0.5 { lt += T }
    let age = lt - pop
    guard age >= 0, age < 3.0 else { return }
    // the "tap": a ring where it appears
    if age < 0.4 {
        let r = 70 + 260 * easeOut(age / 0.4)
        ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9 * (1 - age / 0.4)))
        ctx.setLineWidth(16)
        ctx.strokeEllipse(in: CGRect(x: h.at.x - r, y: h.at.y - r, width: 2 * r, height: 2 * r))
    }
    let pop1 = age < 0.12 ? 0.1 + 1.05 * age / 0.12 : age < 0.2 ? 1.15 - 0.15 * (age - 0.12) / 0.08 : 1
    let bob = -26 * sin(2 * .pi * age / 1.0)
    // reel from the hit
    let j = lt - h.time
    let jolt = j < 0 ? 0 : j < 0.06 ? 0.35 * j / 0.06 : j < 0.16 ? 0.35 - 0.6 * (j - 0.06) / 0.1 : j < 0.28 ? -0.25 + 0.25 * (j - 0.16) / 0.12 : 0
    let fade = 1 - clamp((age - 2.5) / 0.4)
    draw(ctx, h.obstacle, at: h.at + CGPoint(x: 0, y: bob), scale: h.obstacleWidth / h.obstacle.w * pop1,
         angle: jolt, alpha: fade, flip: h.flip)
}

func burst(_ ctx: CGContext, _ h: Hit, _ t: Double) {
    var lt = t - h.time
    if lt < -1 { lt += T }
    guard lt >= 0, lt < 0.8 else { return }
    let p = h.at - dir(h.heading) * (h.obstacleWidth * 0.3)
    if lt < 0.4 {
        let x = lt / 0.4
        for k in 0..<8 {
            let a = Double(k) / 8 * 2 * .pi
            let q = p + CGPoint(x: cos(a), y: sin(a)) * (230 * easeOut(x))
            draw(ctx, star, at: q, scale: 66 / star.w, angle: .pi * x, alpha: 1 - clamp((x - 0.5) / 0.5))
        }
    }
    // "ポーン！"
    let s = lt < 0.12 ? 0.4 + 0.7 * lt / 0.12 : lt < 0.2 ? 1.1 - 0.1 * (lt - 0.12) / 0.08 : 1
    let rise = lt < 0.2 ? 0 : 110 * (lt - 0.2) / 0.5
    let alpha = 1 - clamp((lt - 0.5) / 0.2)
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: "ポーン！", attributes: [
        kCTFontAttributeName as NSAttributedString.Key: pon, kCTForegroundColorFromContextAttributeName as NSAttributedString.Key: true]))
    let bounds = CTLineGetImageBounds(line, ctx)
    let tw = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
    let cx = clamp(p.x, tw / 2 + 80, Double(W) - tw / 2 - 80)
    ctx.saveGState()
    ctx.translateBy(x: cx, y: p.y - 120 - rise)
    ctx.scaleBy(x: s, y: -s)
    ctx.setAlpha(alpha)
    ctx.textPosition = CGPoint(x: -tw / 2, y: -bounds.midY)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(30)
    ctx.setStrokeColor(INK)
    ctx.setTextDrawingMode(.stroke)
    CTLineDraw(line, ctx)
    ctx.textPosition = CGPoint(x: -tw / 2, y: -bounds.midY)
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
    ctx.setTextDrawingMode(.fill)
    CTLineDraw(line, ctx)
    ctx.restoreGState()
}

func pass(_ ctx: CGContext, _ p: Pass, _ t: Double, _ idx: Int) {
    let d = p.to - p.from
    let a0 = atan2(d.x, -d.y)
    func pose(_ te: Double) -> (CGPoint, Double) {
        let a = a0 + wiggle(te + 0.3)
        let head = p.from + d * ((te - p.start) / p.duration)
        return (centre(p.shrimp, scale: p.scale, head: head, angle: a), a)
    }
    var lt = t
    if lt < p.start { lt += T }
    guard lt <= p.start + p.duration + 0.6 else { return }
    trail(ctx, p.shrimp, scale: p.scale, seed: 100 + idx, from: p.start, now: lt, until: p.start + p.duration, pose: pose)
    if lt <= p.start + p.duration {
        let (c, a) = pose(lt)
        draw(ctx, p.shrimp, at: c, scale: p.scale, angle: a)
    }
}

func frame(_ ctx: CGContext, _ t: Double) {
    background(ctx, t)
    for (i, p) in passes.enumerated() { pass(ctx, p, t, i) }
    draw(ctx, copyLayer, at: CGPoint(x: W / 2, y: H / 2), scale: 1)
    for (i, h) in hits.enumerated() { flyer(ctx, h, t, i) }
    for h in hits { obstacle(ctx, h, t) }
    for h in hits { burst(ctx, h, t) }
}

// MARK: output

func makeContext(_ data: UnsafeMutableRawPointer?, _ w: Int, _ h: Int, _ bpr: Int) -> CGContext {
    let ctx = CGContext(data: data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: bpr,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.interpolationQuality = .high
    return ctx
}

func render(at t: Double) -> CGImage {
    let ctx = makeContext(nil, W, H, 0)
    ctx.translateBy(x: 0, y: CGFloat(H))
    ctx.scaleBy(x: 1, y: -1)
    frame(ctx, t)
    return ctx.makeImage()!
}

try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

if stillsOnly {
    let dirURL = outDir.appendingPathComponent("stills")
    try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
    for t in [0.0, 1.5, 1.95, 2.2, 3.9, 4.3, 6.0, 6.4, 8.3, 8.7, 9.9] {
        let url = dirURL.appendingPathComponent(String(format: "t%04.1f.png", t))
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, render(at: t), nil)
        CGImageDestinationFinalize(dest)
        print(url.path)
    }
    exit(0)
}

struct Output {
    let writer: AVAssetWriter
    let input: AVAssetWriterInput
    let adaptor: AVAssetWriterInputPixelBufferAdaptor
    let w: Int, h: Int
}

func output(_ name: String, _ w: Int, _ h: Int, _ codec: AVVideoCodecType, _ bitrate: Int) -> Output {
    let url = outDir.appendingPathComponent(name)
    try? FileManager.default.removeItem(at: url)
    let writer = try! AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: codec, AVVideoWidthKey: w, AVVideoHeightKey: h,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate, AVVideoExpectedSourceFrameRateKey: fps,
                                          AVVideoMaxKeyFrameIntervalKey: fps],
    ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: w,
        kCVPixelBufferHeightKey as String: h])
    writer.add(input)
    precondition(writer.startWriting(), "\(name): \(String(describing: writer.error))")
    writer.startSession(atSourceTime: .zero)
    return Output(writer: writer, input: input, adaptor: adaptor, w: w, h: h)
}

let outs = [output("search-video-3840x2560.mp4", 3840, 2560, .hevc, 30_000_000),
            output("search-video-1920x1280.mp4", 1920, 1280, .h264, 14_000_000)]

for i in 0..<frames {
    let image = render(at: Double(i) / Double(fps))
    for o in outs {
        while !o.input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, o.adaptor.pixelBufferPool!, &pb)
        let buf = pb!
        CVPixelBufferLockBaseAddress(buf, [])
        let ctx = makeContext(CVPixelBufferGetBaseAddress(buf), o.w, o.h, CVPixelBufferGetBytesPerRow(buf))
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: o.w, height: o.h))
        CVPixelBufferUnlockBaseAddress(buf, [])
        o.adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: CMTimeScale(fps)))
    }
    if i % 30 == 0 { print("frame \(i)/\(frames)") }
}

let group = DispatchGroup()
for o in outs {
    o.input.markAsFinished()
    group.enter()
    o.writer.finishWriting { group.leave() }
}
group.wait()
for o in outs where o.writer.status != .completed { fatalError("\(o.writer.outputURL.lastPathComponent): \(String(describing: o.writer.error))") }
for o in outs { print(o.writer.outputURL.path) }
