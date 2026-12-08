import KistaCore
import SwiftUI

/// Root of the window: the gate screens, or the workspace once unlocked.
struct MainView: View {
  @Environment(Store.self) private var store

  var body: some View {
    Group {
      switch store.phase {
      case .locked: LockedView()
      case .missingKey(let why): MissingKeyView(why: why)
      case .unlocked: Workspace()
      }
    }
    .tint(.kistaAccent)
    .frame(minWidth: 820, minHeight: 520)
    .alert("Kista", isPresented: Binding(get: { store.message != nil }, set: { _ in store.message = nil })) {
    } message: { Text(store.message ?? "") }
  }
}

enum SheetKind: Identifiable {
  case importEnv(project: UUID, layer: UUID?, file: URL?)
  case newVariable(project: UUID, layer: UUID?)
  case newProject(importAfter: Bool)
  case newEnv(project: UUID)
  case exportBackup, importBackup

  var id: String {
    switch self {
    case .importEnv: "importEnv"
    case .newVariable: "newVariable"
    case .newProject: "newProject"
    case .newEnv: "newEnv"
    case .exportBackup: "exportBackup"
    case .importBackup: "importBackup"
    }
  }
}

enum Dialog: Equatable {
  case renameProject(UUID), deleteProject(UUID)
  case renameEnv(project: UUID, env: UUID), deleteEnv(project: UUID, env: UUID)
  case deleteVar(project: UUID, layer: UUID?, key: String)
}

struct Workspace: View {
  @Environment(Store.self) private var store
  @State private var sheet: SheetKind?
  @State private var dialog: Dialog?
  @State private var draft = ""

  var body: some View {
    NavigationSplitView {
      ProjectSidebar(sheet: $sheet, dialog: $dialog)
        .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 280)
    } detail: {
      if store.vault.projects.isEmpty {
        EmptyStateView(sheet: $sheet)
      } else if let id = store.selection, store.project(id) != nil {
        ProjectDetail(project: store.binding(project: id), sheet: $sheet, dialog: $dialog).id(id)
      } else {
        ContentUnavailableView("Choose a project", systemImage: "shippingbox")
      }
    }
    .sheet(item: $sheet) { SheetHost(kind: $0, sheet: $sheet) }
    .onAppear(perform: openDemoSheet)
    .onChange(of: dialog) { if dialog != nil { draft = currentName } } // never reset on dismiss: the action may run after
    // `presenting:` hands each button the dialog it was opened for, so dismissal (dialog = nil) cannot race the action.
    .alert("Rename", isPresented: binding(isRename), presenting: dialog) { d in
      TextField("Name", text: $draft)
      Button("Rename") { rename(d) }
      Button("Cancel", role: .cancel) {}
    }
    .confirmationDialog(deleteTitle, isPresented: binding(isDelete), titleVisibility: .visible, presenting: dialog) { d in
      Button("Delete", role: .destructive) { delete(d) }
    } message: { _ in Text(deleteMessage) }
  }

  private var isRename: Bool {
    switch dialog { case .renameProject, .renameEnv: true; default: false }
  }
  private var isDelete: Bool { dialog != nil && !isRename }
  private func binding(_ on: Bool) -> Binding<Bool> { Binding(get: { on }, set: { if !$0 { dialog = nil } }) }

  private var currentName: String {
    switch dialog {
    case .renameProject(let p): store.project(p)?.name ?? ""
    case .renameEnv(let p, let e): store.project(p)?.envs.first { $0.id == e }?.name ?? ""
    default: ""
    }
  }

  private func rename(_ d: Dialog) {
    let name = draft.trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return }
    switch d {
    case .renameProject(let p): store.binding(project: p).wrappedValue.name = name
    case .renameEnv(let p, let e):
      let b = store.binding(project: p)
      if let i = b.wrappedValue.envs.firstIndex(where: { $0.id == e }) { b.wrappedValue.envs[i].name = name.lowercased() }
    default: break
    }
  }

  private var deleteTitle: String {
    switch dialog {
    case .deleteProject(let p): "Delete “\(store.project(p)?.name ?? "")” and all its variables?"
    case .deleteEnv(let p, let e): "Delete the environment “\(store.project(p)?.envs.first { $0.id == e }?.name ?? "")”?"
    case .deleteVar(let p, let l, let k): "Delete \(k) from \(l.flatMap { id in store.project(p)?.envs.first { $0.id == id }?.name } ?? "Base")?"
    default: ""
    }
  }

  private var deleteMessage: String {
    switch dialog {
    case .deleteProject: return "This can't be undone. Export a backup first if you might need them."
    case .deleteEnv(let p, let e):
      let n = store.project(p)?.envs.first { $0.id == e }?.vars.count ?? 0
      return "Its \(plural(n, "variable")) go with it. Base is not affected."
    case .deleteVar(let p, let l, let k):
      guard let project = store.project(p) else { return "" }
      guard let id = l, let env = project.envs.first(where: { $0.id == id }) else {
        return "Environments that don't override this variable stop getting it."
      }
      return project.base[k] != nil ? "The Base value applies again to \(k) in \(env.name)." : "\(k) is removed from \(env.name)."
    default: return ""
    }
  }

  private func delete(_ d: Dialog) {
    switch d {
    case .deleteProject(let p): store.deleteProject(p)
    case .deleteEnv(let p, let e):
      if store.active[p] == e { store.setActive(nil, for: p) }
      store.binding(project: p).wrappedValue.envs.removeAll { $0.id == e }
    case .deleteVar(let p, let l, let k): store.binding(project: p).wrappedValue.setVar(k, nil, in: l)
    default: break
    }
  }

  private func openDemoSheet() {
    guard let screen = store.demo, let p = store.selection ?? store.vault.projects.first?.id else {
      if store.demo == .empty { return }
      return
    }
    switch screen {
    case .importEnv: sheet = .importEnv(project: p, layer: store.focusLayer, file: nil)
    case .newVariable: sheet = .newVariable(project: p, layer: store.focusLayer)
    case .newProject: sheet = .newProject(importAfter: false)
    case .newEnv: sheet = .newEnv(project: p)
    case .exportBackup: sheet = .exportBackup
    case .importBackup: sheet = .importBackup
    default: break
    }
  }
}

