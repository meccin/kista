import AppKit
import SwiftUI

/// Kista's colour tokens (design/HANDOFF.md §5). Everything else uses the system's semantic colours.
extension Color {
  static let kistaAccent = dynamic(0x13606F, 0x1B7A8C)
  static let kistaAccentText = dynamic(0x13606F, 0x6CC3D1)
  static let kistaGold = dynamic(0xE9C46A, 0xE9C46A)
  static let kistaGoldText = dynamic(0x7A5A10, 0xE9C46A)
  static let kistaOnGold = dynamic(0x4A3505, 0x4A3505)
  static let kistaGoldFill = dynamic(0xE9C46A, 0xE9C46A, 0.22, 0.13)
  static let kistaGoldRow = dynamic(0xE9C46A, 0xE9C46A, 0.13, 0.07)
  static let kistaGoldLine = dynamic(0xB0841E, 0xE9C46A, 0.40, 0.32)
  static let kistaInherited = dynamic(0x737378, 0x8E8E93)
  static let kistaWarning = dynamic(0x8F5200, 0xFFB340)
  static let kistaDanger = dynamic(0xC0392B, 0xFF6B5E)
  static let kistaPetrol = dynamic(0x13606F, 0x13606F)
  static let kistaWindow = dynamic(0xFFFFFF, 0x1F1F21) // window background behind the sidebar panel
  static let kistaPanel = dynamic(0xF2F2F3, 0x2A2A2D) // sidebar panel
  static let kistaField = dynamic(0xFFFFFF, 0x2C2C2F) // search capsule and header buttons
  static let kistaHover = dynamic(0x000000, 0xFFFFFF, 0.05, 0.07)

  /// A colour that follows light/dark appearance.
  static func dynamic(_ light: UInt32, _ dark: UInt32, _ lightAlpha: CGFloat = 1, _ darkAlpha: CGFloat = 1) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
      let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      let hex = isDark ? dark : light
      return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                     blue: CGFloat(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)
    })
  }
}

/// Capsule tag used in the table, the import preview and the sidebar (h 18, 11 pt medium).
struct Tag: View {
  enum Style { case accent, gold, neutral }
  let text: String
  var style: Style = .neutral

  var body: some View {
    Text(text)
      .font(.system(size: 11, weight: .medium))
      .lineLimit(1)
      .padding(.horizontal, 7)
      .frame(height: 18)
      .foregroundStyle(style == .accent ? Color.kistaAccentText : style == .gold ? Color.kistaGoldText : Color.secondary)
      .background(style == .accent ? Color.kistaAccent.opacity(0.11) : style == .gold ? Color.kistaGoldFill : .clear, in: Capsule())
      .overlay(Capsule().strokeBorder(style == .gold ? Color.kistaGoldLine : style == .neutral ? Color(nsColor: .separatorColor) : .clear,
                                      lineWidth: 0.5))
  }
}

/// The ᚲ badge of the active-environment banner: gold when on, an outline when off.
struct RuneBadge: View {
  let on: Bool
  var size: CGFloat = 30

  var body: some View {
    ZStack {
      if on { Circle().fill(Color.kistaGold) } else { Circle().strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.5) }
      Image(systemName: "chevron.left")
        .font(.system(size: size * 0.42, weight: .heavy))
        .foregroundStyle(on ? Color.kistaOnGold : Color.secondary)
        .offset(x: -size * 0.03)
    }
    .frame(width: size, height: size)
  }
}

/// "~/dev/atlas-api" instead of "/Users/me/dev/atlas-api".
func abbreviated(_ path: String) -> String {
  let home = NSHomeDirectory()
  return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
}

/// "1 folder", "2 folders".
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
