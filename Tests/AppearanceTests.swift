import AppKit

@MainActor
func checkAppearance(_ d: Desk) {
    let suite = "io.github.moimksa.glidelingo.checks.UI." + UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    precondition(Appearance.load(from: prefs) == .standard)
    let edited = Appearance(transparency: 0.8, outline: .iris)
    edited.save(to: prefs)
    precondition(Appearance.load(from: prefs) == edited)
    prefs.set(1.7, forKey: "glassTransparency")
    prefs.set("unknown", forKey: "captureBorder")
    let clamped = Appearance.load(from: prefs)
    precondition(clamped.transparency == 1 && clamped.outline == .borderless)
    precondition(clamped.backdropAlpha >= 0.8 && Appearance(transparency: 0).backdropAlpha == 1)
    d.appearance = .standard
    print("PASS appearance storage, clipping and defaults")
}

@MainActor
func checkOutsideClick(_ d: Desk) {
    let frame = d.main.frame
    let outside = NSPoint(x: frame.minX - 30, y: frame.minY)
    d.outsideClick(at: NSPoint(x: frame.midX, y: frame.midY))
    precondition(d.main.isVisible)
    let previous = d.input
    let answer = d.output
    d.outsideClick(at: outside)
    precondition(!d.main.isVisible && d.input == previous && d.output == answer)
    d.showInput()
    precondition(d.main.isVisible && !d.output.isEmpty)
    print("PASS click inside, click outside, show input without losing text")
}

@MainActor
func checkShotClicks(_ d: Desk, _ shot: Shot) {
    for piece in [shot.panel!, shot.toolbar!] {
        d.outsideClick(at: NSPoint(x: piece.frame.midX, y: piece.frame.midY))
        precondition(d.shot === shot && shot.panel.isVisible && shot.toolbar.isVisible)
    }
    let toolbarFrame = shot.toolbar.frame
    d.outsideClick(at: NSPoint(x: toolbarFrame.maxX + 2000, y: toolbarFrame.maxY))
    precondition(d.shot == nil && !shot.panel.isVisible && !shot.toolbar.isVisible && !d.main.isVisible)
    let sample = Shot(image: Sample.original, at: nil, restore: true)
    d.shot = sample
    sample.blocks = Sample.blocks
    sample.rendering = Sample.translated
    sample.launch(recognize: false)
    let blank = NSEvent.mouseEvent(
        with: .leftMouseUp, location: NSPoint(x: 14, y: 12), modifierFlags: [], timestamp: 0,
        windowNumber: sample.panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    sample.canvas.mouseUp(with: blank)
    precondition(d.shot == nil && !sample.panel.isVisible && !d.main.isVisible)
    print("PASS toolbar, image, outside click and blank image dismissal without restoring editor")
}
