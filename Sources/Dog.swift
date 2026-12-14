// The dog: state, main loop, physics and the behaviour "brain".
// Input is in Dog+Input.swift, drawing in Dog+Render.swift and the menu in Dog+Menu.swift.

import AppKit
import QuartzCore

enum Action {
    case play(String)                 // one-shot animation
    case loop(String, Double)         // looping animation for N seconds
    case walk(CGFloat, Bool)          // walk (false) or run (true) to x
    case jump(CGFloat, CGFloat)       // jump with vx, vy
    case circle(Int)                  // spin around n times (before lying down, like real dogs do)
    case fall                         // airborne after being dropped / thrown
    case chase(Double)                // chase the mouse cursor for N seconds
    case sleep(Double)                // nap for N seconds
    case pet                          // enjoy being petted while the cursor hovers
    case faceCursor
    case face(CGFloat)                // turn towards an x position
    case hearts(Int)
}

enum Posture { case standing, sitting, lying }

struct Particle {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var age: Double
    var life: Double
}

/// What is on screen; the view only redraws when this changes (or effects are playing).
struct DrawKey: Equatable {
    var sheet: String
    var index: Int
    var flipped: Bool
    var shadowStep: Int
}

@MainActor
final class Dog: NSObject, NSMenuDelegate {
    let bank = SpriteBank()
    var panel: DogPanel!
    var view: DogView!
    var timer: Timer?
    var tickRate: Double = 60         // drops to 20 while he naps, to save battery
    var statusItem: NSStatusItem?
    var menu: NSMenu!
    var menuItems: [String: NSMenuItem] = [:]
    var sizeItems: [NSMenuItem] = []

    // Settings (persisted)
    let defaults = UserDefaults.standard
    var scale: CGFloat = 0.6
    var chaseEnabled = true
    var isHidden = false
    var showInFullScreen = false      // off: he stays out of full-screen apps (videos, presentations)

    // Body
    var x: CGFloat = 0
    var y: CGFloat = 0                // the paw line, in global screen coordinates
    var vx: CGFloat = 0
    var vy: CGFloat = 0
    var airborne = false
    var peakY: CGFloat = 0
    var facingRight = false
    var posture: Posture = .standing
    var energy: Double = Double.random(in: 0.6...0.9)

    // Animation
    var animName = "idle"
    var animPos = 0
    var animClock: Double = 0
    var animDone = false

    // Behaviour
    var queue: [Action] = []
    var current: Action?
    var actionTime: Double = 0
    var actionDuration: Double = 0
    var skipCurrent = false
    var jumpPhase = 0
    var pendingJump = CGPoint.zero
    var spinsLeft = 0
    var blinkTimer: Double = 3
    var jumpCooldown: Double = 0
    var chaseStill: Double = 0
    var petTimer: Double = 0
    var petAway: Double = 0
    var chaseRestUntil: Double = 0    // no chasing a wiggled cursor of his own accord before this

    // Time & mouse
    var lastTick = CACurrentMediaTime()
    var now: Double = 0
    var lastMouse = NSEvent.mouseLocation
    var mouseSpeed: CGFloat = 0
    var lastMouseMoveTime: Double = 0
    var hoverTime: Double = 0
    var excitement: Double = 0
    var ignoring = true

    // Press / drag
    var pressStart: NSPoint?
    var grabOffset = CGPoint.zero
    var dragging = false
    var dragVel = CGPoint.zero
    var lastDragPoint = NSPoint.zero
    var lastClickTime: Double = 0
    var clickCombo = 0

