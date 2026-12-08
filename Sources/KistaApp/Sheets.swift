import KistaCore
import SwiftUI

struct SheetHost: View {
  let kind: SheetKind
  @Binding var sheet: SheetKind?

  var body: some View {
    switch kind {
    case .importEnv(let p, let layer, let file): ImportEnvSheet(projectID: p, destination: layer, file: file)
    case .newVariable(let p, let layer): NewVariableSheet(projectID: p, layer: layer)
    case .newProject(let importAfter):
      NewProjectSheet(importAfter: importAfter) { next in
        sheet = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { sheet = next } // after the dismiss animation
      }
    case .newEnv(let p): NewEnvSheet(projectID: p)
    case .exportBackup: ExportBackupSheet()
    case .importBackup: ImportBackupSheet()
    }
  }
}

/// Shared sheet chrome: title + subtitle, content, then Cancel / primary (design: width per sheet, padding 20, spacing 12).
struct SheetFrame<Content: View>: View {
  @Environment(\.dismiss) private var dismiss
  let title: String
  var subtitle: String?
  var icon: String?
  let width: CGFloat
  let primary: String
  var primaryEnabled = true
  let action: () -> Void
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        if let icon {
          Image(systemName: icon).font(.system(size: 16)).foregroundStyle(Color.kistaAccentText)
            .frame(width: 36, height: 36).background(Color.kistaAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.title3.weight(.semibold))
          if let subtitle { Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
        }
      }
      content
      HStack {
        Spacer()
        Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(primary, action: action).keyboardShortcut(.defaultAction).disabled(!primaryEnabled)
      }
      .padding(.top, 4)
    }
    .padding(20)
    .frame(width: width)
  }
}

/// Right-aligned form label.
private func label(_ text: String, width: CGFloat = 62) -> some View {
  Text(text).font(.system(size: 13)).frame(width: width, alignment: .trailing)
}

/// Segmented Base | environments.
private func layerPicker(_ project: Project, _ selection: Binding<UUID?>) -> some View {
  Picker("Layer", selection: selection) {
    Text("Base").tag(UUID?.none)
    ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
  }
  .pickerStyle(.segmented).labelsHidden().fixedSize()
}

private func notice(_ text: String, systemImage: String, color: Color) -> some View {
  Label(text, systemImage: systemImage).font(.system(size: 12)).foregroundStyle(color)
    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
}

/// A picked file, or a drop zone with "Choose File…".
private struct FilePicker: View {
  @Binding var file: URL?
  let prompt: String
  var showHidden = false

  var body: some View {
    Group {
      if let file {
        HStack(spacing: 10) {
          Image(systemName: "doc.text").font(.system(size: 18)).foregroundStyle(Color.kistaAccentText)
          VStack(alignment: .leading, spacing: 2) {
            Text(file.lastPathComponent).font(.system(size: 12, design: .monospaced))
            Text(details(file)).font(.system(size: 11)).foregroundStyle(.secondary)
          }
          Spacer()
          Button("Change…", action: choose)
        }
        .padding(10)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8))
      } else {
        VStack(spacing: 6) {
          Text(prompt).font(.system(size: 12)).foregroundStyle(.secondary)
          Button("Choose File…", action: choose)
        }
        .frame(maxWidth: .infinity, minHeight: 80)
        .background(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
      }
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first else { return false }
      file = url
      return true
    }
  }

  private func choose() {
    let panel = NSOpenPanel()
    panel.showsHiddenFiles = showHidden // .env is a hidden file
    if panel.runModal() == .OK { file = panel.url }
  }

  private func details(_ url: URL) -> String {
    let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
    let size = (attrs?[.size] as? Int).map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? ""
    let date = (attrs?[.modificationDate] as? Date).map { "modified " + $0.formatted(.relative(presentation: .named)) } ?? ""
    return [size, date].filter { !$0.isEmpty }.joined(separator: " · ")
  }
}

// MARK: import .env (§4.5)

