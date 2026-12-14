// Mouse: hover/petting, clicks, picking the dog up, and noticing a wiggling cursor.

import AppKit

extension Dog {

    func pollMouse(_ dt: Double) {
        let m = NSEvent.mouseLocation
        let d = hypot(m.x - lastMouse.x, m.y - lastMouse.y)
        let inst = d / CGFloat(dt)
        mouseSpeed = mouseSpeed * 0.82 + inst * 0.18
        if d > 0.5 { lastMouseMoveTime = now }
        lastMouse = m

        // Safety net: if a mouse-up was ever missed, don't leave the dog stuck to the cursor.
        if pressStart != nil && (NSEvent.pressedMouseButtons & 1) == 0 { pressEnded() }

        // The window only catches clicks on the dog's actual pixels; everything else falls through.
        let over = isOverDog(m)
        if pressStart == nil && !dragging {
            let shouldIgnore = !over
            if shouldIgnore != ignoring {
                ignoring = shouldIgnore
                panel.ignoresMouseEvents = shouldIgnore
            }
        }

        if over && !dragging && pressStart == nil && mouseSpeed < 900 {
            hoverTime += dt
        } else {
            hoverTime = 0
        }

        // Petting
        if hoverTime > 0.7 && !airborne {
            if case .sleep? = current {
                petTimer -= dt
                if petTimer <= 0 { petTimer = 0.9; spawnHearts(1) }
            } else if case .pet? = current {
                // already enjoying it
            } else if isInterruptible {
                perform([.pet], keepPosture: true)
            }
        }
    }

    func isOverDog(_ m: NSPoint) -> Bool {
        guard let f = currentFrame() else { return false }
        let wf = panel.frame
        let vxp = m.x - wf.minX
        let vyp = m.y - wf.minY
        let rect = spriteRect(in: NSRect(origin: .zero, size: wf.size))
        if !rect.contains(NSPoint(x: vxp, y: vyp)) { return false }
        var px = (vxp - rect.minX) / rect.width * CGFloat(f.w)
        if isFlipped { px = CGFloat(f.w) - px }
        let py = (rect.maxY - vyp) / rect.height * CGFloat(f.h)
        // A little forgiveness around the fluffy edges.
        for dy in stride(from: -4, through: 4, by: 4) {
            for dx in stride(from: -4, through: 4, by: 4) {
                if f.alphaAt(x: Int(px) + dx, yFromTop: Int(py) + dy) > 40 { return true }
            }
        }
        return false
    }

    func pressBegan() {
        let m = NSEvent.mouseLocation
        pressStart = m
        grabOffset = CGPoint(x: m.x - x, y: m.y - y)
        lastDragPoint = m
        dragVel = .zero
    }

    func pressMoved() {
        guard let p = pressStart else { return }
        let m = NSEvent.mouseLocation
        if !dragging && hypot(m.x - p.x, m.y - p.y) > 4 {
            dragging = true
            airborne = false
            posture = .standing
            queue = []
            current = nil
            setAnim("held")
        }
    }

    func pressEnded() {
        guard pressStart != nil else { return }
        defer { pressStart = nil }
        if dragging {
            dragging = false
            vx = max(-1500, min(1500, dragVel.x * 0.85))
            vy = max(-1500, min(1500, dragVel.y * 0.85))
            if y <= floorY(screen) + 2 && vy <= 0 {
                y = floorY(screen)
                perform([.play("land")], keepPosture: true)
            } else {
                airborne = true
                peakY = y
                queue = []
                current = .fall
                actionTime = 0
                setAnim("air")
            }
            return
        }
        handleClick()
    }

    func followDrag(_ dt: Double) {
        let m = lastMouse
        let inst = CGPoint(x: (m.x - lastDragPoint.x) / CGFloat(dt), y: (m.y - lastDragPoint.y) / CGFloat(dt))
        dragVel = CGPoint(x: dragVel.x * 0.55 + inst.x * 0.45, y: dragVel.y * 0.55 + inst.y * 0.45)
        lastDragPoint = m
        x = m.x - grabOffset.x
        y = m.y - grabOffset.y
        if abs(dragVel.x) > 60 { facingRight = dragVel.x > 0 }
    }

    func handleClick() {
        clickCombo = (now - lastClickTime < 0.55) ? clickCombo + 1 : 1
        lastClickTime = now
        if airborne { spawnHearts(1); return }
        if posture == .lying {
            perform([.play("wake"), .play("stretch"), .faceCursor, .hearts(2), .play("happy")], keepPosture: true)
            return
        }
        if clickCombo >= 3 {
            clickCombo = 0
            perform([.faceCursor, .hearts(5), .jump(0, 620 * sp), .play("happy"), .play("playBow"), .chase(6)])
            return
        }
        if posture == .sitting && Bool.random() {
            perform([.faceCursor, .hearts(2), .loop("sit", 2.5), .play("standUp")], keepPosture: true)
            return
        }
        switch Int.random(in: 0..<4) {
        case 0:  perform([.faceCursor, .hearts(2), .jump(0, 460 * sp), .play("happy")])
        case 1:  perform([.faceCursor, .hearts(3), .play("happy")])
        case 2:  perform([.faceCursor, .play("playBow"), .chase(5)])
        default: perform([.faceCursor, .hearts(2), .play("blink"), .play("playBow")])
        }
    }

    /// Noticing a cursor wiggled right next to him makes the dog want to chase it.
    /// Ordinary mouse use near the bottom of the screen (the Dock, a taskbar) shouldn't:
    /// it takes a fast, sustained wiggle close by, and he rests a while after each chase.
    func considerCursor(_ dt: Double) {
        guard chaseEnabled, !airborne, posture != .lying, now >= chaseRestUntil else { excitement = 0; return }
        if case .chase? = current { return }
        guard isInterruptible else { return }
        guard cursorReachable(screen) else { excitement = 0; return }
        let dx = abs(lastMouse.x - x)
        let dy = lastMouse.y - y
        if mouseSpeed > 1100 && dx < 300 * sp && dy < 300 * sp {
            excitement += dt * 1.6
        } else {
            excitement = max(0, excitement - dt * 0.8)
        }
        if excitement > 0.9 {
            excitement = 0
            perform([.chase(Double.random(in: 7...13))])
        }
    }
}
