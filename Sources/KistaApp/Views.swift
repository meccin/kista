import KistaCore
import SwiftUI

struct MainView: View {
  @Environment(Store.self) private var store
  @State private var selection: UUID?

  var body: some View {
    Group {
      switch store.phase {
      case .locked:
        ContentUnavailableView {
          Label("Vault locked", systemImage: "lock")
        } actions: { Button("Unlock…") { store.unlock() } }
      case .missingKey(let why):
        ContentUnavailableView {
          Label("Key not found", systemImage: "key.slash")
        } description: {
          Text("\(why) The vault file was not touched. To recover, import a backup.")
        } actions: { Button("Import Backup…") { importBackupFlow(store) } }
      case .unlocked:
        split
      }
    }
    .alert("Kista", isPresented: Binding(get: { store.message != nil }, set: { _ in store.message = nil })) {
    } message: { Text(store.message ?? "") }
    // Keeps the window out of screenshots and screen sharing (agents with computer use).
    .onAppear { NSApp.windows.forEach { $0.sharingType = .none } }
  }

  private var split: some View {
    NavigationSplitView {
      List(selection: $selection) {
        ForEach(store.vault.projects) { p in
          Label(p.name.isEmpty ? "Untitled" : p.name, systemImage: store.active[p.id] == nil ? "circle" : "circle.fill")
            .tag(p.id)
        }
      }
      .toolbar {
        Button {
          let p = Project(name: "New Project", envs: [Env(name: "local"), Env(name: "staging")])
          store.vault.projects.append(p)
          selection = p.id
        } label: { Image(systemName: "plus") }
      }
      .safeAreaInset(edge: .bottom) {
        VStack(alignment: .leading) {
          Button("Export Backup…") { exportBackupFlow(store) }
          Button("Import Backup…") { importBackupFlow(store) }
        }
        .buttonStyle(.link).padding()
      }
      .navigationSplitViewColumnWidth(min: 180, ideal: 210)
    } detail: {
      if let id = selection, store.vault.projects.contains(where: { $0.id == id }) {
        ProjectView(project: store.binding(project: id), onDelete: { selection = nil }).id(id)
      } else {
        ContentUnavailableView("Choose or create a project", systemImage: "shippingbox")
      }
    }
  }
}

struct ProjectView: View {
  @Environment(Store.self) private var store
  @Binding var project: Project
  var onDelete: () -> Void
  @State private var layer: UUID? // nil = Base
  @State private var revealed: Set<String> = []
  @State private var newKey = ""
  @State private var newValue = ""
  @State private var problem: String?
  @State private var importing = false
  @State private var confirmDelete = false

  private var vars: Binding<[String: String]> {
    Binding(get: { layer.flatMap { id in project.envs.first { $0.id == id }?.vars } ?? project.base },
            set: { v in
              if let id = layer { if let i = project.envs.firstIndex(where: { $0.id == id }) { project.envs[i].vars = v } }
              else { project.base = v }
            })
  }

  private func envName(_ id: UUID) -> Binding<String> {
    Binding(get: { project.envs.first { $0.id == id }?.name ?? "" },
            set: { n in if let i = project.envs.firstIndex(where: { $0.id == id }) { project.envs[i].name = n } })
  }

