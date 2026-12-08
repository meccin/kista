import AppKit
import CryptoKit
import KistaCore
import LocalAuthentication
import Observation
import Security
import SwiftUI

enum Phase: Equatable { case locked, missingKey(String), unlocked }
enum LockReason { case launch, manual, screen, sleep, idle }

/// What the socket server reads (another thread). The app swaps the whole value on every change.
final class SharedSnapshot: @unchecked Sendable {
  private let lock = NSLock()
  private var value = Snapshot(vault: nil, active: [:], revision: 0)
  func set(_ s: Snapshot) { lock.withLock { value = s } }
  func get() -> Snapshot { lock.withLock { value } }
}

@Observable @MainActor final class Store {
  static let dir = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Library/Application Support/Kista")
  static let vaultURL = dir.appending(path: "vault")
  static let oldVaults = dir.appending(path: "Old vaults")
  static let idleLimit: TimeInterval = 8 * 3600

  var phase: Phase = .locked { didSet { publish() } }
  var vault = Vault() {
    didSet {
      if phase == .unlocked, vault != oldValue { save() }
      publish()
    }
  }
  var active: [UUID: UUID] = [:] { didSet { publish() } } // project → environment; memory only, never on disk
  var selection: UUID? // project shown in the window; the menu bar can set it
  var focusLayer: UUID? // a sheet that created an environment asks the detail view to show it
  var message: String?
  var lockReason = LockReason.launch
  var lockedAt: Date?
  /// Error from the last save (nil = written). Anything that deletes outside data (the imported .env) checks this first.
  @ObservationIgnored private(set) var saveError: Error?

  let demo: DemoScreen? // DEBUG only: fake vault, no Keychain, no socket, no disk
  @ObservationIgnored private var key: SymmetricKey?
  // Starts random: a shell left idle across an app restart must not match its old token against the new one.
  @ObservationIgnored private var revision = Int.random(in: 1...1_000_000_000)
  @ObservationIgnored private let shared = SharedSnapshot()

