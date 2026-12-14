// Drawing the dog, its shadow, hearts and the sleepy Zzz.

import AppKit

final class DogPanel: NSPanel {
    override var canBecomeKey: Bool { return false }
    override var canBecomeMain: Bool { return false }
}

final class DogView: NSView {
    weak var dog: Dog?

    override var isFlipped: Bool { return false }
    override var isOpaque: Bool { return false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { return true }

    override func draw(_ dirtyRect: NSRect) {
        guard let dog = dog, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        dog.render(in: ctx, bounds: bounds)
    }

    override func mouseDown(with event: NSEvent) { dog?.pressBegan() }
    override func mouseDragged(with event: NSEvent) { dog?.pressMoved() }
    override func mouseUp(with event: NSEvent) { dog?.pressEnded() }
    override func rightMouseDown(with event: NSEvent) {
        guard let dog = dog, let menu = dog.menu else { return }
        dog.refreshMenu()
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

// MARK: - Pixel sprites for the hearts and Zzz

/// A tiny pixel-art sprite. '#' is the main colour, 'H' a highlight, '.' empty; the
/// outline is added automatically around the drawn pixels so it matches the dog's
/// (`corners: false` leaves out the diagonal outline pixels, which keeps letters open).
struct PixelGlyph {
    let w: Int
    let h: Int
    let cells: [(x: Int, y: Int, color: Int)]     // y counts up from the bottom; 0 = outline, 1 = main, 2 = highlight

    init(_ rows: [String], corners: Bool = true) {
        let grid = rows.map { Array($0) }
        let gh = grid.count, gw = grid.map { $0.count }.max() ?? 0
        w = gw + 2
        h = gh + 2
        func at(_ x: Int, _ y: Int) -> Character {
            guard y >= 0, y < gh, x >= 0, x < grid[y].count else { return "." }
            return grid[y][x]
        }
        var list: [(x: Int, y: Int, color: Int)] = []
        for y in -1...gh {
            for x in -1...gw {
                let c = at(x, y)
                let color: Int
                if c == "#" { color = 1 } else if c == "H" { color = 2 } else {
                    var edge = false
                    for dy in -1...1 {
                        for dx in -1...1 where (corners || dx == 0 || dy == 0) && at(x + dx, y + dy) != "." { edge = true }
                    }
                    if !edge { continue }
                    color = 0
                }
                list.append((x: x + 1, y: gh - y, color: color))
            }
        }
        cells = list
    }

    static let heart = PixelGlyph([
        ".##.##.",
        "#H#####",
        "#######",
        ".#####.",
        "..###..",
        "...#...",
    ])
    static let bigZ = PixelGlyph([
        "#####",
        "...#.",
        "..#..",
        ".#...",
        "#####",
    ], corners: false)
    static let smallZ = PixelGlyph([
        "####",
        "..#.",
        ".#..",
        "####",
    ], corners: false)
}

extension Dog {

    var backing: CGFloat { return panel?.backingScaleFactor ?? screen.backingScaleFactor }

    /// Rounds a length to whole device pixels.
    func snap(_ v: CGFloat) -> CGFloat { return (v * backing).rounded() / backing }

    /// The canvas, centred on the window, standing on the shared paw line, sized and placed
    /// on whole device pixels so the pre-scaled frame is drawn 1:1.
    func spriteRect(in bounds: NSRect) -> NSRect {
        let w = snap(kCanvasW * scale)
        let h = snap(kCanvasH * scale)
        return NSRect(x: snap((bounds.width - w) / 2), y: baseY, width: w, height: h)
    }

    /// Size of one pixel of the hearts and Zzz, matched to the chunkiness of the dog's art.
    var effectPixel: CGFloat { return max(1 / backing, snap(scale * 2.1)) }

    var isSleepingAnim: Bool { return animName == "sleep" }

    func redrawIfNeeded() {
        let a = ANIMS[animName]
        let idx = a.map { $0.frames[min(animPos, $0.frames.count - 1)] } ?? 0
        let shadowStep = airborne ? Int((y - floorY(screen)) / 4) : 0
        let key = DrawKey(sheet: a?.sheet ?? "", index: idx, flipped: isFlipped, shadowStep: shadowStep)
        var need = key != lastDrawKey || !particles.isEmpty
        // The Zzz drift continuously; 20 fps is plenty and saves battery while he naps.
        if !need && isSleepingAnim && now - lastRedraw > 1.0 / 20 - 0.005 { need = true }
        if need {
            lastDrawKey = key
            lastRedraw = now
            view.needsDisplay = true
        }
    }

    // MARK: Effects

    func headPoint(in bounds: NSRect) -> NSPoint {
        let r = spriteRect(in: bounds)
        var hx = r.midX + dir * spriteW * 0.17
        var hy = r.minY + spriteH * 0.72
        if animName == "sleep" || animName == "lieDown" { hy = r.minY + spriteH * 0.42; hx = r.midX + dir * spriteW * 0.2 }
        if posture == .sitting { hx = r.midX }
        return NSPoint(x: hx, y: hy)
    }

    func spawnHearts(_ n: Int) {
        let h = headPoint(in: NSRect(origin: .zero, size: winSize))
        for i in 0..<n {
            particles.append(Particle(x: h.x + CGFloat.random(in: -10...10), y: h.y + CGFloat(i) * 3,
                                      vx: CGFloat.random(in: -14...14), vy: CGFloat.random(in: 26...44),
                                      age: -Double(i) * 0.18, life: 1.3))
        }
    }

    func updateEffects(_ dt: Double) {
        for i in particles.indices {
            particles[i].age += dt
            if particles[i].age > 0 {
                particles[i].x += particles[i].vx * CGFloat(dt) + CGFloat(sin(particles[i].age * 7)) * 0.3
                particles[i].y += particles[i].vy * CGFloat(dt)
            }
        }
        particles.removeAll { $0.age > $0.life }
    }

    // MARK: Rendering

    func render(in ctx: CGContext, bounds: NSRect) {
        guard let f = currentFrame() else { return }
        let rect = spriteRect(in: bounds)

        // Soft ground shadow, fading as the dog leaves the ground.
        if !dragging {
            let height = max(0, y - floorY(screen))
            let fade = max(0, 1 - height / (90 * sp))
            if fade > 0.02 {
                let wide: CGFloat = (animName == "sleep" || animName == "lieDown") ? 0.6 : 0.5
                let sw = spriteW * wide * (0.6 + 0.4 * fade)
                let sh = 7 * sp
                ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 0.16 * fade))
                ctx.fillEllipse(in: CGRect(x: rect.midX - sw / 2, y: feetInView - sh / 2, width: sw, height: sh))
            }
        }

        // Resampled once to the exact device-pixel size; drawn without any further filtering.
        let img = f.image(pixelsWide: Int((rect.width * backing).rounded()),
                          high: Int((rect.height * backing).rounded()))
        ctx.saveGState()
        ctx.interpolationQuality = .none
        if isFlipped {
            ctx.translateBy(x: rect.midX, y: 0)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -rect.midX, y: 0)
        }
        ctx.draw(img, in: rect)
        ctx.restoreGState()

        if isSleepingAnim { drawZzz(ctx, bounds) }
        drawHearts(ctx)
    }

