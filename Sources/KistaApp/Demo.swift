import AppKit
import KistaCore

/// Debug-only demo mode for design work: a fake in-memory vault, no Keychain, no socket, no disk, no capture
/// protection. `KISTA_DEMO=<screen> [KISTA_DEMO_DARK=1] [KISTA_DEMO_SHOT=/path/prefix] swift run KistaApp`
/// With KISTA_DEMO_SHOT it saves a PNG of each window and quits.
enum DemoScreen: String {
  case main, staging, importEnv, exportBackup, importBackup, newVariable, newProject, newEnv, locked, missingKey, empty
  case menu, menuLocked, noSelection
}

extension Store {
  func loadDemo(_ screen: DemoScreen) {
    #if DEBUG
    let local = Env(name: "local", vars: ["DATABASE_URL": "postgres://localhost:5432/atlas", "REDIS_URL": "redis://localhost:6379",
                                          "PORT": "3000", "NODE_ENV": "development"])
    let staging = Env(name: "staging", vars: ["DATABASE_URL": "postgres://stg-db.internal:5432/atlas",
                                              "SMTP_HOST": "smtp-stg.example.dev", "NODE_ENV": "staging"])
    let atlas = Project(name: "Atlas API", folders: [NSHomeDirectory() + "/dev/atlas-api"],
                        base: ["SMTP_HOST": "smtp.example.dev", "SMTP_USER": "atlas", "SMTP_PASS": "hunter2-fake",
                               "OPENAI_API_KEY": "sk-fake-123", "S3_BUCKET": "atlas-files"],
                        envs: [local, staging])
    let portal = Project(name: "Portal Web", folders: [NSHomeDirectory() + "/dev/portal-web"],
                         envs: [Env(name: "local"), Env(name: "staging")])
    let billing = Project(name: "Billing")
    vault = screen == .empty ? Vault() : Vault(projects: [atlas, portal, billing])
    active = screen == .empty ? [:] : [atlas.id: local.id]
    selection = screen == .empty || screen == .noSelection ? nil : atlas.id
    focusLayer = screen == .staging ? staging.id : local.id
    switch screen {
    case .locked, .menuLocked: lockReason = .screen; lockedAt = Date(); phase = .locked
    case .missingKey: phase = .missingKey("The vault file is on this Mac, but the key that decrypts it isn't in the Keychain.")
    default: phase = .unlocked
    }
    if let icon = NSImage(contentsOfFile: "art/icon.png") { NSApp.applicationIconImage = icon }
    #endif
  }
}

#if DEBUG
/// Saves every visible window (with its title bar and toolbar) as `<prefix>-<n>.png`, then quits.
@MainActor func demoSnapshot(to prefix: String) {
  // ponytail: cacheDisplay drops the translucent sidebar's contents; screencapture would need Screen Recording.
  DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
    var n = 0
    for window in NSApp.windows where window.isVisible && window.frame.width > 240 {
      guard let view = window.contentView?.superview ?? window.contentView,
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
      view.cacheDisplay(in: view.bounds, to: rep)
      try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(prefix)-\(n).png"))
      n += 1
    }
    exit(0)
  }
}
#endif
