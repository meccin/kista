import Foundation

/// One line of the variables table: the merged view of a layer.
public struct VariableRow: Equatable, Identifiable {
  public enum Kind: Equatable { case own, override, inherited }
  public var key: String
  public var value: String
  public var kind: Kind
  public var id: String { key }
  public init(key: String, value: String, kind: Kind) { self.key = key; self.value = value; self.kind = kind }
}

extension Project {
  /// Rows for a layer (nil = Base). An environment shows its own keys (marked `.override` when Base has them too)
  /// plus, if asked, the Base keys it inherits. Sorted by key, filtered by a case-insensitive substring of the key.
  public func rows(layer: UUID?, showInherited: Bool, query: String = "") -> [VariableRow] {
    var rows: [VariableRow]
    if let id = layer, let env = envs.first(where: { $0.id == id }) {
      rows = env.vars.map { VariableRow(key: $0.key, value: $0.value, kind: base[$0.key] == nil ? .own : .override) }
      if showInherited {
        rows += base.filter { env.vars[$0.key] == nil }.map { VariableRow(key: $0.key, value: $0.value, kind: .inherited) }
      }
    } else {
      rows = base.map { VariableRow(key: $0.key, value: $0.value, kind: .own) }
    }
    let q = query.trimmingCharacters(in: .whitespaces)
    if !q.isEmpty { rows = rows.filter { $0.key.localizedCaseInsensitiveContains(q) } }
    return rows.sorted { $0.key < $1.key }
  }

  public struct Counts: Equatable {
    public var total, own, inherited, overridden: Int
  }

  /// For the status bar: what reaches the terminal for this layer, and where it comes from.
  public func counts(layer: UUID?) -> Counts {
    guard let id = layer, let env = envs.first(where: { $0.id == id }) else {
      return Counts(total: base.count, own: base.count, inherited: 0, overridden: 0)
    }
    let inherited = base.keys.filter { env.vars[$0] == nil }.count
    let overridden = env.vars.keys.filter { base[$0] != nil }.count
    return Counts(total: env.vars.count + inherited, own: env.vars.count, inherited: inherited, overridden: overridden)
  }

  /// Sets (or removes, with nil) a key in a layer (nil = Base).
  public mutating func setVar(_ key: String, _ value: String?, in layer: UUID?) {
    if let id = layer {
      if let i = envs.firstIndex(where: { $0.id == id }) { envs[i].vars[key] = value }
    } else {
      base[key] = value
    }
  }
}

/// What importing a parsed .env into a layer would do. Nothing is written until `writes` is applied.
public struct ImportPreview: Equatable {
  public enum Status: Int, Comparable {
    case new, changed, unchanged
    public static func < (a: Status, b: Status) -> Bool { a.rawValue < b.rawValue }
  }
  public struct Item: Equatable, Identifiable {
    public var key: String
    public var status: Status
    public var overridesBase: Bool
    public var id: String { key }
  }

  public var items: [Item] = []
  public var warnings: [String]
  public var writes: [String: String] = [:]

  public func count(_ s: Status) -> Int { items.filter { $0.status == s }.count }

  /// Importing into an environment skips keys that Base already has with the same value: they would only add noise.
  public init(parsed: DotEnv, project: Project, destination: UUID?) {
    let env = destination.flatMap { id in project.envs.first { $0.id == id } }
    let current = env?.vars ?? project.base
    warnings = parsed.warnings
    for key in parsed.vars.keys.sorted() {
      let value = parsed.vars[key]!
      let inBase = env == nil ? nil : project.base[key]
      if let env, current[key] == nil, inBase == value {
        warnings.append("\(key) already comes from Base with the same value; it won't be copied to \(env.name).")
        items.append(Item(key: key, status: .unchanged, overridesBase: false))
        continue
      }
      let status: Status = current[key] == nil ? .new : current[key] == value ? .unchanged : .changed
      if status != .unchanged { writes[key] = value }
      items.append(Item(key: key, status: status, overridesBase: inBase != nil))
    }
    items.sort { ($0.status, $0.key) < ($1.status, $1.key) }
  }
}
