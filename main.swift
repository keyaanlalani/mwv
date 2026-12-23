import AppKit
import IOKit.ps
import ServiceManagement

let col: CGFloat = 6, strip: CGFloat = 420, maxSnow: CGFloat = 60

func rgb(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(r)/255, green: CGFloat(g)/255, blue: CGFloat(b)/255, alpha: a)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: NSColor) {
    c.setFill(); NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: r*2, height: r*2)).fill()
}
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: NSColor, _ round: CGFloat = 4) {
    c.setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: round, yRadius: round).fill()
}
func line(_ a: NSPoint, _ b: NSPoint, _ c: NSColor, _ w: CGFloat) {
    let p = NSBezierPath(); p.move(to: a); p.line(to: b)
    p.lineWidth = w; p.lineCapStyle = .round; c.setStroke(); p.stroke()
}

final class Flakes: NSView {
    var f: [(p: NSPoint, r: CGFloat, phase: CGFloat)] = []
    var land: (CGFloat) -> Void = { _ in }
    var amount = 0.5, wind = 0.0
    var cross: (CGFloat, CGFloat, CGFloat) -> Void = { _, _, _ in }
    func step() {
        let want = Int(bounds.width * CGFloat(0.03 + amount * 0.25))
        if f.count > want { f.removeLast() }
        for _ in 0..<(1 + Int(amount * 3)) where f.count < want && Bool.random() {
            f.append((NSPoint(x: .random(in: 0...bounds.width), y: bounds.height), .random(in: 0.8...3.2), .random(in: 0...6)))
        }
        for i in f.indices {
            f[i].phase += 0.02
            f[i].p.x += sin(f[i].phase) * 0.4 + CGFloat(wind) * 1.5
            if f[i].p.x < 0 { f[i].p.x += bounds.width }
            if f[i].p.x > bounds.width { f[i].p.x -= bounds.width }
            let old = f[i].p.y
            f[i].p.y -= 0.4 + f[i].r * 0.35
            cross(f[i].p.x, old, f[i].p.y)
        }
        for s in f where s.p.y < 0 { land(s.p.x) }
        f.removeAll { $0.p.y < 0 }
        needsDisplay = true
    }
    override func draw(_ d: NSRect) {
        for s in f { oval(s.p.x, s.p.y, s.r * 1.8, rgb(255, 255, 255, 0.12)); oval(s.p.x, s.p.y, s.r, rgb(255, 255, 255, 0.45 + s.r * 0.15)) }
    }
}

final class Tops: NSView {
    var list: [(id: Int, rect: NSRect)] = []             // front to back
    var piles: [Int: [CGFloat]] = [:]

    func refresh() {
        guard let origin = window?.frame.origin, let main = NSScreen.screens.first,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return }
        list = info.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, (w[kCGWindowAlpha as String] as? Double ?? 0) > 0,
                  let id = w[kCGWindowNumber as String] as? Int, let d = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: d), b.width > 120, b.height > 60 else { return nil }
            return (id, NSRect(x: b.minX - origin.x, y: main.frame.height - b.maxY - origin.y, width: b.width, height: b.height))
        }
        var next: [Int: [CGFloat]] = [:]
        for w in list {
            let n = Int(w.rect.width / col)
            next[w.id] = piles[w.id]?.count == n ? piles[w.id] : Array(repeating: 0, count: n)
        }
        piles = next
        needsDisplay = true
    }
    func hidden(_ p: NSPoint, _ i: Int) -> Bool { list[..<i].contains { $0.rect.contains(p) } }
    func catchFlake(_ x: CGFloat, _ old: CGFloat, _ new: CGFloat) {
        for (i, w) in list.enumerated() {
            let top = w.rect.maxY
            guard old >= top, new < top, top < bounds.height - 40, x >= w.rect.minX, x < w.rect.maxX,
                  !hidden(NSPoint(x: x, y: top), i), var p = piles[w.id] else { continue }
            let c = Int((x - w.rect.minX) / col)
            for j in (c-1)...(c+1) where p.indices.contains(j) { p[j] = min(14, p[j] + (j == c ? 2 : 1)) }
            piles[w.id] = p
            return
        }
    }
    override func draw(_ d: NSRect) {
        for (i, w) in list.enumerated() {
            for (j, v) in (piles[w.id] ?? []).enumerated() where v > 0 {
                let x = w.rect.minX + CGFloat(j) * col, top = w.rect.maxY
                if !hidden(NSPoint(x: x + col/2, y: top), i) { box(x - 1, top - 2, col + 2, v + 2, rgb(245, 250, 255), min(4, v/2 + 1)) }
            }
        }
    }
}

