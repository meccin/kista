import KistaCore
import SwiftUI

#if DEBUG
let demoScreen = ProcessInfo.processInfo.environment["KISTA_DEMO"].flatMap(DemoScreen.init(rawValue:))
#else
let demoScreen: DemoScreen? = nil
#endif

// Another Kista already answers on the socket: leave, so we do not steal its socket.
if demoScreen == nil, Wire.request(Request(cmd: "ping", cwd: "/")) != nil { exit(0) }
// Menu bar only (also under `swift run`); the demo is a regular app so it can come to the front for screenshots.
NSApplication.shared.setActivationPolicy(demoScreen == nil ? .accessory : .regular)
if demoScreen == nil {
  // Every window and sheet stays out of screenshots and screen sharing (agents with computer use).
  NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: .main) { note in
    if let w = note.object as? NSWindow, w.sharingType != .none { w.sharingType = .none }
  }
}
#if DEBUG
if ProcessInfo.processInfo.environment["KISTA_DEMO_DARK"] != nil { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
if let prefix = ProcessInfo.processInfo.environment["KISTA_DEMO_SHOT"] { MainActor.assumeIsolated { demoSnapshot(to: prefix) } }
if demoScreen != nil { // bring the demo window forward so controls draw active (for screenshots)
  DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    NSApp.windows.first { $0.isVisible && $0.frame.width > 240 }?.makeKeyAndOrderFront(nil)
  }
}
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
      MenuPanel().environment(store)
    } label: {
      Image(nsImage: MenuIcon.image(iconState))
    }
    .menuBarExtraStyle(.window) // a panel, so it can follow the design (§4.9)
    Window("Kista", id: "main") {
      MainView().environment(store)
    }
    .windowStyle(.hiddenTitleBar) // no title; the content draws the title row under a transparent toolbar
    .windowToolbarStyle(.unified)
    .defaultSize(width: 960, height: 640)
    .defaultLaunchBehavior(demoScreen == nil ? .suppressed : .presented)
  }
}

/// The menu bar panel (design/HANDOFF.md §4.9): header with status, projects with their environment, then actions.
struct MenuPanel: View {
  @Environment(Store.self) private var store
  @Environment(\.openWindow) private var openWindow

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 1) {
        Text("Kista").font(.system(size: 13, weight: .semibold))
        Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
      Divider().padding(.horizontal, 8)
      if store.phase == .unlocked {
        Text("Projects").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
          .padding(.horizontal, 14).padding(.top, 8).padding(.bottom, 3)
        if store.vault.projects.isEmpty {
          Text("No projects yet").font(.system(size: 13)).foregroundStyle(.secondary).padding(.horizontal, 14).frame(height: 24)
        }
        ForEach(store.vault.projects) { ProjectMenuRow(project: $0, open: open) }
        Divider().padding(.horizontal, 8).padding(.vertical, 4)
        PanelItem(title: "Lock Vault", shortcut: "⌘L") { store.lock(reason: .manual); closePanel() }
          .keyboardShortcut("l")
      } else {
        PanelItem(title: "Unlock with Touch ID…") { closePanel(); store.unlock() }.padding(.top, 4)
        Divider().padding(.horizontal, 8).padding(.vertical, 4)
      }
      PanelItem(title: "Open Kista…", shortcut: "⌘O") { open(nil) }.keyboardShortcut("o")
      Divider().padding(.horizontal, 8).padding(.vertical, 4)
      PanelItem(title: "Quit Kista", shortcut: "⌘Q") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
    .padding(.bottom, 6)
    .frame(width: 272)
    .tint(.kistaAccent)
  }

  private var status: String {
    guard store.phase == .unlocked else { return "Vault locked" }
    let n = store.active.count
    return "Vault unlocked · " + (n == 0 ? "no environment on" : "\(plural(n, "environment")) on")
  }

  private func open(_ project: UUID?) {
    if let project { store.selection = project }
    closePanel()
    openWindow(id: "main")
    NSApp.activate()
  }
}

/// Closes the menu bar panel (the window style has no dismiss action of its own).
@MainActor func closePanel() {
  NSApp.windows.first { $0.isVisible && $0.className.contains("MenuBarExtra") }?.close()
}

/// A panel row: title, optional shortcut on the right, petrol highlight on hover.
struct PanelItem: View {
  let title: String
  var shortcut: String?
  let action: () -> Void
  @State private var hover = false

  var body: some View {
    Button(action: action) {
      HStack {
        Text(title)
        Spacer()
        if let shortcut { Text(shortcut).foregroundStyle(hover ? Color.white.opacity(0.8) : .secondary) }
      }
      .font(.system(size: 13))
      .foregroundStyle(hover ? .white : .primary)
      .padding(.horizontal, 8)
      .frame(height: 24)
      .background(hover ? Color.kistaAccent : .clear, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .padding(.horizontal, 6)
    .onHover { hover = $0 }
  }
}

/// A project in the panel: dot, name, its environment on the right; the environments open as a native submenu.
struct ProjectMenuRow: View {
  @Environment(Store.self) private var store
  let project: Project
  let open: (UUID?) -> Void
  @State private var hover = false

  var body: some View {
    let on = project.envs.first { $0.id == store.active[project.id] }
    Menu {
      if project.folders.isEmpty { Text("Link a folder to turn an environment on") }
      Picker("Environment", selection: Binding(get: { store.active[project.id] },
                                               set: { store.setActive($0, for: project.id); closePanel() })) {
        Text("Off").tag(UUID?.none)
        ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
      }
      .pickerStyle(.inline).labelsHidden().disabled(project.folders.isEmpty)
      Divider()
      Button("Open in Kista…") { open(project.id) }
    } label: {
      HStack(spacing: 8) {
        Group {
          if on != nil { Circle().fill(Color.kistaGold) } else { Circle().strokeBorder(hover ? Color.white.opacity(0.7) : Color.secondary, lineWidth: 1) }
        }
        .frame(width: 7, height: 7)
        Text(project.name.isEmpty ? "Untitled" : project.name).font(.system(size: 13)).lineLimit(1)
        Spacer(minLength: 8)
        Text(on?.name ?? (project.folders.isEmpty ? "no folder" : "off"))
          .font(.system(size: 11, design: .monospaced)).foregroundStyle(hover ? Color.white.opacity(0.85) : .secondary)
        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
          .foregroundStyle(hover ? Color.white.opacity(0.85) : .secondary)
      }
      .foregroundStyle(hover ? .white : .primary)
      .padding(.horizontal, 8)
      .frame(maxWidth: .infinity, minHeight: 24, maxHeight: 24)
      .background(hover ? Color.kistaAccent : .clear, in: RoundedRectangle(cornerRadius: 6))
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .padding(.horizontal, 6)
    .onHover { hover = $0 }
  }
}