// MARK: sidebar

struct ProjectSidebar: View {
  @Environment(Store.self) private var store
  @Binding var sheet: SheetKind?
  @Binding var dialog: Dialog?

  var body: some View {
    @Bindable var store = store
    List(selection: $store.selection) {
      Section("Projects") {
        if store.vault.projects.isEmpty { Text("No projects yet").foregroundStyle(.secondary) }
        ForEach(store.vault.projects) { p in
          ProjectRow(project: p)
            .tag(p.id)
            .contextMenu {
              Button("Rename…") { dialog = .renameProject(p.id) }
              Button("Delete…", role: .destructive) { dialog = .deleteProject(p.id) }
            }
        }
      }
    }
    .listStyle(.sidebar)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      HStack {
        Button { sheet = .newProject(importAfter: false) } label: { Label("New Project", systemImage: "plus") }
        Spacer()
        Button { store.lock(reason: .manual) } label: { Image(systemName: "lock") }.help("Lock Vault (⌘L)")
          .accessibilityLabel("Lock Vault")
      }
      .buttonStyle(.borderless)
      .font(.system(size: 13))
      .padding(.horizontal, 14)
      .frame(height: 42)
      .overlay(alignment: .top) { Divider().padding(.horizontal, 10) }
    }
  }
}

struct ProjectRow: View {
  @Environment(Store.self) private var store
  @Environment(\.backgroundProminence) private var prominence // .increased while the row is selected
  let project: Project

  var body: some View {
    let on = project.envs.first { $0.id == store.active[project.id] }
    HStack(spacing: 9) {
      Image(systemName: "shippingbox").font(.system(size: 13)).foregroundStyle(prominence == .increased ? .primary : Color.kistaAccentText)
      VStack(alignment: .leading, spacing: 1) {
        Text(project.name.isEmpty ? "Untitled" : project.name).font(.system(size: 13)).lineLimit(1)
        HStack(spacing: 4) {
          if let on {
            Circle().fill(Color.kistaGold).frame(width: 6, height: 6)
            Text("\(on.name) on").foregroundStyle(prominence == .increased ? .primary : Color.kistaGoldText)
          } else {
            Text(project.folders.isEmpty ? "no folder" : "off").foregroundStyle(.secondary)
          }
        }
        .font(.system(size: 11))
      }
    }
    .padding(.vertical, 3)
  }
}

