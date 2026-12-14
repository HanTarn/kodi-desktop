// Sprite loading and the animation table.

import AppKit
import CoreGraphics
import ImageIO

let kCanvasW: CGFloat = 160      // the canvas in points at size 1.0
let kCanvasH: CGFloat = 128
let kArtDensity: CGFloat = 1.25  // frame PNG pixels per canvas point: every frame is 200 x 160 px
let kFootPad: CGFloat = 4 / kArtDensity   // between the paws and the bottom of the canvas

/// Folders that may hold the art: the app bundle's Resources, or next to the executable.
func resourceDirectories() -> [URL] {
    var dirs: [URL] = []
    if let res = Bundle.main.resourceURL { dirs.append(res) }
    dirs.append(URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent())
    return dirs
}

func loadCGImage(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

final class Frame {
    let image: CGImage
    let w: Int
    let h: Int
    let alpha: [UInt8]           // row 0 = top of the image, used for click hit-testing

    init(image: CGImage) {
        self.image = image
        let width = image.width
        let height = image.height
        w = width
        h = height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        rgba.withUnsafeMutableBytes { raw in
            if let ctx = CGContext(data: raw.baseAddress, width: width, height: height,
                                   bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
        }
        var a = [UInt8](repeating: 0, count: width * height)
        for i in 0..<(width * height) { a[i] = rgba[i * 4 + 3] }
        alpha = a
    }

    private var scaled: CGImage?
    private var scaledW = 0
    private var scaledH = 0

    /// The frame resampled once to exactly w x h device pixels, so it can be drawn 1:1
    /// without being filtered again every frame (which blurs it and makes it shimmer).
    func image(pixelsWide pw: Int, high ph: Int) -> CGImage {
        if let s = scaled, scaledW == pw, scaledH == ph { return s }
        let space = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard pw > 0, ph > 0,
              let ctx = CGContext(data: nil, width: pw, height: ph, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: pw, height: ph))
        let result = ctx.makeImage() ?? image
        scaled = result
        scaledW = pw
        scaledH = ph
        return result
    }

    func alphaAt(x: Int, yFromTop: Int) -> UInt8 {
        if x < 0 || x >= w || yFromTop < 0 || yFromTop >= h { return 0 }
        return alpha[yFromTop * w + x]
    }
}

final class SpriteBank {
    private(set) var sheets: [String: [Frame]] = [:]

    init() {
        let dirs = resourceDirectories()
        for name in ["idle", "walk", "run", "sit", "spin", "sleep", "jump", "play", "stretch"] {
            for dir in dirs {
                var list: [Frame] = []
                var i = 0
                while let img = loadCGImage(dir.appendingPathComponent("frames/\(name)_\(i).png")) {
                    list.append(Frame(image: img))
                    i += 1
                }
                if !list.isEmpty { sheets[name] = list; break }
            }
        }
    }

    var isEmpty: Bool { return sheets.isEmpty }

    func frame(_ sheet: String, _ index: Int) -> Frame? {
        guard let list = sheets[sheet], !list.isEmpty else { return nil }
        return list[min(max(index, 0), list.count - 1)]
    }
}

// MARK: - Animations

struct Anim {
    let sheet: String
    let frames: [Int]
    let fps: Double
    let loops: Bool
    let facesRight: Bool      // which way the artwork faces before mirroring
}

func A(_ sheet: String, _ frames: [Int], _ fps: Double, loop: Bool, right: Bool) -> Anim {
    return Anim(sheet: sheet, frames: frames, fps: fps, loops: loop, facesRight: right)
}

// All artwork faces right. Idle frames 2-3 have the eyes closed (used for blinking);
// sit 5 and 6 are sit 3 and 4 with the eyes closed.
let ANIMS: [String: Anim] = [
    // Holds each pose about a second, so standing still looks calm rather than twitchy.
    "idle":       A("idle",    [0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 4, 4, 4, 4, 5, 5, 5, 5, 4, 4, 4, 4],
                                                                     4,   loop: true,  right: true),
    "blink":      A("idle",    [1, 2, 3, 3, 2, 1, 0],                14,  loop: false, right: true),
    "content":    A("idle",    [6, 7, 7, 6, 2, 3, 3, 2],             3,   loop: true,  right: true),
    "walk":       A("walk",    [0, 1, 2, 3, 4, 5, 6, 7],             10,  loop: true,  right: true),
    "run":        A("run",     [0, 1, 2, 3, 4, 5, 6, 7],             15,  loop: true,  right: true),
    "sitDown":    A("sit",     [0, 1, 2, 3],                         9,   loop: false, right: true),
    "sit":        A("sit",     [3, 4, 3, 3, 4, 4, 3, 4],             2.5, loop: true,  right: true),
    "sitBlinkA":  A("sit",     [5, 5, 3],                            10,  loop: false, right: true),
    "sitBlinkB":  A("sit",     [6, 6, 4],                            10,  loop: false, right: true),
    "sitContent": A("sit",     [6],                                  1,   loop: true,  right: true),   // eyes shut, enjoying it
    "standUp":    A("sit",     [3, 2, 1, 0],                         10,  loop: false, right: true),
    "spin":       A("spin",    [1, 2, 3, 4, 5, 6],                   11,  loop: false, right: true),   // one full turn, ending facing front
    "lieDown":    A("sleep",   [0, 1, 2],                            5,   loop: false, right: true),
    "sleep":      A("sleep",   [2, 3, 4, 5, 4, 3],                   1.6, loop: true,  right: true),
    "wake":       A("sleep",   [5, 1, 6, 7, 7],                      6,   loop: false, right: true),
    "crouch":     A("jump",    [5, 0],                               12,  loop: false, right: true),   // wind up, then squat
    "air":        A("jump",    [1, 2, 3, 4],                         0,   loop: true,  right: true),
    "land":       A("jump",    [5, 6, 7],                            11,  loop: false, right: true),
    "held":       A("jump",    [1, 1, 2, 1],                         3,   loop: true,  right: true),
    "playBow":    A("play",    [1, 2, 3, 2, 3, 2, 1],                8,   loop: false, right: true),
    "happy":      A("play",    [7, 6, 5, 4, 5, 6, 7],                9,   loop: false, right: true),
    "stretch":    A("stretch", [1, 2, 3, 4, 3, 4, 5, 6, 7],          6,   loop: false, right: true),
]