struct ImportEnvSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let projectID: UUID
  @State private var destination: UUID?
  @State private var fromFile: Bool
  @State private var text = ""
  @State private var file: URL?
  @State private var deleteOriginal = false

  init(projectID: UUID, destination: UUID?, file: URL?) {
    self.projectID = projectID
    _destination = State(initialValue: destination)
    _file = State(initialValue: file)
    _fromFile = State(initialValue: file != nil)
  }

  private var project: Project { store.project(projectID) ?? Project(name: "") }
  private var source: String {
    fromFile ? file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" : text
  }

  var body: some View {
    let parsed = DotEnv.parse(source)
    let preview = ImportPreview(parsed: parsed, project: project, destination: destination)
    let n = preview.writes.count
    let keepOriginal = parsed.skipped > 0 // deleting it would lose the lines that were not imported
    SheetFrame(title: "Import .env", subtitle: "into \(project.name)", width: 560,
               primary: n == 0 ? "Nothing to import" : "Import \(plural(n, "variable"))", primaryEnabled: n > 0) {
      apply(preview, deleteOriginal: deleteOriginal && !keepOriginal)
    } content: {
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
        GridRow {
          label("Source")
          Picker("Source", selection: $fromFile) {
            Text("Paste text").tag(false)
            Text("File").tag(true)
          }
          .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        GridRow {
          Color.clear.frame(width: 62, height: 1)
          if fromFile {
            FilePicker(file: $file, prompt: "Drop a .env file here", showHidden: true)
          } else {
            TextEditor(text: $text).font(.system(size: 11.5, design: .monospaced)).scrollContentBackground(.hidden)
              .padding(6).frame(height: 104)
              .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
              .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
          }
        }
        GridRow { label("Into"); layerPicker(project, $destination) }
      }

      HStack(spacing: 6) {
        Text("Preview").font(.system(size: 12, weight: .semibold))
        Tag(text: "\(preview.count(.new)) new", style: .accent)
        Tag(text: "\(preview.count(.changed)) changed", style: .gold)
        Tag(text: "\(preview.count(.unchanged)) unchanged")
        Spacer()
        Text("values hidden").font(.system(size: 11)).foregroundStyle(.secondary)
      }
      Group {
        if preview.items.isEmpty {
          Text(fromFile ? "Choose a .env file to see what will be imported." : "Paste a .env to see what will be imported.")
            .font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          ScrollView {
            LazyVStack(spacing: 0) {
              ForEach(preview.items) { item in
                HStack(spacing: 6) {
                  Text(item.key).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(item.status == .unchanged ? Color.kistaInherited : .primary).lineLimit(1)
                  Spacer()
                  if item.status == .changed { Text("value differs").font(.system(size: 11)).foregroundStyle(.secondary) }
                  if item.overridesBase { Tag(text: "overrides Base", style: .gold) }
                  Tag(text: item.status == .new ? "new" : item.status == .changed ? "changed" : "unchanged",
                      style: item.status == .new ? .accent : item.status == .changed ? .gold : .neutral)
                }
                .padding(.horizontal, 10).frame(height: 24)
                Divider()
              }
            }
          }
        }
      }
      .frame(height: 118)
      .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
      .clipShape(RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))

      if !preview.warnings.isEmpty {
        ScrollView {
          VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(preview.warnings.enumerated()), id: \.offset) {
              Label($0.element, systemImage: "exclamationmark.triangle.fill").font(.system(size: 12))
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 76)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(Color.kistaWarning)
        .padding(10)
        .background(Color.kistaWarning.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
      }

      VStack(alignment: .leading, spacing: 2) {
        Toggle("Delete the original .env after importing", isOn: $deleteOriginal).toggleStyle(.checkbox)
        Text(keepOriginal ? "Unavailable: \(plural(parsed.skipped, "line")) could not be imported, so the original is kept."
                          : "Permanent: it skips the Trash, which would keep it readable. Only when importing from a file.")
          .font(.system(size: 11)).foregroundStyle(.secondary).padding(.leading, 20)
      }
      .disabled(!fromFile || file == nil || keepOriginal)
    }
    .dropDestination(for: URL.self) { urls, _ in
      guard let url = urls.first else { return false }
      file = url
      fromFile = true
      return true
    }
    .onAppear {
      #if DEBUG
      if store.demo == .importEnv { // sample input so the preview and warnings show in the demo
        text = "# old .env of atlas-api\nDATABASE_URL=postgres://localhost:5432/atlas\nREDIS_URL=redis://localhost:6380\nPORT=3000\nSTRIPE_SECRET_KEY=sk_test_fake\nSENTRY_DSN=https://fake@sentry.example.dev/1\nSMTP_HOST=smtp.example.dev\nFEATURE_FLAGS\nSTRIPE_SECRET_KEY=sk_test_fake_2"
      }
      #endif
    }
  }

  private func apply(_ preview: ImportPreview, deleteOriginal: Bool) {
    var p = project
    for (k, v) in preview.writes { p.setVar(k, v, in: destination) }
    store.binding(project: projectID).wrappedValue = p // saves the vault (didSet)
    // Only delete the other copy if that save worked. The Trash would still hold it in plain text, so it is permanent.
    if deleteOriginal, fromFile, let file {
      if store.saveError != nil {
        store.message = "The vault was not saved, so \(file.lastPathComponent) was kept."
      } else if confirm("Permanently delete \(abbreviated(file.path))?") {
        do { try FileManager.default.removeItem(at: file) }
        catch { store.message = "Imported, but could not delete \(file.path): \(error.localizedDescription)" }
      }
    }
    dismiss()
  }
}