func soft(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ inner: NSColor, _ outer: NSColor) {
    NSGradient(starting: inner, ending: outer)?.draw(in: NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: r*2, height: r*2)), relativeCenterPosition: NSPoint(x: -0.3, y: 0.35))
}

final class Ball {
    var x: CGFloat, y: CGFloat, r: CGFloat
    var vy: CGFloat = 0, spin: CGFloat = 0
    var level = 0
    var on: Ball?                       // the ball underneath
    var root: Ball { on?.root ?? self }
    init(x: CGFloat, r: CGFloat) { self.x = x; self.r = r; y = r }
}

final class Ground: NSView {
    var h: [CGFloat] = []
    var balls: [Ball] = []
    var rolling: Ball?, held: Ball?
    var bits: [(x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, r: CGFloat)] = []
    var puffs: [(x: CGFloat, y: CGFloat, r: CGFloat, a: CGFloat)] = []
    var truckX: CGFloat?, load: CGFloat = 0, tick = 0, wind: CGFloat = 0
    var last = NSEvent.mouseLocation, wasDown = false
    let scale: CGFloat = 0.5

    override init(frame: NSRect) {
        super.init(frame: frame)
        h = Array(repeating: 12, count: Int(frame.width / col) + 2)
    }
    required init?(coder: NSCoder) { fatalError() }

    func index(_ x: CGFloat) -> Int { max(0, min(h.count - 1, Int(x / col))) }
    func add(_ x: CGFloat) {
        let i = index(x)
        for (o, a) in [(-2, 0.3), (-1, 0.7), (0, 1.0), (1, 0.7), (2, 0.3)] where h.indices.contains(i + o) {
            h[i + o] = max(h[i + o], min(maxSnow, h[i + o] + CGFloat(a) * 0.9))
        }
    }
    func startTruck() { if truckX == nil { truckX = -230 * scale; load = 0 } }

    func shatter(_ b: Ball) {
        guard let k = balls.firstIndex(where: { $0 === b }) else { return }
        balls.remove(at: k)
        if rolling === b { rolling = nil }
        for _ in 0..<Int(b.r * 1.5) {
            bits.append((b.x + .random(in: -b.r...b.r) * 0.7, b.y + .random(in: -b.r...b.r) * 0.7,
                         .random(in: -2.5...2.5), .random(in: -1...4), .random(in: 1.5...max(2, b.r * 0.18))))
        }
        let w = b.r * 1.7
        for j in index(b.x - w)...index(b.x + w) {
            h[j] = min(maxSnow, h[j] + b.r * 0.5 * max(0, 1 - abs(CGFloat(j) * col - b.x) / w))
        }
    }
    func shatterStack(_ b: Ball) {
        let base = b.root
        balls.filter { $0.root === base }.forEach(shatter)
    }

