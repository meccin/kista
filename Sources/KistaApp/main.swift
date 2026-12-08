import KistaCore
import SwiftUI

// Another Kista already answers on the socket: leave, so we do not steal its socket.
if Wire.request(Request(cmd: "ping", cwd: "/")) != nil { exit(0) }
NSApplication.shared.setActivationPolicy(.accessory) // menu bar only, also under `swift run`
KistaMain.main()

struct KistaMain: App {
  @State private var store = Store()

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
      MainView().environment(store).frame(minWidth: 760, minHeight: 520)
    }
    .defaultLaunchBehavior(.suppressed)
  }
}

struct MenuContent: View {
  @Environment(Store.self) private var store
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    if store.phase == .unlocked {
      if store.vault.projects.isEmpty { Text("No projects yet") }
      ForEach(store.vault.projects) { p in
        let on = p.envs.first { $0.id == store.active[p.id] }?.name
        Picker(on.map { "\(p.name) · \($0)" } ?? p.name, selection: store.activeBinding(p.id)) {
          Text("Off").tag(UUID?.none)
          ForEach(p.envs) { Text($0.name).tag(UUID?.some($0.id)) }
        }
      }
      Divider()
      Button("Lock") { store.lock() }
    } else {
      Button("Unlock…") { store.unlock() }
    }
    Button("Open Kista…") { openWindow(id: "main"); NSApp.activate() }
    Divider()
    Button("Quit") { NSApp.terminate(nil) }
  }
}