// MARK: new variable / project / environment (§4.8)

struct NewVariableSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let projectID: UUID
  @State var layer: UUID?
  @State private var key = ""
  @State private var value = ""
  @State private var showValue = false

  private var project: Project { store.project(projectID) ?? Project(name: "") }
  private var layerName: String { layer.flatMap { id in project.envs.first { $0.id == id }?.name } ?? "Base" }
  private var problem: String? { key.isEmpty ? nil : DotEnv.keyProblem(key) }

  var body: some View {
    SheetFrame(title: "New Variable", subtitle: "in \(project.name)", width: 460, primary: "Add",
               primaryEnabled: !key.isEmpty && problem == nil) {
      store.binding(project: projectID).wrappedValue.setVar(key, value, in: layer)
      dismiss()
    } content: {
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
        GridRow {
          label("Key", width: 50)
          TextField("DATABASE_URL", text: $key).font(.system(size: 12, design: .monospaced))
            .onChange(of: key) { // KEY_STYLE as you type
              let fixed = key.uppercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "-", with: "_")
              if fixed != key { key = fixed }
            }
        }
        GridRow {
          label("Value", width: 50)
          HStack(spacing: 6) {
            Group {
              if showValue { TextField("value", text: $value) } else { SecureField("value", text: $value) }
            }
            .font(.system(size: 12, design: .monospaced))
            Button { showValue.toggle() } label: { Image(systemName: showValue ? "eye.slash" : "eye") }
              .buttonStyle(.borderless).help(showValue ? "Hide value" : "Show value")
          }
        }
        GridRow { label("Layer", width: 50); layerPicker(project, $layer) }
      }
      if let problem {
        notice(problem, systemImage: "xmark.octagon.fill", color: .kistaDanger)
      } else if !key.isEmpty, (layer.flatMap { id in project.envs.first { $0.id == id }?.vars } ?? project.base)[key] != nil {
        notice("\(key) already exists in \(layerName); the value will be replaced.", systemImage: "exclamationmark.triangle.fill", color: .kistaWarning)
      } else if !key.isEmpty, layer != nil, project.base[key] != nil {
        notice("Will override the Base value in \(layerName).", systemImage: "square.3.layers.3d", color: .kistaGoldText)
      }
    }
  }
}

