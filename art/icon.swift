// Kista's icon: the Kaunan rune (ᚲ, the K) in gold inside a seal, on petrol blue. Option A2 in design/icons.html.
// To regenerate AppIcon.icns (at the project root):
//   DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift art/icon.swift art/icon.png
//   mkdir -p /tmp/AppIcon.iconset && for s in 16 32 128 256 512; do
//     sips -z $s $s art/icon.png --out /tmp/AppIcon.iconset/icon_${s}x${s}.png
//     sips -z $((s*2)) $((s*2)) art/icon.png --out /tmp/AppIcon.iconset/icon_${s}x${s}@2x.png; done
//   iconutil -c icns /tmp/AppIcon.iconset -o AppIcon.icns
import SwiftUI

func hex(_ v: Int, _ a: Double = 1) -> Color {
  Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, opacity: a)
}

struct Icon: View {
  let gold = hex(0xE9C46A)
  let carved = StrokeStyle(lineWidth: 112, lineCap: .butt, lineJoin: .miter)

  var rune: Path { // "<" with its vertex pulled left so the optical center sits in the middle
    var p = Path()
    p.move(to: CGPoint(x: 630, y: 318)); p.addLine(to: CGPoint(x: 420, y: 512)); p.addLine(to: CGPoint(x: 630, y: 706))
    return p
  }

  var studs: Path { // runic punctuation dots at the four points of the seal
    var p = Path()
    for (x, y) in [(512, 212), (812, 512), (512, 812), (212, 512)] {
      p.addEllipse(in: CGRect(x: x - 13, y: y - 13, width: 26, height: 26))
    }
    return p
  }

  var body: some View {
    let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
    ZStack {
      tile.fill(LinearGradient(colors: [hex(0x13606F), hex(0x072A33)], startPoint: .top, endPoint: .bottom))
        .frame(width: 824, height: 824)
      Circle().stroke(gold.opacity(0.45), lineWidth: 14).frame(width: 600, height: 600)
      Circle().stroke(gold.opacity(0.25), lineWidth: 4).frame(width: 536, height: 536)
      studs.fill(gold.opacity(0.7))
      rune.stroke(hex(0x021619, 0.55), style: carved).offset(x: 9, y: 14)
      rune.stroke(LinearGradient(colors: [hex(0xFFE49E), hex(0xC38A2C)],
                                 startPoint: UnitPoint(x: 0.5, y: 300.0 / 1024), endPoint: UnitPoint(x: 0.5, y: 724.0 / 1024)),
                  style: carved)
      rune.stroke(hex(0x9C6A1C, 0.55), style: StrokeStyle(lineWidth: 16, lineJoin: .miter))
      tile.fill(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .white.opacity(0), location: 0.5)],
                               startPoint: .top, endPoint: .bottom))
        .frame(width: 824, height: 824)
      tile.stroke(.white.opacity(0.14), lineWidth: 4).frame(width: 824, height: 824)
    }
    .frame(width: 1024, height: 1024)
  }
}

MainActor.assumeIsolated {
  let out = URL(fileURLWithPath: CommandLine.arguments[1])
  let r = ImageRenderer(content: Icon())
  r.scale = 1
  guard let cg = r.cgImage else { fatalError("render failed") }
  try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: out)
  print("ok:", out.path)
}