    func step() {
        guard let win = window else { return }
        tick += 1
        let g = NSEvent.mouseLocation
        let m = NSPoint(x: g.x - win.frame.minX, y: g.y - win.frame.minY)
        let dx = g.x - last.x
        last = g
        let down = NSEvent.pressedMouseButtons & 1 == 1
        let hover = balls.last { hypot($0.x - m.x, $0.y - m.y) < $0.r }

        if down && !wasDown { held = hover; if held != nil { rolling = nil; held?.on = nil } }
        if !down { held = nil }
        wasDown = down
        if let b = held { b.x = m.x; b.y = max(b.r, m.y); b.vy = 0 }

        let inside = m.x >= 0 && m.x <= bounds.width && m.y >= 0
        if !down && inside && abs(dx) > 0.5 {
            if rolling == nil && m.y < h[index(m.x)] + 10 {
                if let b = hover, b.level == 0 { rolling = b }
                else if h[index(m.x)] > 4 { let b = Ball(x: m.x, r: 7); balls.append(b); rolling = b }
            }
            if let b = rolling {
                b.x += (m.x - b.x) * 0.35
                b.spin -= dx / b.r
                var taken: CGFloat = 0
                for i in index(b.x - b.r * 0.6)...index(b.x + b.r * 0.6) {
                    let t = min(h[i], 1.5); h[i] -= t; taken += t
                }
                b.r = min(55, sqrt(b.r * b.r + taken * 2))
                // a clearly bigger ball smashes whatever it hits
                if let o = balls.first(where: { $0 !== b && $0.root !== b.root && b.r > $0.r * 1.1 && hypot($0.x - b.x, $0.y - b.y) < (b.r + $0.r) * 0.8 }) {
                    shatterStack(o)
                }
            }
        }
        if let b = rolling, !inside || m.y > b.r * 2 + 30 { rolling = nil }

        var placed: [Ball] = [], crushed: [Ball] = [], broken: [Ball] = []
        for b in balls.sorted(by: { $0.y < $1.y }) where b !== held {
            b.vy -= 0.6
            var floor = b.r * 0.9 + 3
            var under: Ball?
            if b !== rolling {
                for o in placed where abs(o.x - b.x) < (o.r + b.r) * 0.5 && b.y > o.y {
                    let top = o.y + (o.r + b.r) * 0.82
                    if top <= floor || b.y + b.vy > top { continue }
                    if b.r > o.r * 1.1 { crushed.append(o); continue }
                    floor = top
                    // max 3 levels, each smaller than the one below; the third needs a big base
                    let fits = b.r <= o.r * 0.85 && !placed.contains { $0.on === o }
                        && (o.level == 0 || (o.level == 1 && o.root.r >= 26))
                    if fits { under = o; b.x += (o.x - b.x) * 0.08 }
                    else { under = nil; b.x += b.x < o.x ? -2 : 2 }
                }
            }
            b.y += b.vy
            if b.y <= floor {
                if b.vy < -12 { broken.append(b) }        // dropped from high up
                b.y = floor; b.vy = 0; b.on = under
            } else { b.on = nil }
            b.level = b.on.map { $0.level + 1 } ?? 0
            placed.append(b)
        }
        crushed.forEach(shatterStack)
        broken.forEach(shatter)

        for i in bits.indices { bits[i].vy -= 0.3; bits[i].x += bits[i].vx; bits[i].y += bits[i].vy }
        bits.removeAll { $0.y < h[index($0.x)] }

        if var x = truckX {
            x += 0.8
            let blade = x + 196 * scale
            for i in 0..<h.count where CGFloat(i) * col < blade && CGFloat(i) * col > x {
                load = min(30, load + h[i] * 0.02)
                h[i] *= 0.92
            }
            let loose = balls.filter { a in a.level == 0 && a !== held && abs(a.x - blade) < 12 && !balls.contains { $0.on === a } }
            loose.forEach(shatter)
            if tick % 7 == 0 { puffs.append((x + 30 * scale, 124 * scale, 3, 0.55)) }
            truckX = x > bounds.width + 20 ? nil : x
        }
        for i in puffs.indices {
            puffs[i].x += wind * 0.6 - 0.25 + .random(in: -0.2...0.2)
            puffs[i].y += 0.45
            puffs[i].r += 0.16
            puffs[i].a -= 0.004
        }
        puffs.removeAll { $0.a <= 0 }

        win.ignoresMouseEvents = hover == nil && held == nil
        needsDisplay = true
    }

