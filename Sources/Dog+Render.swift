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

extension Dog {

    /// The frame, centred on the window, standing on the shared paw line.
    func spriteRect(for f: Frame, in bounds: NSRect) -> NSRect {
        let w = CGFloat(f.w) * scale
        let h = CGFloat(f.h) * scale
        return NSRect(x: (bounds.width - w) / 2, y: baseY, width: w, height: h)
    }

    var isSleepingAnim: Bool { return animName == "sleep" }

    func redrawIfNeeded() {
        let a = ANIMS[animName]
        let idx = a.map { $0.frames[min(animPos, $0.frames.count - 1)] } ?? 0
        let shadowStep = airborne ? Int((y - floorY(screen)) / 4) : 0
        let key = DrawKey(sheet: a?.sheet ?? "", index: idx, flipped: isFlipped, shadowStep: shadowStep)
        var need = key != lastDrawKey || !particles.isEmpty
        // The Zzz drift continuously; 20 fps is plenty and saves battery while he naps.
        if !need && isSleepingAnim && now - lastRedraw > 1.0 / 20 { need = true }
        if need {
            lastDrawKey = key
            lastRedraw = now
            view.needsDisplay = true
        }
    }

    // MARK: Effects

    func headPoint(in bounds: NSRect) -> NSPoint {
        guard let f = currentFrame() else { return NSPoint(x: bounds.midX, y: bounds.midY) }
        let r = spriteRect(for: f, in: bounds)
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
                                      age: -Double(i) * 0.18, life: 1.3, size: CGFloat.random(in: 11...15)))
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
        let rect = spriteRect(for: f, in: bounds)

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

        ctx.saveGState()
        ctx.interpolationQuality = .high
        if isFlipped {
            ctx.translateBy(x: rect.midX, y: 0)
            ctx.scaleBy(x: -1, y: 1)
            ctx.translateBy(x: -rect.midX, y: 0)
        }
        ctx.draw(f.image, in: rect)
        ctx.restoreGState()

        if isSleepingAnim { drawZzz(bounds) }
        drawHearts()
    }

    func drawZzz(_ bounds: NSRect) {
        let h = headPoint(in: bounds)
        let d: CGFloat = dir
        let phase = now * 0.45
        for i in 0..<3 {
            var p = phase + Double(i) / 3.0
            p -= floor(p)
            let a = CGFloat(sin(p * Double.pi))
            let size = (9 + 7 * CGFloat(p)) * max(0.8, sqrt(sp))
            let pt = NSPoint(x: h.x + d * (6 + CGFloat(p) * 22) * sp - size / 3,
                             y: h.y + 8 + CGFloat(p) * 30 * sp)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: .heavy),
                .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.52, blue: 0.86, alpha: a),
                .strokeColor: NSColor(calibratedWhite: 1, alpha: a * 0.9),
                .strokeWidth: -3.0,
            ]
            NSAttributedString(string: "z", attributes: attrs).draw(at: pt)
        }
    }

    func drawHearts() {
        for p in particles where p.age > 0 {
            let t = p.age / p.life
            let a = CGFloat(t < 0.15 ? t / 0.15 : (1 - t) / 0.85)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: p.size * (0.8 + 0.3 * CGFloat(min(1, t * 3))), weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.38, blue: 0.52, alpha: max(0, a)),
                .strokeColor: NSColor(calibratedWhite: 1, alpha: max(0, a)),
                .strokeWidth: -3.0,
            ]
            let str = NSAttributedString(string: "♥", attributes: attrs)
            let sz = str.size()
            str.draw(at: NSPoint(x: p.x - sz.width / 2, y: p.y - sz.height / 2))
        }
    }
}