  var body: some View {
    Form {
      Section("Project") {
        TextField("Name", text: $project.name)
        Picker("Active", selection: store.activeBinding(project.id)) {
          Text("Off").tag(UUID?.none)
          ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
        }
      }

      Section {
        ForEach(project.folders, id: \.self) { f in
          HStack {
            Text(f).monospaced().textSelection(.enabled)
            Spacer()
            Button { project.folders.removeAll { $0 == f } } label: { Image(systemName: "minus.circle") }
          }
        }
        Button("Add Folder…", action: pickFolders)
      } header: { Text("Folders") } footer: {
        Text("Variables only appear in fish inside these folders (and subfolders), while an environment is active.")
      }

      Section {
        Picker("Layer", selection: $layer) {
          Text("Base").tag(UUID?.none)
          ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
        }
        .pickerStyle(.segmented)
        if let id = layer {
          HStack {
            TextField("Environment name", text: envName(id))
            Button("Delete Environment", role: .destructive) {
              layer = nil
              if store.active[project.id] == id { store.active[project.id] = nil }
              project.envs.removeAll { $0.id == id }
            }
          }
        }
        HStack {
          Button("New Environment") { let e = Env(name: "new"); project.envs.append(e); layer = e.id }
          Button("Import .env…") { importing = true }
          Button(layer == nil ? "Copy Base as .env" : "Copy as .env (with Base)") {
            store.copy(DotEnv.render(layer.flatMap { project.merged($0) } ?? project.base))
          }
        }
      } header: { Text("Environments") } footer: {
        Text(layer == nil ? "Base applies to every environment; an environment overrides any key it repeats."
                          : "Only this environment's variables. When active, it inherits Base.")
      }

      Section("Variables") {
        ForEach(vars.wrappedValue.keys.sorted(), id: \.self) { k in
          HStack {
            Text(k).monospaced().frame(width: 220, alignment: .leading).textSelection(.enabled)
            if revealed.contains(k) {
              TextField("", text: Binding(get: { vars.wrappedValue[k] ?? "" }, set: { vars.wrappedValue[k] = $0 }))
                .monospaced().labelsHidden()
            } else {
              Text(String(repeating: "•", count: 12)).foregroundStyle(.secondary)
              Spacer()
            }
            Button { revealed.formSymmetricDifference([k]) } label: {
              Image(systemName: revealed.contains(k) ? "eye.slash" : "eye")
            }
            Button { store.copy(vars.wrappedValue[k] ?? "") } label: { Image(systemName: "doc.on.doc") }
            Button { vars.wrappedValue[k] = nil } label: { Image(systemName: "trash") }
          }
        }
        HStack {
          TextField("KEY", text: $newKey).monospaced().frame(width: 220)
          SecureField("value", text: $newValue)
          Button("Add") {
            let k = newKey.trimmingCharacters(in: .whitespaces)
            if let p = DotEnv.keyProblem(k) { problem = p; return }
            vars.wrappedValue[k] = newValue
            newKey = ""; newValue = ""; problem = nil
          }
          .disabled(newKey.isEmpty)
        }
        if let problem { Text(problem).foregroundStyle(.red) }
      }

      Section { Button("Delete Project", role: .destructive) { confirmDelete = true } }
    }
    .formStyle(.grouped)
    .buttonStyle(.borderless)
    .onChange(of: layer) { revealed = [] }
    .sheet(isPresented: $importing) { ImportSheet(project: $project, layer: layer) }
    .confirmationDialog("Delete \(project.name) and all its variables?", isPresented: $confirmDelete) {
      Button("Delete", role: .destructive) {
        let id = project.id
        onDelete()
        store.active[id] = nil
        store.vault.projects.removeAll { $0.id == id }
      }
    }
  }

  private func pickFolders() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      let path = realPath(url.path)
      if let other = store.vault.projects.first(where: { $0.id != project.id && $0.folders.contains(path) }) {
        store.message = "\(path) already belongs to \(other.name)."
      } else if !project.folders.contains(path) {
        project.folders.append(path)
      }
    }
  }
}