    // Effects & drawing
    var particles: [Particle] = []
    var lastDrawKey: DrawKey?
    var lastRedraw: Double = 0
    var lastOrigin = NSPoint(x: -99999, y: -99999)
    var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]   // refreshed every tick

    // MARK: Geometry

    var sp: CGFloat { return scale / 0.6 }                  // speed multiplier tied to size
    var spriteW: CGFloat { return kCanvasW * scale }
    var spriteH: CGFloat { return kCanvasH * scale }
    let sideMargin: CGFloat = 36
    let topMargin: CGFloat = 54
    let baseY: CGFloat = 8
    var winSize: NSSize { return NSSize(width: spriteW + sideMargin * 2, height: spriteH + topMargin + baseY) }
    var feetInView: CGFloat { return baseY + kFootPad * scale }
    var gravity: CGFloat { return 1700 * sp }
    var dir: CGFloat { return facingRight ? 1 : -1 }

    func findScreen() -> NSScreen {
        let p = NSPoint(x: x, y: y + 2)
        if let s = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) { return s }
        if let s = NSScreen.screens.first(where: { $0.frame.minX <= x && x < $0.frame.maxX }) { return s }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    /// The dog walks along the very bottom of the screen.
    func floorY(_ s: NSScreen) -> CGFloat { return s.frame.minY }

    /// Highest ledge he'll hop up onto when walking to a display whose bottom edge is higher.
    var hopLimit: CGFloat { return 200 * sp }

    /// Can he walk (or hop) from the bottom of `a` onto the bottom of the display `b` next to it?
    func canCross(from a: NSScreen, to b: NSScreen) -> Bool {
        let fa = floorY(a), fb = floorY(b)
        if fb <= fa {
            return b.frame.maxY >= fa + spriteH          // level or lower: room for him where he walks in
        }
        return fb - fa <= hopLimit && a.frame.maxY >= fb + spriteH
    }

    /// How far along the bottom he can get from screen s: across neighbouring displays whose
    /// edges touch, as long as he can step down or hop up onto them.
    func span(_ s: NSScreen) -> (lo: CGFloat, hi: CGFloat) {
        var visited = [s.frame]
        func neighbour(of cur: NSScreen, right: Bool) -> NSScreen? {
            return NSScreen.screens.first { n in
                let touches = right ? abs(n.frame.minX - cur.frame.maxX) < 1 : abs(n.frame.maxX - cur.frame.minX) < 1
                return touches && !visited.contains(n.frame) && canCross(from: cur, to: n)
            }
        }
        var lo = s.frame.minX, hi = s.frame.maxX
        var cur = s
        while let n = neighbour(of: cur, right: true) { visited.append(n.frame); hi = n.frame.maxX; cur = n }
        cur = s
        while let n = neighbour(of: cur, right: false) { visited.append(n.frame); lo = n.frame.minX; cur = n }
        return (lo, hi)
    }

    func minX(_ s: NSScreen) -> CGFloat { return span(s).lo + spriteW * 0.4 }
    func maxX(_ s: NSScreen) -> CGFloat { return span(s).hi - spriteW * 0.4 }

    /// The cursor is somewhere he can run to.
    func cursorReachable(_ s: NSScreen) -> Bool {
        let m = lastMouse
        let r = span(s)
        return m.x >= r.lo && m.x < r.hi && NSScreen.screens.contains { NSMouseInRect(m, $0.frame, false) }
    }

    /// When walking towards tx is about to take him onto a display whose bottom is higher,
    /// the hop that gets him up there.
    func hopUp(toward tx: CGFloat) -> Action? {
        let d: CGFloat = tx > x ? 1 : -1
        let probe = x + d * spriteW * 0.3
        let s = screen
        guard abs(tx - x) > spriteW * 0.3, probe < s.frame.minX || probe >= s.frame.maxX,
              let n = NSScreen.screens.first(where: { $0.frame.minX <= probe && probe < $0.frame.maxX && canCross(from: s, to: $0) })
        else { return nil }
        let rise = floorY(n) - floorY(s)
        guard rise > 1 else { return nil }
        let vy = sqrt(2 * gravity * (rise + 40 * sp))
        return .jump(d * 160 * sp, vy)
    }
    func clampX(_ v: CGFloat, _ s: NSScreen) -> CGFloat { return min(max(v, minX(s)), maxX(s)) }
    func randomX(_ s: NSScreen) -> CGFloat { return CGFloat.random(in: minX(s)...max(minX(s) + 1, maxX(s))) }

    func wanderTarget(_ s: NSScreen) -> CGFloat {
        let dist = CGFloat.random(in: 90...520) * sp
        var d: CGFloat = Bool.random() ? 1 : -1
        if x + d * dist > maxX(s) || x + d * dist < minX(s) { d = -d }
        return clampX(x + d * dist, s)
    }

    /// His nap spot: the bottom-left corner of the screen he's on.
    func cornerX(_ s: NSScreen) -> CGFloat { return s.frame.minX + spriteW * 0.4 + 6 * sp }

    // MARK: Setup

    func start() {
        if bank.isEmpty {
            let alert = NSAlert()
            alert.messageText = "Kodidock couldn't find its sprite frames."
            alert.informativeText = "Rebuild the app with ./build.sh so the frames folder is copied into the app bundle."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        if defaults.object(forKey: "scale") != nil { scale = CGFloat(defaults.double(forKey: "scale")) }
        if defaults.object(forKey: "chase") != nil { chaseEnabled = defaults.bool(forKey: "chase") }
        showInFullScreen = defaults.bool(forKey: "fullScreen")

        let size = winSize
        panel = DogPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar                      // above normal windows and the Dock
        applySpaces()
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none

        view = DogView(frame: NSRect(origin: .zero, size: size))
        view.dog = self
        panel.contentView = view

        buildMenu()

        // Entrance: drop in from just under the menu bar.
        let s = NSScreen.main ?? NSScreen.screens[0]
        screen = s
        x = clampX(s.frame.midX + CGFloat.random(in: -200...200), s)
        y = s.visibleFrame.maxY - spriteH - 10
        facingRight = Bool.random()
        peakY = y
        airborne = true
        queue = [.hearts(3), .play("happy")]
        current = .fall
        setAnim("air")

        placeWindow(force: true)
        panel.orderFrontRegardless()
        startTimer()

        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    /// Which Spaces he appears in. Without .fullScreenAuxiliary he stays out of other apps'
    /// full-screen spaces, so he doesn't walk across a film or a presentation.
    func applySpaces() {
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if showInFullScreen { b.insert(.fullScreenAuxiliary) }
        panel.collectionBehavior = b
    }

    func startTimer() {
        timer?.invalidate()
        lastTick = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / tickRate, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        t.tolerance = tickRate > 30 ? 0.004 : 0.01
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    @objc func screensChanged() {
        screen = findScreen()
        if !NSScreen.screens.contains(where: { $0.frame.minX <= x && x < $0.frame.maxX }) {
            x = clampX(screen.frame.midX, screen)
        }
        if !dragging && !airborne && y > floorY(screen) + 1 { startFalling() }
    }

    // MARK: Main loop

    @objc func tick() {
        let t = CACurrentMediaTime()
        var dt = t - lastTick
        lastTick = t
        if dt > 0.1 { dt = 0.1 }            // after the Mac wakes up, don't teleport
        if dt <= 0 { return }
        now += dt
        screen = findScreen()

        pollMouse(dt)
        jumpCooldown = max(0, jumpCooldown - dt)

        if dragging {
            followDrag(dt)
        } else {
            if airborne { physics(dt) } else { keepOnGround() }
            considerCursor(dt)
            updateBehaviour(dt)
        }

        advanceAnim(dt)
        updateEffects(dt)
        updateEnergy(dt)
        placeWindow(force: false)
        redrawIfNeeded()
        adjustTickRate()
    }

    /// 60 fps while anything moves; 20 fps while he sleeps undisturbed (only the Zzz drift).
    func adjustTickRate() {
        var napping = false
        if case .sleep? = current { napping = true }
        let want: Double = (napping && particles.isEmpty && hoverTime == 0 && pressStart == nil) ? 20 : 60
        if want != tickRate && timer != nil {
            tickRate = want
            startTimer()
        }
    }

    func placeWindow(force: Bool) {
        // On whole device pixels, so the art is drawn 1:1.
        let bs = backing
        let o = NSPoint(x: ((x - winSize.width / 2) * bs).rounded() / bs,
                        y: ((y - feetInView) * bs).rounded() / bs)
        if force || o != lastOrigin {
            lastOrigin = o
            panel.setFrameOrigin(o)
        }
    }

    // MARK: Behaviour engine

    var isInterruptible: Bool {
        guard let c = current else { return true }
        switch c {
        case .jump, .circle, .fall, .pet, .sleep:
            return false
        case .play(let n):
            return ["blink", "sitDown", "standUp"].contains(n)
        case .walk, .loop, .chase, .faceCursor, .face, .hearts:
            return true
        }
    }

    /// Stand up / wake up first when the dog is sitting or lying and the plan needs it on its feet.
    func withPosture(_ actions: [Action]) -> [Action] {
        var list: [Action] = []
        if posture == .sitting {
            var keepsSitting = false
            if let first = actions.first {
                if case .loop(let n, _) = first, n == "sit" { keepsSitting = true }
                if case .play(let n) = first, n == "standUp" { keepsSitting = true }
            }
            if !keepsSitting { list.append(.play("standUp")) }
        } else if posture == .lying {
            var keepsLying = false
            if let first = actions.first {
                switch first {
                case .sleep, .pet: keepsLying = true
                case .play(let n): keepsLying = (n == "wake")
                default: break
                }
            }
            if !keepsLying { list.append(.play("wake")); list.append(.play("stretch")) }
        }
        return list + actions
    }

    func prepend(_ actions: [Action]) {
        queue = actions + queue
    }

    func perform(_ actions: [Action], keepPosture: Bool = false) {
        queue = keepPosture ? actions : withPosture(actions)
        current = nil
        startNext()
    }

    func startNext() {
        if queue.isEmpty { queue = withPosture(brainPick()) }
        if queue.isEmpty { queue = [.loop("idle", 3)] }
        let a = queue.removeFirst()
        current = a
        actionTime = 0
        skipCurrent = false
        begin(a)
    }

    func begin(_ a: Action) {
        switch a {
        case .play(let n):
            setAnim(n)
            if n == "sitDown" { posture = .sitting }
            if n == "lieDown" { posture = .lying }
        case .loop(let n, let d):
            if n == "sit" && posture == .sitting { setAnim("sit", restart: false) } else { setAnim(n) }
            if n == "sit" { posture = .sitting }
            actionDuration = d
            blinkTimer = Double.random(in: 1.5...4)
        case .walk(let tx, let running):
            setAnim(running ? "run" : "walk")
            if abs(tx - x) > 1 { facingRight = tx > x }
        case .jump(let jx, let jy):
            pendingJump = CGPoint(x: jx, y: jy)
            if abs(jx) > 1 { facingRight = jx > 0 }
            jumpPhase = 0
            setAnim("crouch")
        case .circle(let n):
            spinsLeft = max(1, n)
            setAnim("spin")
        case .fall:
            setAnim("air")
        case .chase(let d):
            actionDuration = d
            chaseStill = 0
            chaseRestUntil = max(chaseRestUntil, now + d + 20)
            setAnim("run")
        case .sleep(let d):
            posture = .lying
            actionDuration = d
            setAnim("sleep")
        case .pet:
            petTimer = 0.2
            petAway = 0
            if posture == .sitting { setAnim("sitContent") }
            else if posture == .lying { setAnim("sleep") }
            else { setAnim("content") }
        case .faceCursor:
            if abs(lastMouse.x - x) > 8 { facingRight = lastMouse.x > x }
        case .face(let tx):
            if abs(tx - x) > 2 { facingRight = tx > x }
        case .hearts(let n):
            spawnHearts(n)
        }
    }

    /// Crouch → fly → land.
    func updateJump() -> Bool {
        if jumpPhase == 0 && actionTime > 0.22 {          // wind-up frame, then the squat
            jumpPhase = 1
            airborne = true
            peakY = y
            vx = pendingJump.x
            vy = pendingJump.y
            setAnim("air")
        } else if jumpPhase == 1 && !airborne {
            jumpPhase = 2
            setAnim("land")
        } else if jumpPhase == 2 {
            return animDone
        }
        return false
    }

    func updateBehaviour(_ dt: Double) {
        guard let a = current else { startNext(); return }
        actionTime += dt
        var done = skipCurrent

        if !done {
            switch a {
            case .play(let n):
                done = animDone
                if done && (n == "standUp" || n == "wake") { posture = .standing }

            case .loop(let n, _):
                if n == "idle" || n == "sit" { lookAround(dt, base: n) }
                done = actionTime >= actionDuration

            case .walk(let tx, let running):
                if let hop = hopUp(toward: clampX(tx, screen)) {
                    prepend([hop, .walk(tx, running)])
                    done = true
                } else {
                    done = moveToward(clampX(tx, screen), speed: (running ? 235 : 62) * sp, dt)
                }

            case .jump:
                done = updateJump()

            case .circle:
                if animDone {
                    spinsLeft -= 1
                    if spinsLeft > 0 { setAnim("spin") }
                }
                done = spinsLeft <= 0

            case .fall:
                if !airborne {
                    let height = peakY - y
                    var next: [Action] = [.play("land")]
                    if queue.isEmpty && height > 220 * sp {
                        next.append(.play("happy"))
                    }
                    queue = next + queue
                    done = true
                }

            case .chase:
                done = updateChase(dt, screen)

            case .sleep:
                energy = min(1, energy + dt * 0.012)
                done = actionTime >= actionDuration

            case .pet:
                if hoverTime > 0 { petAway = 0 } else { petAway += dt }
                petTimer -= dt
                if petTimer <= 0 && hoverTime > 0 { petTimer = 0.55; spawnHearts(1) }
                if petAway > 0.5 {
                    done = true
                    if queue.isEmpty {
                        if posture == .sitting { queue = [.loop("sit", 3), .play("standUp")] }
                        else if posture == .standing { queue = [.hearts(1), .play("happy")] }
                    }
                }

            case .faceCursor, .face, .hearts:
                done = true
            }
        }

        if done { startNext() }
    }

    /// Walk/run towards tx; returns true on arrival.
    func moveToward(_ tx: CGFloat, speed: CGFloat, _ dt: Double) -> Bool {
        let dx = tx - x
        if abs(dx) <= speed * CGFloat(dt) + 0.5 {
            x = tx
            return true
        }
        facingRight = dx > 0
        x += (dx > 0 ? 1 : -1) * speed * CGFloat(dt)
        return false
    }

    /// Blinks and glances at the cursor while standing or sitting still.
    func lookAround(_ dt: Double, base: String) {
        if base == "idle" {
            if animName == "blink" {
                if animDone { setAnim("idle") }
            } else {
                blinkTimer -= dt
                if blinkTimer <= 0 { blinkTimer = Double.random(in: 2.5...6); setAnim("blink") }
            }
        } else if base == "sit" {
            if animName.hasPrefix("sitBlink") {
                if animDone { setAnim("sit") }
            } else if animName == "sit" {
                blinkTimer -= dt
                if blinkTimer <= 0 {
                    blinkTimer = Double.random(in: 3...7)
                    let showing = ANIMS["sit"].map { $0.frames[min(animPos, $0.frames.count - 1)] } ?? 4
                    setAnim(showing == 3 ? "sitBlinkA" : "sitBlinkB")      // close the eyes of the pose he's in
                }
            }
        }
        if mouseSpeed > 120 && abs(lastMouse.x - x) < 500 * sp && abs(lastMouse.x - x) > 24 {
            facingRight = lastMouse.x > x
        }
    }

    func updateChase(_ dt: Double, _ s: NSScreen) -> Bool {
        let m = lastMouse
        if !cursorReachable(s) {
            prepend([.faceCursor, .play("blink"), .loop("idle", 1.5)])
            return true
        }
        if actionTime > actionDuration {
            prepend([.faceCursor, .play("playBow")])
            return true
        }
        let tx = clampX(m.x, s)
        let dx = tx - x
        let reach: CGFloat = 16 * sp
        if abs(dx) > reach {
            if let hop = hopUp(toward: tx) {
                prepend([hop, .chase(max(0.5, actionDuration - actionTime))])
                return true
            }
            let far = abs(dx) > 110 * sp
            setAnim(far ? "run" : "walk", restart: false)
            let speed: CGFloat = (far ? 250 : 80) * sp
            facingRight = dx > 0
            x += (dx > 0 ? 1 : -1) * min(speed * CGFloat(dt), abs(dx))
            chaseStill = 0
            return false
        }

        // Right under the cursor.
        if abs(m.x - x) > 4 { facingRight = m.x > x }
        let headY = y + spriteH * 0.55
        let above = m.y - headY
        if above > 8 * sp && above < 230 * sp && jumpCooldown <= 0 {
            jumpCooldown = 1.1
            let vyJump = min(sqrt(2 * gravity * (above + spriteH * 0.2)), 900 * sp)
            let remaining = actionDuration - actionTime
            if remaining > 0.8 {
                prepend([.jump(0, vyJump), .chase(remaining)])
            } else {
                prepend([.jump(0, vyJump), .faceCursor, .play("playBow")])
            }
            return true
        }
        if above <= 8 * sp {
            prepend([.hearts(3), .play("happy"), .play("playBow")])
            return true
        }
        // Too high to reach: wait and watch, then sit down and keep an eye on it.
        setAnim("idle", restart: false)
        chaseStill += dt
        if chaseStill > 2.2 {
            prepend([.play("sitDown"), .loop("sit", Double.random(in: 3...6)), .play("standUp")])
            return true
        }
        return false
    }

    // The dog's own free will.
    func brainPick() -> [Action] {
        let s = screen
        let userAway = now - lastMouseMoveTime
        if energy < 0.15 || (userAway > 120 && Double.random(in: 0...1) < 0.6) {
            return napPlan(s)
        }
        let cursorOnScreen = cursorReachable(s)
        let recentlyMoved = now - lastMouseMoveTime < 4
        var options: [(Double, [Action])] = []
        func add(_ w: Double, _ plan: [Action]) { options.append((w, plan)) }

        add(3.0, [.loop("idle", Double.random(in: 2.5...6))])
        add(4.0, [.walk(wanderTarget(s), false), .loop("idle", Double.random(in: 1...3))])
        add(0.6, [.walk(randomX(s), true), .walk(randomX(s), true), .faceCursor, .play("playBow")])
        add(2.0, [.faceCursor, .play("sitDown"), .loop("sit", Double.random(in: 6...16)), .play("standUp")])
        add(0.9, [.faceCursor, .play("playBow"), .play("happy")])
        add(0.7, [.play("stretch")])
        add(0.6, [.faceCursor, .circle(Int.random(in: 1...2)), .play("happy")])
        let hopDir: CGFloat = Bool.random() ? 1 : -1
        add(0.8, [.jump(hopDir * 90 * sp, 420 * sp)])
        add(0.35 + (1 - energy) * 2.2, napPlan(s))
        if chaseEnabled && cursorOnScreen && recentlyMoved && now >= chaseRestUntil {
            add(1.2, [.chase(Double.random(in: 5...10))])
        }
        var total = 0.0
        for o in options { total += o.0 }
        var r = Double.random(in: 0..<total)
        for (w, plan) in options {
            if r < w { return plan }
            r -= w
        }
        return options[0].1
    }

    /// Trot to his corner, turn around a couple of times, curl up and snooze.
    func napPlan(_ s: NSScreen) -> [Action] {
        let corner = cornerX(s)
        let far = abs(corner - x) > 500 * sp
        return [.walk(corner, far), .play("blink"), .circle(2), .face(s.frame.midX),
                .play("lieDown"), .sleep(Double.random(in: 45...150)),
                .play("wake"), .play("stretch"), .play("blink")]
    }

    // MARK: Physics

    func startFalling() {
        airborne = true
        peakY = y
        vx = 0
        vy = 0
        posture = .standing
        queue = []
        current = .fall
        actionTime = 0
        setAnim("air")
    }

    func keepOnGround() {
        let f = floorY(screen)
        if y > f + 1.5 { startFalling() }
        else if y < f { y = f }
        let cx = clampX(x, screen)
        if abs(cx - x) > 0.01 { x = cx }
    }

    func physics(_ dt: Double) {
        let d = CGFloat(dt)
        vy -= gravity * d
        x += vx * d
        y += vy * d
        peakY = max(peakY, y)
        let s = screen
        if x < minX(s) { x = minX(s); vx = abs(vx) * 0.5 }
        if x > maxX(s) { x = maxX(s); vx = -abs(vx) * 0.5 }
        let top = s.frame.maxY - spriteH
        if y > top { y = top; vy = min(vy, 0) }
        if abs(vx) > 40 { facingRight = vx > 0 }

        // Pose follows the arc.
        if animName == "air" {
            if vy > 260 * sp { animPos = 0 }
            else if vy > 40 * sp { animPos = 1 }
            else if vy > -200 * sp { animPos = 2 }
            else { animPos = 3 }
        }

        let f = floorY(s)
        if y <= f && vy <= 0 {
            y = f
            vy = 0
            vx = 0
            airborne = false
        }
    }

    // MARK: Animation

    func setAnim(_ n: String, restart: Bool = true) {
        if n == animName && !restart { return }
        animName = n
        animPos = 0
        animClock = 0
        animDone = false
    }

    func advanceAnim(_ dt: Double) {
        guard let a = ANIMS[animName], a.fps > 0, !animDone else { return }
        animClock += dt
        let spf = 1.0 / a.fps
        while animClock >= spf {
            animClock -= spf
            if animPos < a.frames.count - 1 {
                animPos += 1
            } else if a.loops {
                animPos = 0
            } else {
                animDone = true
                break
            }
        }
    }

    func currentFrame() -> Frame? {
        guard let a = ANIMS[animName] else { return nil }
        return bank.frame(a.sheet, a.frames[min(animPos, a.frames.count - 1)])
    }

    var isFlipped: Bool {
        guard let a = ANIMS[animName] else { return false }
        return facingRight != a.facesRight
    }

    func updateEnergy(_ dt: Double) {
        var drain = 0.0015
        if animName == "walk" { drain = 0.0035 }
        if animName == "run" { drain = 0.010 }
        if case .sleep? = current { drain = 0 }
        energy = max(0, energy - drain * dt)
    }
}
