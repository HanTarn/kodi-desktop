// The paw menu (menu bar icon, also on right-click of the dog).

import AppKit
import ServiceManagement

extension Dog {

    func buildMenu() {
        menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        func item(_ key: String, _ title: String, _ sel: Selector, _ equiv: String = "") -> NSMenuItem {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: equiv)
            i.target = self
            menuItems[key] = i
            return i
        }

        menu.addItem(item("come", "Come Here!", #selector(menuCome)))
        menu.addItem(item("play", "Play", #selector(menuPlay)))
        menu.addItem(item("nap", "Nap Time", #selector(menuNap)))
        menu.addItem(item("wake", "Wake Up", #selector(menuWake)))
        menu.addItem(.separator())
        menu.addItem(item("chase", "Chase the Cursor", #selector(menuToggleChase)))

        let sizeItem = NSMenuItem(title: "Size", action: nil, keyEquivalent: "")
        let sizeMenu = NSMenu()
        sizeItems = []
        for (name, pct) in [("Small", 45), ("Medium", 60), ("Large", 80), ("Huge", 100)] {
            let i = NSMenuItem(title: name, action: #selector(menuSize(_:)), keyEquivalent: "")
            i.target = self
            i.tag = pct
            sizeItems.append(i)
            sizeMenu.addItem(i)
        }
        sizeItem.submenu = sizeMenu
        menu.addItem(sizeItem)

        menu.addItem(item("fullScreen", "Show Over Full-Screen Apps", #selector(menuToggleFullScreen)))
        menu.addItem(item("hide", "Hide Dog", #selector(menuToggleHide)))
        if #available(macOS 13.0, *) {
            menu.addItem(item("login", "Open at Login", #selector(menuToggleLogin)))
        }
        menu.addItem(.separator())
        menu.addItem(item("quit", "Quit Kodidock", #selector(menuQuit), "q"))

        let si = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = si.button {
            if let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Kodidock") {
                img.isTemplate = true
                button.image = img
            } else {
                button.title = "🐾"
            }
            button.toolTip = "Kodidock"
        }
        si.menu = menu
        statusItem = si
    }

    @objc func menuWillOpen(_ menu: NSMenu) { refreshMenu() }

    func refreshMenu() {
        menuItems["chase"]?.state = chaseEnabled ? .on : .off
        menuItems["fullScreen"]?.state = showInFullScreen ? .on : .off
        menuItems["hide"]?.title = isHidden ? "Show Dog" : "Hide Dog"
        for i in sizeItems { i.state = (i.tag == Int((scale * 100).rounded())) ? .on : .off }
        if #available(macOS 13.0, *) {
            menuItems["login"]?.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
    }

    @objc func menuCome() {
        guard cursorReachable(screen) else {
            perform([.play("blink")])
            return
        }
        perform([.chase(6)])
    }

    @objc func menuPlay() {
        perform([.faceCursor, .play("playBow"), .jump(0, 460 * sp), .play("happy"), .chase(6)])
    }

    @objc func menuNap() {
        perform(napPlan(screen))
    }

    @objc func menuWake() {
        if posture == .lying {
            perform([.play("wake"), .play("stretch"), .play("blink")], keepPosture: true)
        } else {
            perform([.play("stretch")])
        }
    }

    @objc func menuToggleChase() {
        chaseEnabled.toggle()
        defaults.set(chaseEnabled, forKey: "chase")
    }

    @objc func menuToggleFullScreen() {
        showInFullScreen.toggle()
        defaults.set(showInFullScreen, forKey: "fullScreen")
        applySpaces()
    }

    @objc func menuSize(_ sender: NSMenuItem) {
        scale = CGFloat(sender.tag) / 100
        defaults.set(Double(scale), forKey: "scale")
        let size = winSize
        panel.setContentSize(size)
        view.frame = NSRect(origin: .zero, size: size)
        particles.removeAll()
        lastDrawKey = nil
        placeWindow(force: true)
        view.needsDisplay = true
    }

    @objc func menuToggleHide() {
        isHidden.toggle()
        if isHidden {
            stopTimer()                                // nothing runs while he's hidden
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
            startTimer()
            perform([.hearts(2), .play("happy")])
        }
    }

    @objc func menuToggleLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                } else {
                    try SMAppService.mainApp.register()
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Couldn't change the login setting"
                alert.informativeText = "\(error.localizedDescription)\n\nYou can also add Kodidock under System Settings → General → Login Items."
                if #available(macOS 14.0, *) {
                    NSApp.activate()
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                }
                alert.runModal()
            }
        }
    }

    @objc func menuQuit() { NSApp.terminate(nil) }
}