    override func draw(_ d: NSRect) {
        let p = NSBezierPath()
        p.move(to: .zero)
        p.line(to: NSPoint(x: 0, y: h[0]))
        var prev = NSPoint(x: 0, y: h[0])
        for i in 1..<h.count {                  // smooth drifts
            let v = (h[i-1] + h[i] * 2 + h[min(i+1, h.count-1)]) / 4
            let next = NSPoint(x: CGFloat(i) * col, y: v)
            p.curve(to: next, controlPoint1: NSPoint(x: prev.x + col/2, y: prev.y), controlPoint2: NSPoint(x: next.x - col/2, y: v))
            prev = next
        }
        p.line(to: NSPoint(x: prev.x, y: 0))
        NSGradient(starting: rgb(205, 220, 242), ending: rgb(252, 254, 255))?.draw(in: p, angle: 90)
        if let x = truckX { drawTruck(x) }
        for q in puffs { soft(q.x, q.y, q.r, rgb(150, 158, 170, q.a), rgb(190, 196, 206, 0)) }
        for b in balls { drawBall(b) }
        for s in bits { oval(s.x, s.y, s.r, rgb(235, 243, 255)) }
    }

    func drawBall(_ b: Ball) {
        let r = b.r
        soft(b.x, b.y, r, rgb(255, 255, 255), rgb(190, 209, 238))
        for k in 0..<12 {                       // packed-snow grain, turns as it rolls
            let a = b.spin + CGFloat(k) * 2.4, q = r * (0.25 + CGFloat(k % 5) * 0.13)
            oval(b.x + cos(a) * q, b.y + sin(a) * q, max(0.8, r * 0.04), rgb(185, 204, 232, 0.6))
        }
        let dark = rgb(45, 50, 65), covered = balls.contains { $0.on === b }
        if b.level > 0 && !covered {            // head
            for s: CGFloat in [-1, 1] { oval(b.x + s*r*0.3, b.y + r*0.25, r*0.1, dark) }
            line(NSPoint(x: b.x, y: b.y), NSPoint(x: b.x + r*0.8, y: b.y - r*0.1), rgb(245, 140, 40), max(2, r*0.17))
        } else if covered && balls.contains(where: { a in a.on === b && !balls.contains { $0.on === a } }) {
            for s: CGFloat in [-1, 1] {         // body under the head: arms and buttons
                line(NSPoint(x: b.x + s*r*0.85, y: b.y), NSPoint(x: b.x + s*r*1.7, y: b.y + r*0.55), rgb(115, 78, 55), max(2, r*0.09))
                oval(b.x, b.y + s*r*0.25, r*0.09, dark)
            }
        }
    }

    func drawTruck(_ x: CGFloat) {
        let red = rgb(232, 62, 100), deep = rgb(170, 32, 72), navy = rgb(32, 40, 60), steel = rgb(130, 142, 160)
        let glass = rgb(60, 90, 125), white = rgb(255, 255, 255)
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: x, yBy: 3); t.scale(by: scale); t.concat()
        let y: CGFloat = sin(CGFloat(tick) * 0.3) * 0.8            // engine shake
        box(24, y+60, 12, 62, steel, 3); box(21, y+118, 18, 8, navy, 2)     // exhaust
        box(0, y+22, 156, 16, navy, 4)                  // chassis
        box(4, y+34, 148, 30, deep, 8); box(4, y+40, 148, 24, red, 8)
        box(50, y+58, 72, 54, red, 10)                  // cab
        box(56, y+68, 29, 36, glass); box(89, y+68, 27, 36, glass)
        for gx: CGFloat in [62, 95] { line(NSPoint(x: gx, y: y+74), NSPoint(x: gx+12, y: y+98), rgb(255, 255, 255, 0.45), 3) }
        line(NSPoint(x: 87, y: y+42), NSPoint(x: 87, y: y+106), deep, 2)    // door
        box(91, y+58, 9, 3, navy, 1)                    // handle
        line(NSPoint(x: 118, y: y+80), NSPoint(x: 129, y: y+84), navy, 3); box(127, y+76, 6, 17, navy, 2)  // mirror
        box(52, y+109, 68, 7, white, 3); box(62, y+113, 30, 6, white, 3)    // snow on roof
        let lit = tick / 20 % 2 == 0
        box(100, y+116, 11, 10, rgb(255, lit ? 185 : 130, 30), 3)          // beacon
        if lit { soft(105, y+122, 20, rgb(255, 190, 40, 0.5), rgb(255, 190, 40, 0)) }
        for i in 0..<4 { box(128 + CGFloat(i)*6, y+43, 3, 16, navy, 1) }    // grille
        oval(152, y+55, 5, rgb(255, 232, 140)); box(6, y+48, 6, 10, rgb(255, 90, 60), 2)
        for wx: CGFloat in [32, 122] {
            oval(wx, 25, 28, deep); oval(wx, 23, 25, navy)
            for k in 0..<12 {                           // tyre tread
                let a = -(x / scale) / 25 + CGFloat(k) * .pi / 6
                oval(wx + cos(a)*22, 23 + sin(a)*22, 2.5, rgb(70, 80, 100))
                if k % 2 == 0 { line(NSPoint(x: wx, y: 23), NSPoint(x: wx + cos(a)*11, y: 23 + sin(a)*11), steel, 2) }
            }
            oval(wx, 23, 5, red)
        }
        line(NSPoint(x: 140, y: y+44), NSPoint(x: 176, y: 24), steel, 6)    // hydraulic arm
        soft(196, 10 + load*0.3, 8 + load*0.6, white, rgb(205, 220, 242))
        let blade = NSBezierPath()
        blade.move(to: NSPoint(x: 170, y: 44)); blade.curve(to: NSPoint(x: 198, y: 2), controlPoint1: NSPoint(x: 176, y: 20), controlPoint2: NSPoint(x: 182, y: 6))
        blade.line(to: NSPoint(x: 172, y: 2)); blade.close(); deep.setFill(); blade.fill()
        line(NSPoint(x: 172, y: 3), NSPoint(x: 198, y: 3), steel, 4)
        NSGraphicsContext.restoreGraphicsState()
    }
}

