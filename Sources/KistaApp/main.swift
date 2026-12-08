import KistaCore
import SwiftUI

#if DEBUG
let demoScreen = ProcessInfo.processInfo.environment["KISTA_DEMO"].flatMap(DemoScreen.init(rawValue:))
#else
let demoScreen: DemoScreen? = nil
#endif

// Another Kista already answers on the socket: leave, so we do not steal its socket.
if demoScreen == nil, Wire.request(Request(cmd: "ping", cwd: "/")) != nil { exit(0) }
NSApplication.shared.setActivationPolicy(.accessory) // menu bar only, also under `swift run`
if demoScreen == nil {
  // Every window and sheet stays out of screenshots and screen sharing (agents with computer use).
  NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
    if let w = note.object as? NSWindow, w.sharingType != .none { w.sharingType = .none }
  }
}
#if DEBUG
if ProcessInfo.processInfo.environment["KISTA_DEMO_DARK"] != nil { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
if let prefix = ProcessInfo.processInfo.environment["KISTA_DEMO_SHOT"] { MainActor.assumeIsolated { demoSnapshot(to: prefix) } }
#endif
KistaMain.main()

struct KistaMain: App {
  @State private var store = Store(demo: demoScreen)

  private var iconState: MenuIcon.State {
    guard store.phase == .unlocked else { return .locked }
    return store.active.isEmpty ? .unlocked : .active
  }

  var body: some Scene {
    MenuBarExtra {
      MenuContent().environment(store)
    } label: {
      Image(nsImage: MenuIcon.image(iconState))
    }
    Window("Kista", id: "main") {
      MainView().environment(store)
    }
    .defaultSize(width: 960, height: 640)
    .defaultLaunchBehavior(demoScreen == nil ? .suppressed : .presented)
  }
}

/// Native menu (design/HANDOFF.md §4.9).
struct MenuContent: View {
  @Environment(Store.self) private var store
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    if store.phase == .unlocked {
      Text(status)
      Divider()
      Section("Projects") {
        if store.vault.projects.isEmpty { Text("No projects yet") }
        ForEach(store.vault.projects) { p in
          Menu(title(p)) {
            if p.folders.isEmpty { Text("Link a folder to turn an environment on") }
            Picker("Environment", selection: store.activeBinding(p.id)) {
              Text("Off").tag(UUID?.none)
              ForEach(p.envs) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .disabled(p.folders.isEmpty)
            Divider()
            Button("Open in Kista…") { store.selection = p.id; open() }
          }
        }
      }
      Divider()
      Button("Lock Vault") { store.lock(reason: .manual) }.keyboardShortcut("l")
    } else {
      Text("Vault locked")
      Button("Unlock with Touch ID…") { store.unlock() }
      Divider()
    }
    Button("Open Kista…") { open() }.keyboardShortcut("o")
    Divider()
    Button("Quit Kista") { NSApp.terminate(nil) }.keyboardShortcut("q")
  }

  private var status: String {
    let n = store.active.count
    return "Vault unlocked · " + (n == 0 ? "no environment on" : "\(plural(n, "environment")) on")
  }

  private func title(_ p: Project) -> String {
    let name = p.name.isEmpty ? "Untitled" : p.name
    if let env = p.envs.first(where: { $0.id == store.active[p.id] }) { return "\(name) · \(env.name)" }
    return "\(name) · \(p.folders.isEmpty ? "no folder" : "off")"
  }

  private func open() {
    openWindow(id: "main")
    NSApp.activate()
  }
}
