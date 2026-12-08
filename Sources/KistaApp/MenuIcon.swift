import AppKit

/// Menu bar runestone (option B6 in design/icons.html), drawn on the SVG's 22-unit grid.
/// Locked = dimmed outline, unlocked = outline, environment active = solid stone with the ᚲ cut out.
enum MenuIcon {
  enum State { case locked, unlocked, active }

  static func image(_ state: State) -> NSImage {
    let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
      guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
      ctx.scaleBy(x: 18 / 22, y: 18 / 22)
      ctx.setAlpha(state == .locked ? 0.42 : 1)
      ctx.beginTransparencyLayer(auxiliaryInfo: nil) // alpha applied once, so overlapping strokes do not darken

      let stone = NSBezierPath()
      stone.move(to: NSPoint(x: 7, y: 18))
      stone.curve(to: NSPoint(x: 8, y: 6), controlPoint1: NSPoint(x: 6.4, y: 14.2), controlPoint2: NSPoint(x: 6.6, y: 8.5))
      stone.curve(to: NSPoint(x: 14.1, y: 5.8), controlPoint1: NSPoint(x: 9.1, y: 3.8), controlPoint2: NSPoint(x: 12.9, y: 3.6))
      stone.curve(to: NSPoint(x: 15, y: 18), controlPoint1: NSPoint(x: 15.5, y: 8.3), controlPoint2: NSPoint(x: 15.7, y: 14.2))
      stone.close()
      let ground = NSBezierPath()
      ground.move(to: NSPoint(x: 3.5, y: 18))
      ground.line(to: NSPoint(x: 18.5, y: 18))
      let rune = NSBezierPath()
      rune.move(to: NSPoint(x: 12.6, y: 8.6))
      rune.line(to: NSPoint(x: 10, y: 11.2))
      rune.line(to: NSPoint(x: 12.6, y: 13.8))

      for p in [stone, ground] { p.lineWidth = 1.6; p.lineJoinStyle = .round; p.lineCapStyle = .round }
      rune.lineWidth = state == .active ? 1.6 : 1.4
      NSColor.black.set()
      if state == .active { stone.fill() }
      stone.stroke()
      ground.stroke()
      if state == .active { NSGraphicsContext.current?.compositingOperation = .destinationOut } // cut the rune out
      rune.stroke()

      ctx.endTransparencyLayer()
      return true
    }
    img.isTemplate = true
    img.accessibilityDescription = "Kista"
    return img
  }
}