final class App: NSObject, NSApplicationDelegate {
    var windows: [NSWindow] = []
    var pairs: [(Flakes, Ground, Tops)] = []
    let store = UserDefaults.standard
    var amount = 0.5, wind = 0.0, settle = true, frame = 0, saving: String?
    var on = true, minutes = 5                          // 0 = random 3, 5 or 7
    var nextTruck = Date()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.title = "❄"
        let menu = NSMenu()
        func entry(_ t: String, _ a: Selector, _ tag: Int = 0) {
            let i = menu.addItem(withTitle: t, action: a, keyEquivalent: "")
            i.target = self; i.tag = tag
        }
        amount = store.object(forKey: "amount") as? Double ?? 0.5
        wind = store.double(forKey: "wind")
        settle = store.object(forKey: "settle") as? Bool ?? true
        minutes = store.object(forKey: "minutes") as? Int ?? 5
        for (t, v) in [("Snowfall: light", 0), ("Snowfall: medium", 50), ("Snowfall: heavy", 100)] { entry(t, #selector(setAmount), v) }
        menu.addItem(.separator())
        for (t, v) in [("Wind: left", -1), ("Wind: middle (calm)", 0), ("Wind: right", 1)] { entry(t, #selector(setWind), v) }
        menu.addItem(.separator())
        entry("Snow settles on windows", #selector(toggleSettle))
        menu.items.last!.state = settle ? .on : .off
        entry("Shake off all the snow", #selector(shake))
        entry("Open at login", #selector(login))
        menu.items.last!.state = SMAppService.mainApp.status == .enabled ? .on : .off
        entry("Snow season on/off", #selector(toggle))
        entry("Send truck now", #selector(truckNow))
        entry("Truck every 3 min", #selector(pick), 3)
        entry("Truck every 5 min", #selector(pick), 5)
        entry("Truck every 7 min", #selector(pick), 7)
        entry("Truck at random (3, 5 or 7)", #selector(pick), 0)
        entry("Clear snowballs", #selector(clear))
        entry("Quit", #selector(quit))
        item.menu = menu
        mark()
        build(); schedule()
        NotificationCenter.default.addObserver(self, selector: #selector(build), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        let t = Timer(timeInterval: 1.0/60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
    }

    func make(_ frame: NSRect, _ view: NSView, _ level: Int) {
        let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
        w.ignoresMouseEvents = true
        w.level = NSWindow.Level(rawValue: level)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.contentView = view
        if on { w.orderFrontRegardless() }
        windows.append(w)
    }

    @objc func build() {
        windows.forEach { $0.orderOut(nil) }
        windows = []; pairs = []
        for s in NSScreen.screens {
            let flakes = Flakes(frame: NSRect(origin: .zero, size: s.frame.size))
            let low = NSRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.width, height: strip)
            let ground = Ground(frame: NSRect(origin: .zero, size: low.size))
            flakes.land = { [weak ground] x in ground?.add(x) }
            make(s.frame, flakes, Int(CGWindowLevelForKey(.desktopWindow)) + 1)     // behind your windows
            let tops = Tops(frame: flakes.frame)
            flakes.cross = { [weak self, weak tops] x, a, b in if self?.settle == true { tops?.catchFlake(x, a, b) } }
            make(s.frame, tops, Int(CGWindowLevelForKey(.statusWindow)))
            make(low, ground, Int(CGWindowLevelForKey(.statusWindow)) + 1)          // over full screen apps and Dock
            pairs.append((flakes, ground, tops))
        }
    }

    func schedule() {
        let m = minutes == 0 ? [3, 5, 7].randomElement()! : minutes
        nextTruck = Date().addingTimeInterval(Double(m) * 60)
    }
    func tick() {
        guard on else { return }
        if Date() >= nextTruck { truckNow() }
        if frame % 60 == 0 { checkPower() }
        for (f, g, t) in pairs {
            f.amount += ((saving == nil ? amount : amount * 0.4) - f.amount) * 0.02    // ease into changes
            f.wind += (wind - f.wind) * 0.02
            g.wind = CGFloat(f.wind)
            if settle && frame % 6 == 0 { t.refresh() }
            f.step(); g.step()
        }
        frame += 1
    }
    func checkPower() {
        let info = ProcessInfo.processInfo
        let battery = IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue())?.takeUnretainedValue() as String? == "Battery Power"
        saving = info.isLowPowerModeEnabled ? "Low Power Mode" : info.thermalState.rawValue >= 2 ? "Mac is warm" : battery ? "On battery" : nil
        item.button?.toolTip = saving.map { "\($0): lighter snow to save power" }
    }
    func mark() {
        for i in item.menu?.items ?? [] {
            if i.action == #selector(setAmount) { i.state = i.tag == Int((amount * 2).rounded()) * 50 ? .on : .off }
            if i.action == #selector(setWind) { i.state = i.tag == Int(wind.rounded()) ? .on : .off }
        }
    }
    @objc func setAmount(_ i: NSMenuItem) { amount = Double(i.tag) / 100; store.set(amount, forKey: "amount"); mark() }
    @objc func setWind(_ i: NSMenuItem) { wind = Double(i.tag); store.set(wind, forKey: "wind"); mark() }
    @objc func toggleSettle(_ i: NSMenuItem) {
        settle.toggle(); i.state = settle ? .on : .off; store.set(settle, forKey: "settle")
        if !settle { pairs.forEach { $0.2.piles = [:]; $0.2.list = []; $0.2.needsDisplay = true } }
    }
    @objc func shake() {
        for (f, g, t) in pairs {
            for w in t.list {
                for (j, v) in (t.piles[w.id] ?? []).enumerated() where v > 3 {
                    f.f.append((NSPoint(x: w.rect.minX + CGFloat(j) * col, y: w.rect.maxY), min(3, v/3), 0))
                }
            }
            t.piles = [:]; t.needsDisplay = true
            g.h = g.h.map { _ in 0 }
        }
    }
    @objc func login(_ i: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert(); a.messageText = "Couldn’t change this. Move Snowfall to Applications and try again."; a.runModal()
        }
        i.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
    @objc func toggle() {
        on.toggle()
        windows.forEach { if on { $0.orderFrontRegardless() } else { $0.orderOut(nil) } }
        if on { schedule() }
    }
    @objc func truckNow() { pairs.forEach { $0.1.startTruck() }; schedule() }
    @objc func pick(_ i: NSMenuItem) { minutes = i.tag; store.set(minutes, forKey: "minutes"); schedule() }
    @objc func clear() { pairs.forEach { $0.1.balls = []; $0.1.rolling = nil; $0.1.held = nil } }
    @objc func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