// MARK: project detail

struct ProjectDetail: View {
  @Environment(Store.self) private var store
  @Binding var project: Project
  @Binding var sheet: SheetKind?
  @Binding var dialog: Dialog?
  @State private var layer: UUID? // nil = Base
  @State private var showInherited = true
  @State private var query = ""
  @State private var revealed: String?
  @State private var hideTask: Task<Void, Never>?
  @State private var editing: String?
  @State private var draft = ""
  @State private var toast: String?

  private var env: Env? { layer.flatMap { id in project.envs.first { $0.id == id } } }

  var body: some View {
    let rows = project.rows(layer: env?.id, showInherited: showInherited, query: query)
    VStack(alignment: .leading, spacing: 12) {
      FolderRow(project: $project)
      ActiveBanner(project: project, layer: env?.id)
      LayerBar(project: project, layer: $layer, showInherited: $showInherited, sheet: $sheet, dialog: $dialog)
      VariablesTable(rows: rows, query: query, layerName: env?.name ?? "Base", revealed: revealed, editing: editing,
                     draft: $draft, actions: actions)
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 12)
    .safeAreaInset(edge: .bottom, spacing: 0) { StatusBar(project: project, env: env) }
    .overlay(alignment: .bottom) {
      if let toast {
        Text(toast).font(.system(size: 12)).padding(.horizontal, 14).frame(height: 30)
          .background(.regularMaterial, in: Capsule()).overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
          .padding(.bottom, 46).transition(.opacity)
      }
    }
    .navigationTitle(project.name.isEmpty ? "Untitled" : project.name)
    .navigationSubtitle("\(plural(project.envs.count + 1, "layer")) · \(plural(project.folders.count, "folder"))")
    .searchable(text: $query, placement: .toolbar, prompt: "Search key")
    .toolbar { toolbar }
    .onAppear {
      let focus = store.focusLayer.flatMap { id in project.envs.contains { $0.id == id } ? id : nil }
      layer = focus ?? store.active[project.id]
    }
    .onChange(of: store.focusLayer) { if let id = store.focusLayer, project.envs.contains(where: { $0.id == id }) { layer = id } }
    .onChange(of: layer) { revealed = nil; editing = nil }
    .onChange(of: project.folders) { if project.folders.isEmpty { store.setActive(nil, for: project.id) } }
    .onChange(of: project.envs.map(\.id)) { if let l = layer, !project.envs.contains(where: { $0.id == l }) { layer = nil } }
    .onDisappear { hideTask?.cancel() }
  }

  @ToolbarContentBuilder private var toolbar: some ToolbarContent {
    ToolbarItemGroup {
      Button { sheet = .importEnv(project: project.id, layer: env?.id, file: nil) } label: {
        Label("Import .env", systemImage: "square.and.arrow.down")
      }
      .help("Import .env (⇧⌘I)").keyboardShortcut("i", modifiers: [.command, .shift])
      Button { sheet = .newVariable(project: project.id, layer: env?.id) } label: { Label("Add Variable", systemImage: "plus") }
        .help("Add Variable (⌘N)").keyboardShortcut("n")
    }
    ToolbarItem {
      Menu {
        Button(env.map { "Copy \($0.name) as .env (with Base)" } ?? "Copy Base as .env") {
          store.copy(DotEnv.render(env.flatMap { project.merged($0.id) } ?? project.base))
          show("\(env?.name ?? "Base") copied as .env · clipboard clears in 60 s")
        }
        Divider()
        Button("Rename Project…") { dialog = .renameProject(project.id) }
        Button("Export Backup…") { sheet = .exportBackup }
        Button("Import Backup…") { sheet = .importBackup }
        Divider()
        Button("Delete Project…", role: .destructive) { dialog = .deleteProject(project.id) }
      } label: { Label("More", systemImage: "ellipsis") }
      .menuIndicator(.hidden)
      .help("More")
    }
  }

