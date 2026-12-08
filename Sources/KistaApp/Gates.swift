import KistaCore
import SwiftUI

/// §4.1: shown while the vault is locked.
struct LockedView: View {
  @Environment(Store.self) private var store

  var body: some View {
    VStack(spacing: 0) {
      Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 104, height: 104)
      Text("Vault locked").font(.title.weight(.semibold)).padding(.top, 10)
      Text("Unlock with Touch ID to see and edit your variables. While the vault is locked, no variable reaches the terminal.")
        .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 400).padding(.top, 8)
      Button { store.unlock() } label: { Label("Unlock with Touch ID", systemImage: "touchid") }
        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
        .keyboardShortcut(.defaultAction).padding(.top, 22)
      // The same call: .deviceOwnerAuthentication already offers the password.
      Button("Use Mac password…") { store.unlock() }
        .buttonStyle(.borderless).foregroundStyle(Color.kistaAccentText).padding(.top, 10)
      if let note = lockNote {
        Label(note, systemImage: "lock.fill").font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 30)
      }
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private var lockNote: String? {
    guard let at = store.lockedAt?.formatted(date: .omitted, time: .shortened) else { return nil }
    switch store.lockReason {
    case .screen: return "Locked when the screen locked, at \(at)"
    case .sleep: return "Locked when the Mac went to sleep, at \(at)"
    case .idle: return "Locked after 8 hours without use, at \(at)"
    case .manual: return "Locked by you, at \(at)"
    case .launch: return nil
    }
  }
}

/// §4.2: the vault file exists but the key that opens it does not. Never overwrites anything.
struct MissingKeyView: View {
  @Environment(Store.self) private var store
  let why: String
  @State private var importing = false
  @State private var confirmNew = false

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        Circle().fill(Color.kistaWarning.opacity(0.12))
        Image(systemName: "lock.trianglebadge.exclamationmark").font(.system(size: 30)).foregroundStyle(Color.kistaWarning)
      }
      .frame(width: 72, height: 72)
      Text("Vault key not found").font(.title.weight(.semibold)).padding(.top, 14)
      Text("\(why) This happens after moving to another Mac, restoring the system, or deleting the Keychain item.")
        .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 440).padding(.top, 8)
      Label(vaultLine, systemImage: "doc").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(.secondary)
        .padding(.horizontal, 10).frame(height: 26)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 7)).padding(.top, 16)
      HStack(spacing: 10) {
        Button("Import Backup…") { importing = true }.buttonStyle(.borderedProminent)
        Button("Create New Vault…") { confirmNew = true }.buttonStyle(.bordered)
      }
      .buttonBorderShape(.capsule).controlSize(.large).padding(.top, 22)
      Text("Neither option deletes the current vault: it moves to Old vaults, in case the key turns up later.")
        .font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 14)
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .sheet(isPresented: $importing) { ImportBackupSheet() }
    .confirmationDialog("Create a new, empty vault?", isPresented: $confirmNew) {
      Button("Create New Vault") { store.createNewVault() }
    } message: {
      Text("The current vault file moves to Old vaults and its key stays in the Keychain under another name. Nothing is deleted.")
    }
  }

  private var vaultLine: String {
    if store.demo != nil { return "~/Library/Application Support/Kista/vault · 12 KB" } // demo never reads the real file
    let size = (try? FileManager.default.attributesOfItem(atPath: Store.vaultURL.path)[.size] as? Int).flatMap { $0 }
    return abbreviated(Store.vaultURL.path) + (size.map { " · " + ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "")
  }
}

/// §4.4: no projects yet.
struct EmptyStateView: View {
  @Binding var sheet: SheetKind?

  var body: some View {
    VStack(spacing: 0) {
      ZStack {
        RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.kistaPetrol)
        Image(systemName: "chevron.left").font(.system(size: 30, weight: .heavy)).foregroundStyle(Color.kistaGold)
      }
      .frame(width: 72, height: 72)
      Text("Your chest is empty").font(.title.weight(.semibold)).padding(.top, 16)
      Text("Each project keeps the variables of one repository, split by environment. They reach the terminal only inside the project's folder, with no .env scattered across the disk.")
        .font(.system(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        .frame(maxWidth: 440).padding(.top, 8)
      HStack(spacing: 10) {
        Button("Create First Project") { sheet = .newProject(importAfter: false) }.buttonStyle(.borderedProminent)
        Button("Import a .env…") { sheet = .newProject(importAfter: true) }.buttonStyle(.bordered)
      }
      .buttonBorderShape(.capsule).controlSize(.large).padding(.top, 22)
      HStack(alignment: .top, spacing: 12) {
        step(1, "Create the project and link the repository folder.")
        step(2, "Import the .env or add variables to Base and each environment.")
        step(3, "Turn an environment on. Inside the folder, the terminal gets the variables.")
      }
      .frame(maxWidth: 600).padding(.top, 36)
      Button("Restore from a backup…") { sheet = .importBackup }
        .buttonStyle(.borderless).foregroundStyle(Color.kistaAccentText).font(.system(size: 12)).padding(.top, 18)
    }
    .padding(40)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .navigationTitle("Kista")
    .navigationSubtitle("No projects")
  }

  private func step(_ n: Int, _ text: String) -> some View {
    HStack(alignment: .top, spacing: 8) {
      Text("\(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.kistaAccentText)
        .frame(width: 20, height: 20).background(Color.kistaAccent.opacity(0.1), in: Circle())
      Text(text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
    }
    .padding(12)
    .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
    .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10))
  }
}