struct NewProjectSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let importAfter: Bool
  let next: (SheetKind) -> Void
  @State private var name = ""
  @State private var folder: String?
  @State private var envs: Set<String> = ["local", "staging"]
  @State private var importFound = true

  private let envChoices = ["local", "staging", "production"]
  private var foundEnv: URL? {
    folder.map { URL(fileURLWithPath: $0).appending(path: ".env") }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
  }
  private var taken: Project? { folder.flatMap { f in store.vault.projects.first { $0.folders.contains(f) } } }

  var body: some View {
    SheetFrame(title: "New Project", width: 480, primary: "Create",
               primaryEnabled: !name.trimmingCharacters(in: .whitespaces).isEmpty && taken == nil) {
      create()
    } content: {
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
        GridRow { label("Name", width: 96); TextField("Atlas API", text: $name) }
        GridRow {
          label("Folder", width: 96)
          HStack(spacing: 8) {
            if let folder {
              Text(abbreviated(folder)).font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            }
            Button(folder == nil ? "Choose Folder…" : "Change…", action: pick)
          }
        }
        GridRow {
          label("Environments", width: 96)
          HStack(spacing: 14) {
            ForEach(envChoices, id: \.self) { e in
              Toggle(e, isOn: Binding(get: { envs.contains(e) }, set: { if $0 { envs.insert(e) } else { envs.remove(e) } }))
                .toggleStyle(.checkbox).font(.system(size: 12, design: .monospaced))
            }
          }
        }
      }
      if let taken {
        notice("This folder already belongs to \(taken.name).", systemImage: "exclamationmark.triangle.fill", color: .kistaWarning)
      } else if foundEnv != nil {
        VStack(alignment: .leading, spacing: 6) {
          Label("This folder has a .env file.", systemImage: "doc.text").font(.system(size: 12, weight: .medium))
          Toggle("Import it into Base after creating", isOn: $importFound).toggleStyle(.checkbox).font(.system(size: 12))
        }
        .foregroundStyle(Color.kistaAccentText)
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.kistaAccent.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
      }
    }
  }

  private func pick() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    guard panel.runModal() == .OK, let url = panel.url else { return }
    folder = realPath(url.path)
    if name.isEmpty { name = url.lastPathComponent }
  }

  private func create() {
    let p = Project(name: name.trimmingCharacters(in: .whitespaces), folders: folder.map { [$0] } ?? [],
                    envs: envChoices.filter(envs.contains).map { Env(name: $0) })
    store.vault.projects.append(p)
    store.selection = p.id
    if let found = foundEnv, importFound {
      next(.importEnv(project: p.id, layer: nil, file: found))
    } else if importAfter {
      next(.importEnv(project: p.id, layer: nil, file: nil))
    } else {
      dismiss()
    }
  }
}

struct NewEnvSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  let projectID: UUID
  @State private var name = ""

  private var project: Project { store.project(projectID) ?? Project(name: "") }
  private var clean: String { name.trimmingCharacters(in: .whitespaces).lowercased() }
  private var exists: Bool { project.envs.contains { $0.name == clean } }

  var body: some View {
    SheetFrame(title: "New Environment in \(project.name)", subtitle: "Starts empty and inherits everything from Base.",
               width: 380, primary: "Create", primaryEnabled: !clean.isEmpty && !exists) {
      let e = Env(name: clean)
      store.binding(project: projectID).wrappedValue.envs.append(e)
      store.focusLayer = e.id
      dismiss()
    } content: {
      TextField("production", text: $name).font(.system(size: 12, design: .monospaced))
      if exists { notice("\(project.name) already has \(clean).", systemImage: "exclamationmark.triangle.fill", color: .kistaWarning) }
    }
  }
}

// MARK: backup (§4.6, §4.7)