  private var actions: RowActions {
    RowActions(
      reveal: { row in
        hideTask?.cancel()
        revealed = revealed == row.key ? nil : row.key // one at a time
        guard revealed != nil else { return }
        hideTask = Task { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled { revealed = nil } }
      },
      copy: { row in store.copy(row.value); show("\(row.key) copied · clipboard clears in 60 s") },
      edit: { row in revealed = nil; draft = row.value; editing = row.key },
      delete: { row in dialog = .deleteVar(project: project.id, layer: env?.id, key: row.key) },
      override: { row in
        project.setVar(row.key, row.value, in: env?.id)
        revealed = nil; draft = row.value; editing = row.key
      },
      save: {
        if let key = editing { project.setVar(key, draft, in: env?.id) }
        editing = nil
      },
      cancel: { editing = nil },
      add: { sheet = .newVariable(project: project.id, layer: env?.id) },
      importEnv: { sheet = .importEnv(project: project.id, layer: env?.id, file: nil) })
  }

  private func show(_ text: String) {
    withAnimation { toast = text }
    Task { try? await Task.sleep(for: .seconds(2.2)); if toast == text { withAnimation { toast = nil } } }
  }
}

struct FolderRow: View {
  @Environment(Store.self) private var store
  @Binding var project: Project

  var body: some View {
    HStack(spacing: 8) {
      Text("Folders").font(.system(size: 12)).foregroundStyle(.secondary)
      if project.folders.isEmpty { Text("no folder linked").font(.system(size: 12)).foregroundStyle(.tertiary) }
      ForEach(project.folders, id: \.self) { f in
        HStack(spacing: 5) {
          Image(systemName: "folder").font(.system(size: 11)).foregroundStyle(Color.kistaAccentText)
          Text(abbreviated(f)).font(.system(size: 11.5, design: .monospaced)).lineLimit(1)
        }
        .padding(.horizontal, 8).frame(height: 22)
        .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 6))
        .help(f)
        .contextMenu {
          Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: f)]) }
          Button("Unlink Folder", role: .destructive) { project.folders.removeAll { $0 == f } }
        }
      }
      Button("Link Folder…", action: pick)
        .buttonStyle(.borderless).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.kistaAccentText)
      Spacer(minLength: 0)
    }
    .frame(height: 24)
  }

  private func pick() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = true
    guard panel.runModal() == .OK else { return }
    for url in panel.urls {
      let path = realPath(url.path)
      if let other = store.vault.projects.first(where: { $0.id != project.id && $0.folders.contains(path) }) {
        store.message = "\(abbreviated(path)) already belongs to \(other.name)."
      } else if !project.folders.contains(path) {
        project.folders.append(path)
      }
    }
  }
}

struct ActiveBanner: View {
  @Environment(Store.self) private var store
  let project: Project
  let layer: UUID?

  var body: some View {
    let on = project.envs.first { $0.id == store.active[project.id] }
    let canTurnOn = !project.folders.isEmpty && !project.envs.isEmpty
    HStack(spacing: 12) {
      RuneBadge(on: on != nil)
      VStack(alignment: .leading, spacing: 2) {
        Text(on.map { "Active environment: \($0.name)" } ?? "No active environment").font(.system(size: 13, weight: .semibold))
        Text(detail(on)).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }
      Spacer(minLength: 8)
      Picker("Environment", selection: store.activeBinding(project.id)) {
        Text("Off").tag(UUID?.none)
        ForEach(project.envs) { Text($0.name).tag(UUID?.some($0.id)) }
      }
      .pickerStyle(.menu).labelsHidden().fixedSize().disabled(!canTurnOn)
      Toggle("Active", isOn: Binding(
        get: { on != nil },
        set: { turnOn in
          let pick = layer.flatMap { id in project.envs.contains { $0.id == id } ? id : nil } ?? project.envs.first?.id
          store.setActive(turnOn ? pick : nil, for: project.id)
        }))
        .toggleStyle(.switch).labelsHidden().disabled(!canTurnOn)
    }
    .padding(.horizontal, 14)
    .frame(height: 58)
    .background(on != nil ? Color.kistaGoldFill : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on != nil ? Color.kistaGoldLine : Color(nsColor: .separatorColor), lineWidth: 0.5))
  }

  private func detail(_ on: Env?) -> String {
    if project.folders.isEmpty { return "Link a folder to the project to turn an environment on." }
    if project.envs.isEmpty { return "Create an environment to be able to turn it on." }
    guard let on else { return "The terminal gets no variables from this project." }
    let more = project.folders.count > 1 ? " and \(plural(project.folders.count - 1, "more folder"))" : ""
    return "Base + \(on.name) reach the terminal inside \(abbreviated(project.folders[0]))\(more)."
  }
}