struct ImportSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @Binding var project: Project
  @State var layer: UUID?
  @State private var text = ""
  @State private var source: URL?
  @State private var deleteSource = false

  private var current: [String: String] {
    layer.flatMap { id in project.envs.first { $0.id == id }?.vars } ?? project.base
  }

  var body: some View {
    let parsed = DotEnv.parse(text)
    let added = parsed.vars.keys.filter { current[$0] == nil }.count
    let changed = parsed.vars.filter { current[$0.key] != nil && current[$0.key] != $0.value }.count
    VStack(alignment: .leading, spacing: 10) {
      Text("Import .env").font(.headline)
      Picker("Into", selection: $layer) {
        Text("Base").tag(UUID?.none)
        ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
      }
      Text("Paste the contents, drop the file here, or choose a file.").foregroundStyle(.secondary)
      TextEditor(text: $text).font(.body.monospaced()).frame(minHeight: 220)
      HStack {
        Button("Choose File…", action: choose)
        if let source { Text(source.path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary) }
      }
      Text("\(added) new · \(changed) changed · \(parsed.vars.count - added - changed) unchanged. Nothing is removed.")
      ForEach(Array(parsed.warnings.enumerated()), id: \.offset) { Text($0.element).font(.caption).foregroundStyle(.orange) }
      if source != nil { Toggle("Delete the original .env after importing (permanent, skips the Trash)", isOn: $deleteSource) }
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }
        Button("Import") { apply(parsed.vars) }.keyboardShortcut(.defaultAction).disabled(parsed.vars.isEmpty)
      }
    }
    .padding()
    .frame(width: 580)
    .onAppear { NSApp.windows.forEach { $0.sharingType = .none } } // the sheet is its own window, with the .env in plain text
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first else { return false }
      load(url)
      return true
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.showsHiddenFiles = true // .env is a hidden file
    guard panel.runModal() == .OK, let url = panel.url else { return }
    load(url)
  }

  private func load(_ url: URL) {
    guard let s = try? String(contentsOf: url, encoding: .utf8) else { return }
    text = s
    source = url
  }

  private func apply(_ vars: [String: String]) {
    if let id = layer, let i = project.envs.firstIndex(where: { $0.id == id }) {
      project.envs[i].vars.merge(vars) { _, new in new }
    } else {
      project.base.merge(vars) { _, new in new }
    }
    // The merge above already saved the vault (didSet). Only delete the other copy if that save worked.
    if deleteSource, let source {
      if store.saveError != nil {
        store.message = "The vault was not saved, so \(source.lastPathComponent) was kept."
      } else if confirm("Permanently delete \(source.path)?") {
        do { try FileManager.default.removeItem(at: source) }
        catch { store.message = "Imported, but could not delete \(source.path): \(error.localizedDescription)" }
      }
    }
    dismiss()
  }
}

// MARK: backup dialogs (AppKit: password in NSSecureTextField)

@MainActor func exportBackupFlow(_ store: Store) {
  guard let password = askPassword(confirm: true) else { return }
  let panel = NSSavePanel()
  panel.nameFieldStringValue = "kista-\(Date().formatted(.iso8601.year().month().day())).kistabackup"
  guard panel.runModal() == .OK, let url = panel.url else { return }
  do { try store.exportBackup(to: url, password: password); store.message = "Backup saved to \(url.path)." }
  catch { store.message = "Could not save the backup: \(error.localizedDescription)" }
}

@MainActor func importBackupFlow(_ store: Store) {
  let panel = NSOpenPanel()
  guard panel.runModal() == .OK, let url = panel.url, let password = askPassword(confirm: false) else { return }
  if store.phase == .unlocked, !confirm("Replace the whole vault with the backup's contents?") { return }
  do { try store.importBackup(from: url, password: password) }
  catch { store.message = "Wrong password or invalid file." }
}

@MainActor func askPassword(confirm: Bool) -> String? {
  let alert = NSAlert()
  alert.messageText = "Backup password"
  alert.informativeText = confirm ? "At least 8 characters. Keep it in 1Password or similar: without it the backup cannot be opened." : ""
  let first = NSSecureTextField(frame: NSRect(x: 0, y: confirm ? 30 : 0, width: 280, height: 24))
  let second = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
  first.placeholderString = "password"
  second.placeholderString = "repeat password"
  let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: confirm ? 54 : 24))
  box.addSubview(first)
  if confirm { box.addSubview(second) }
  alert.accessoryView = box
  alert.addButton(withTitle: "OK")
  alert.addButton(withTitle: "Cancel")
  alert.window.initialFirstResponder = first
  guard alert.runModal() == .alertFirstButtonReturn, !first.stringValue.isEmpty else { return nil }
  if confirm, first.stringValue.count < 8 || first.stringValue != second.stringValue {
    let err = NSAlert()
    err.messageText = first.stringValue.count < 8 ? "The password needs at least 8 characters." : "The passwords do not match."
    err.runModal()
    return nil
  }
  return first.stringValue
}

@MainActor func confirm(_ text: String) -> Bool {
  let alert = NSAlert()
  alert.messageText = text
  alert.addButton(withTitle: "Confirm")
  alert.addButton(withTitle: "Cancel")
  return alert.runModal() == .alertFirstButtonReturn
}