struct ExportBackupSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var password = ""
  @State private var confirmation = ""

  private var strength: Int { password.isEmpty ? 0 : password.count < 8 ? 1 : password.count < 12 ? 2 : password.count < 16 ? 3 : 4 }
  private var ready: Bool { password.count >= 8 && password == confirmation }

  var body: some View {
    let v = store.vault
    let envCount = v.projects.reduce(0) { $0 + $1.envs.count }
    let varCount = v.projects.reduce(0) { $0 + $1.base.count + $1.envs.reduce(0) { $0 + $1.vars.count } }
    SheetFrame(title: "Export Vault Backup",
               subtitle: "Creates a .kistabak file encrypted with a password of your choice. Without that password nobody can open the backup, not even you.",
               icon: "square.and.arrow.up", width: 460, primary: "Export…", primaryEnabled: ready) {
      export()
    } content: {
      Label("\(plural(v.projects.count, "project")) · \(plural(envCount, "environment")) · \(plural(varCount, "variable"))",
            systemImage: "shippingbox")
        .font(.system(size: 12)).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8))
      Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 10) {
        GridRow { label("Password", width: 120); SecureField("", text: $password) }
        GridRow { label("Confirm password", width: 120); SecureField("", text: $confirmation) }
        GridRow {
          Color.clear.frame(width: 120, height: 1)
          VStack(spacing: 6) {
            HStack(spacing: 4) {
              ForEach(1...4, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i <= strength ? meterColor : Color.primary.opacity(0.1)).frame(height: 4)
              }
            }
            HStack {
              Text(["", "Weak · use at least 8 characters", "Fair", "Good", "Strong"][strength])
              Spacer()
              if !confirmation.isEmpty {
                Text(password == confirmation ? "Passwords match" : "Passwords don't match")
                  .foregroundStyle(password == confirmation ? Color.kistaAccentText : Color.kistaDanger)
              }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
          }
        }
      }
    }
  }

  private var meterColor: Color { strength <= 1 ? .kistaDanger : strength == 2 ? .kistaWarning : .kistaAccent }

  private func export() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "kista-\(Date().formatted(.iso8601.year().month().day())).kistabak"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      try store.exportBackup(to: url, password: password)
      dismiss()
      store.message = "Backup saved to \(abbreviated(url.path))."
    } catch { store.message = "Could not save the backup: \(error.localizedDescription)" }
  }
}

struct ImportBackupSheet: View {
  @Environment(Store.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var file: URL?
  @State private var password = ""
  @State private var replace = false
  @State private var failed = false

  var body: some View {
    SheetFrame(title: "Import Backup", subtitle: "Choose a .kistabak file and type the password used to export it.",
               icon: "square.and.arrow.down", width: 460, primary: "Import",
               primaryEnabled: file != nil && !password.isEmpty) {
      guard let file else { return }
      do {
        try store.importBackup(from: file, password: password, replace: replace)
        dismiss()
      } catch { failed = true }
    } content: {
      FilePicker(file: $file, prompt: "Drop a .kistabak file here")
      SecureField("Backup password", text: $password).onChange(of: password) { failed = false }
      if failed { notice("Wrong password, or not a Kista backup.", systemImage: "xmark.octagon.fill", color: .kistaDanger) }
      if store.phase == .unlocked {
        Picker("", selection: $replace) {
          Text("Merge with the current vault").tag(false)
          Text("Replace the current vault").tag(true)
        }
        .pickerStyle(.radioGroup).labelsHidden()
      } else {
        notice("This Mac's vault can't be opened. It moves to Old vaults and the backup becomes the current vault, with a new key in the Keychain.",
               systemImage: "exclamationmark.triangle.fill", color: .kistaWarning)
      }
    }
  }
}

@MainActor func confirm(_ text: String) -> Bool {
  let alert = NSAlert()
  alert.messageText = text
  alert.addButton(withTitle: "Delete")
  alert.addButton(withTitle: "Cancel")
  return alert.runModal() == .alertFirstButtonReturn
}