struct LayerBar: View {
  @Environment(Store.self) private var store
  let project: Project
  @Binding var layer: UUID?
  @Binding var showInherited: Bool
  @Binding var sheet: SheetKind?
  @Binding var dialog: Dialog?

  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 2) {
        segment(nil) { Label("Base", systemImage: "square.3.layers.3d").font(.system(size: 12)) }
        ForEach(project.envs) { e in
          segment(e.id) {
            HStack(spacing: 5) {
              Text(e.name).font(.system(size: 12, design: .monospaced))
              if store.active[project.id] == e.id { Circle().fill(Color.kistaGold).frame(width: 6, height: 6) }
            }
          }
          .contextMenu {
            Button("Rename…") { dialog = .renameEnv(project: project.id, env: e.id) }
            Button("Delete…", role: .destructive) { dialog = .deleteEnv(project: project.id, env: e.id) }
          }
        }
      }
      .padding(2)
      .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 8))
      Button { sheet = .newEnv(project: project.id) } label: { Image(systemName: "plus") }
        .buttonStyle(.borderless).help("New Environment").accessibilityLabel("New Environment")
      Spacer(minLength: 8)
      if let id = layer, let env = project.envs.first(where: { $0.id == id }) {
        let n = project.base.keys.filter { env.vars[$0] == nil }.count
        Toggle("Show inherited from Base (\(n))", isOn: $showInherited).toggleStyle(.checkbox).font(.system(size: 12))
      } else {
        Text(project.envs.isEmpty ? "No environments yet" : "Inherited by \(project.envs.map(\.name).joined(separator: ", "))")
          .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .frame(height: 26)
  }

  private func segment<Content: View>(_ id: UUID?, @ViewBuilder content: () -> Content) -> some View {
    let selected = layer == id
    return Button { layer = id } label: {
      content()
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background {
          if selected {
            RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor))
              .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
          }
        }
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .foregroundStyle(selected ? .primary : .secondary)
  }
}

struct RowActions {
  var reveal, copy, edit, delete, override: (VariableRow) -> Void
  var save, cancel, add, importEnv: () -> Void
}