  init(demo: DemoScreen? = nil) {
    self.demo = demo
    if let demo { loadDemo(demo); return }
    let shared = shared
    do {
      let fd = try Wire.listen()
      Thread.detachNewThread { Wire.serve(fd) { shared.get().respond($0) } }
    } catch { message = "Could not open the socket: \(error.localizedDescription)" }

    DistributedNotificationCenter.default().addObserver(
      forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.lock(reason: .screen) } }
    NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.lock(reason: .sleep) } }
    Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle > Self.idleLimit { self?.lock(reason: .idle) }
      }
    }
  }

  // MARK: lock / unlock

  func unlock() {
    if demo != nil { phase = .unlocked; return }
    LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "unlock the vault") { ok, error in
      Task { @MainActor in
        if ok { self.open(); return }
        let cancelled: [LAError.Code] = [.userCancel, .appCancel, .systemCancel]
        if let e = error as? LAError, cancelled.contains(e.code) { return } // the user said no; nothing to report
        self.message = error?.localizedDescription
      }
    }
  }

  /// Only runs after Touch ID/password. Never writes over a vault it could not open.
  private func open() {
    let exists = FileManager.default.fileExists(atPath: Self.vaultURL.path)
    switch Keychain.read() {
    case .failed(let status):
      message = "The Keychain refused the vault key (\(status))."
    case .notFound where exists:
      phase = .missingKey("The vault file is on this Mac, but the key that decrypts it isn't in the Keychain.")
    case .notFound: // first run
      let k = SymmetricKey(size: .bits256)
      let status = Keychain.set(k.withUnsafeBytes { Data($0) })
      guard status == errSecSuccess else { message = "Could not save the key to the Keychain (\(status))."; return }
      key = k
      phase = .unlocked
      save()
    case .found(let data):
      let k = SymmetricKey(data: data)
      if exists {
        guard let blob = try? Data(contentsOf: Self.vaultURL), let plain = try? Crypto.open(blob, key: k)
        else { phase = .missingKey("The key in the Keychain does not open this vault file."); return }
        guard let v = try? JSONDecoder().decode(Vault.self, from: plain)
        else { phase = .missingKey("The vault opened, but its format was not recognized."); return }
        vault = v // still locked: does not write back
      }
      key = k
      active = active.filter { pid, eid in vault.projects.first { $0.id == pid }?.envs.contains { $0.id == eid } == true }
      phase = .unlocked
    }
  }

  /// Keeps `active` (IDs only): the next unlock restores what was on.
  func lock(reason: LockReason) {
    guard phase == .unlocked else { return }
    lockReason = reason
    lockedAt = Date()
    phase = .locked
    key = nil
    vault = Vault()
  }

  private func save() {
    guard demo == nil, let key else { return }
    do {
      let sealed = try Crypto.seal(JSONEncoder().encode(vault), key: key)
      try FileManager.default.createDirectory(at: Self.dir, withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
      try sealed.write(to: Self.vaultURL, options: .atomic) // tmp + rename
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Self.vaultURL.path)
      revision += 1
      saveError = nil
      publish()
    } catch {
      saveError = error
      message = "Could not save the vault: \(error.localizedDescription)"
    }
  }

  private func publish() {
    shared.set(Snapshot(vault: phase == .unlocked ? vault : nil, active: active, revision: revision))
  }

  // MARK: activation

  /// A project needs a linked folder before an environment can be on (the hook matches by folder).
  func setActive(_ env: UUID?, for pid: UUID) {
    if env != nil, vault.projects.first(where: { $0.id == pid })?.folders.isEmpty != false { return }
    active[pid] = env
  }

  func activeBinding(_ pid: UUID) -> Binding<UUID?> {
    Binding(get: { self.active[pid] }, set: { self.setActive($0, for: pid) })
  }

  // MARK: backup and recovery

  func exportBackup(to url: URL, password: String) throws {
    try Crypto.backup(JSONEncoder().encode(vault), password: password).write(to: url, options: .atomic)
  }

  /// Unlocked: merges (backup wins per project) or replaces. Missing key: the unreadable vault is set aside and the
  /// backup becomes the vault, with a new key.
  func importBackup(from url: URL, password: String, replace: Bool) throws {
    let v = try JSONDecoder().decode(Vault.self, from: Crypto.restore(Data(contentsOf: url), password: password))
    switch phase {
    case .unlocked:
      if replace { vault = v; return }
      var merged = vault
      for p in v.projects {
        if let i = merged.projects.firstIndex(where: { $0.id == p.id }) { merged.projects[i] = p } else { merged.projects.append(p) }
      }
      vault = merged
    case .missingKey:
      try startOver(with: v)
    case .locked:
      break // the UI only offers import when unlocked or when the key is missing
    }
  }

  /// "Create New Vault…" on the key-not-found screen.
  func createNewVault() {
    do { try startOver(with: Vault()) } catch { message = "Could not create a new vault: \(error.localizedDescription)" }
  }

  /// Nothing is deleted: the old file goes to "Old vaults" and the old key (if any) stays in the Keychain under
  /// another name, so together they still open the old vault if the key turns up.
  private func startOver(with v: Vault) throws {
    let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
      .replacingOccurrences(of: ":", with: "")
    if case .found(let old) = Keychain.read() {
      let status = Keychain.set(old, account: "vault-key.old-\(stamp)")
      guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }
    if FileManager.default.fileExists(atPath: Self.vaultURL.path) {
      try FileManager.default.createDirectory(at: Self.oldVaults, withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
      try FileManager.default.moveItem(at: Self.vaultURL, to: Self.oldVaults.appending(path: "vault-\(stamp)"))
    }
    let k = SymmetricKey(size: .bits256)
    let status = Keychain.set(k.withUnsafeBytes { Data($0) })
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    key = k
    vault = v
    phase = .unlocked
    save()
  }

  // MARK: helpers for the views

  /// Binding by id: does not crash when the project leaves the list.
  func binding(project id: UUID) -> Binding<Project> {
    Binding(get: { self.vault.projects.first { $0.id == id } ?? Project(name: "") },
            set: { p in if let i = self.vault.projects.firstIndex(where: { $0.id == id }) { self.vault.projects[i] = p } })
  }

  func project(_ id: UUID) -> Project? { vault.projects.first { $0.id == id } }

  func deleteProject(_ id: UUID) {
    if selection == id { selection = nil }
    active[id] = nil
    vault.projects.removeAll { $0.id == id }
  }

  /// Clipboard marked as concealed (clipboard managers skip it) and cleared after 60 s if it is still ours.
  func copy(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    pb.setString("", forType: .init("org.nspasteboard.ConcealedType"))
    let count = pb.changeCount
    DispatchQueue.main.asyncAfter(deadline: .now() + 60) { if pb.changeCount == count { pb.clearContents() } }
  }
}

/// The vault key: a generic password in the login Keychain. The default ACL only trusts the app that created it.
enum Keychain {
  enum Read { case found(Data), notFound, failed(OSStatus) }
  static func base(_ account: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "sh.celo.kista",
     kSecAttrAccount as String: account]
  }

  static func read(account: String = "vault-key") -> Read {
    var q = base(account)
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: CFTypeRef?
    let status = SecItemCopyMatching(q as CFDictionary, &out)
    if status == errSecItemNotFound { return .notFound }
    guard status == errSecSuccess, let data = out as? Data else { return .failed(status) }
    return .found(data)
  }

  static func set(_ data: Data, account: String = "vault-key") -> OSStatus {
    let status = SecItemUpdate(base(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    guard status == errSecItemNotFound else { return status }
    var q = base(account)
    q[kSecValueData as String] = data
    q[kSecAttrLabel as String] = "Kista vault key"
    return SecItemAdd(q as CFDictionary, nil)
  }
}