    /// Draws a pixel sprite centred on `c`, on whole device pixels.
    func drawGlyph(_ g: PixelGlyph, centre c: NSPoint, pixel p: CGFloat, colors: [CGColor], alpha: CGFloat,
                   in ctx: CGContext) {
        guard alpha > 0.01 else { return }
        let ox = snap(c.x - CGFloat(g.w) * p / 2)
        let oy = snap(c.y - CGFloat(g.h) * p / 2)
        ctx.saveGState()
        ctx.setAlpha(alpha)
        for cell in g.cells {
            ctx.setFillColor(colors[cell.color])
            ctx.fill(CGRect(x: ox + CGFloat(cell.x) * p, y: oy + CGFloat(cell.y) * p, width: p, height: p))
        }
        ctx.restoreGState()
    }

    func drawZzz(_ ctx: CGContext, _ bounds: NSRect) {
        let h = headPoint(in: bounds)
        let d: CGFloat = dir
        let phase = now * 0.45
        let p = effectPixel
        let colors = [CGColor(gray: 1, alpha: 0.95),
                      CGColor(red: 0.42, green: 0.52, blue: 0.86, alpha: 1),
                      CGColor(red: 0.42, green: 0.52, blue: 0.86, alpha: 1)]
        for i in 0..<3 {
            var t = phase + Double(i) / 3.0
            t -= floor(t)
            let a = CGFloat(sin(t * Double.pi))
            let pt = NSPoint(x: h.x + d * (8 + CGFloat(t) * 22) * sp,
                             y: h.y + 14 + CGFloat(t) * 30 * sp)
            drawGlyph(t < 0.4 ? .smallZ : .bigZ, centre: pt, pixel: p, colors: colors, alpha: a, in: ctx)
        }
    }

    func drawHearts(_ ctx: CGContext) {
        let p = effectPixel
        let colors = [CGColor(red: 0.40, green: 0.13, blue: 0.17, alpha: 1),
                      CGColor(red: 1.0, green: 0.40, blue: 0.54, alpha: 1),
                      CGColor(red: 1.0, green: 0.86, blue: 0.90, alpha: 1)]
        for q in particles where q.age > 0 {
            let t = q.age / q.life
            let a = CGFloat(t < 0.15 ? t / 0.15 : (1 - t) / 0.85)
            drawGlyph(.heart, centre: NSPoint(x: q.x, y: q.y), pixel: p, colors: colors, alpha: max(0, a), in: ctx)
        }
    }
}