struct VariablesTable: View {
  let rows: [VariableRow]
  let query: String
  let layerName: String
  let revealed: String?
  let editing: String?
  @Binding var draft: String
  let actions: RowActions

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        header("Key").frame(width: 220, alignment: .leading)
        header("Value").frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
        header("Source").frame(width: 132, alignment: .leading)
        header("Actions").frame(width: 100, alignment: .trailing)
      }
      .padding(.horizontal, 12)
      .frame(height: 26)
      .background(Color.primary.opacity(0.03))
      Divider()
      if rows.isEmpty {
        empty
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
              VariableRowView(row: row, revealed: revealed == row.key, editing: editing == row.key, draft: $draft, actions: actions)
                .background(row.kind == .override ? Color.kistaGoldRow : i % 2 == 1 ? Color.primary.opacity(0.025) : .clear)
            }
          }
        }
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .background(Color(nsColor: .controlBackgroundColor))
    .clipShape(RoundedRectangle(cornerRadius: 10))
    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
  }

  private func header(_ text: String) -> some View {
    Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
  }

  @ViewBuilder private var empty: some View {
    VStack(spacing: 8) {
      if query.trimmingCharacters(in: .whitespaces).isEmpty {
        Text("No variables in \(layerName)").font(.system(size: 13, weight: .semibold))
        Text("Add a variable or import a .env.").font(.system(size: 12)).foregroundStyle(.secondary)
        HStack {
          Button("Add Variable", action: actions.add)
          Button("Import .env…", action: actions.importEnv)
        }
        .padding(.top, 4)
      } else {
        Text("No key contains “\(query)”.").font(.system(size: 12)).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}

struct VariableRowView: View {
  let row: VariableRow
  let revealed: Bool
  let editing: Bool
  @Binding var draft: String
  let actions: RowActions

  private var dim: Bool { row.kind == .inherited }
  private let mono = Font.system(size: 12, design: .monospaced)

  var body: some View {
    HStack(spacing: 0) {
      Text(row.key).font(mono).foregroundStyle(dim ? Color.kistaInherited : .primary)
        .lineLimit(1).truncationMode(.tail).padding(.trailing, 8)
        .frame(width: 220, alignment: .leading)
      value.frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)
      Group {
        switch row.kind {
        case .inherited: Tag(text: "from Base")
        case .override: Tag(text: "overrides Base", style: .gold)
        case .own: EmptyView()
        }
      }
      .frame(width: 132, alignment: .leading)
      HStack(spacing: 1) {
        icon(revealed ? "eye.slash" : "eye", revealed ? "Hide \(row.key)" : "Reveal \(row.key)", on: revealed) { actions.reveal(row) }
        icon("doc.on.doc", "Copy \(row.key)") { actions.copy(row) }
        if dim {
          icon("plus.square.on.square", "Override in this environment") { actions.override(row) }
        } else {
          icon("pencil", "Edit \(row.key)") { actions.edit(row) }
          icon("trash", "Delete \(row.key)") { actions.delete(row) }
        }
      }
      .frame(width: 100, alignment: .trailing)
    }
    .padding(.horizontal, 12)
    .frame(height: 30)
    .contentShape(Rectangle())
    .contextMenu {
      Button(revealed ? "Hide" : "Reveal") { actions.reveal(row) }
      Button("Copy") { actions.copy(row) }
      if dim {
        Button("Override in this environment") { actions.override(row) }
      } else {
        Button("Edit") { actions.edit(row) }
        Button("Delete", role: .destructive) { actions.delete(row) }
      }
    }
  }

  @ViewBuilder private var value: some View {
    if editing {
      HStack(spacing: 6) {
        TextField("Value", text: $draft).textFieldStyle(.roundedBorder).font(mono).labelsHidden()
          .onSubmit(actions.save).onExitCommand(perform: actions.cancel)
        Button("Save", action: actions.save).controlSize(.small)
      }
      .padding(.trailing, 8)
    } else if revealed {
      Text(row.value.isEmpty ? "(empty)" : row.value).font(mono).foregroundStyle(dim ? Color.kistaInherited : .primary)
        .textSelection(.enabled).lineLimit(1).truncationMode(.middle).padding(.trailing, 8)
    } else {
      Text(String(repeating: "•", count: 12)).font(mono).foregroundStyle(dim ? Color.kistaInherited : .secondary) // fixed length
    }
  }

  private func icon(_ symbol: String, _ help: String, on: Bool = false, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 13))
        .frame(width: 24, height: 24)
        .foregroundStyle(on ? Color.kistaAccentText : .secondary)
        .background(on ? Color.kistaAccent.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .help(help)
    .accessibilityLabel(help)
  }
}

struct StatusBar: View {
  let project: Project
  let env: Env?

  var body: some View {
    let c = project.counts(layer: env?.id)
    HStack {
      if let env {
        Text("\(plural(c.total, "variable")) in \(env.name) · \(c.own) own · \(c.inherited) from Base · \(c.overridden) overridden")
      } else {
        Text("\(plural(c.total, "variable")) in Base")
      }
      Spacer()
      Label("Unlocked · locks when the screen locks", systemImage: "lock.open")
    }
    .font(.system(size: 11))
    .foregroundStyle(.secondary)
    .padding(.horizontal, 20)
    .frame(height: 30)
    .background(.bar)
    .overlay(alignment: .top) { Divider() }
  }
}
