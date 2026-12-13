// Sprite loading and the animation table.

import AppKit
import CoreGraphics
import ImageIO

let kCanvasW: CGFloat = 160      // every frame PNG is 160 x 128 px
let kCanvasH: CGFloat = 128
let kFootPad: CGFloat = 3        // px between the paws and the bottom of the canvas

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

    func alphaAt(x: Int, yFromTop: Int) -> UInt8 {
        if x < 0 || x >= w || yFromTop < 0 || yFromTop >= h { return 0 }
        return alpha[yFromTop * w + x]
    }
}

final class SpriteBank {
    private(set) var sheets: [String: [Frame]] = [:]

    init() {
        let dirs = resourceDirectories()
        for name in ["idle", "blink", "walk", "run", "sit", "sleep", "jump", "play", "stretch"] {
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

let ANIMS: [String: Anim] = [
    "idle":       A("idle",    [0, 0, 1, 1, 0, 0, 3, 3, 4, 4, 3, 3], 4,   loop: true,  right: false),
    "blink":      A("blink",   [0, 1, 2, 3, 4, 5, 6],                14,  loop: false, right: false),
    "content":    A("idle",    [5, 6, 6, 5, 2, 2],                   3,   loop: true,  right: false),
    "walk":       A("walk",    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11], 24, loop: true, right: false),   // rigged, see Tools/rig_walk.py
    "run":        A("run",     [0, 1, 2, 3, 4, 5, 6],                15,  loop: true,  right: false),
    "sitDown":    A("sit",     [0, 1, 2, 3],                         9,   loop: false, right: false),
    "sit":        A("sit",     [3, 4, 3, 6, 7, 6, 4, 3, 5, 4],       2.5, loop: true,  right: false),
    "sitContent": A("sit",     [5],                                  1,   loop: true,  right: false),
    "standUp":    A("sit",     [3, 2, 1, 0],                         10,  loop: false, right: false),
    "lieDown":    A("sleep",   [0, 1, 2, 3],                         5,   loop: false, right: false),
    "sleep":      A("sleep",   [4, 5, 6, 7, 8, 7, 6, 5],             1.6, loop: true,  right: false),
    "wake":       A("sleep",   [3, 2, 1, 0, 0],                      6,   loop: false, right: false),
    "crouch":     A("jump",    [0],                                  1,   loop: true,  right: true),
    "air":        A("jump",    [1, 2, 3, 4],                         0,   loop: true,  right: true),
    "land":       A("jump",    [5, 6, 7],                            11,  loop: false, right: true),
    "held":       A("jump",    [1, 1, 2, 1],                         3,   loop: true,  right: true),
    "playBow":    A("play",    [0, 1, 2, 1, 0, 1, 2, 1, 0],          8,   loop: false, right: true),
    "happy":      A("play",    [3, 4, 5, 6, 7, 6, 5, 4, 3],          9,   loop: false, right: false),
    "stretch":    A("stretch", [1, 2, 3, 4, 5, 4, 5, 6, 7],          6,   loop: false, right: true),

]

