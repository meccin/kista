import Foundation

public struct Env: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var name: String
  public var vars: [String: String] = [:]
  public init(name: String, vars: [String: String] = [:]) { self.name = name; self.vars = vars }
}

public struct Project: Codable, Identifiable, Hashable {
  public var id = UUID()
  public var name: String
  public var folders: [String] = [] // real paths (realPath), no trailing slash
  public var base: [String: String] = [:]
  public var envs: [Env] = []
  public init(name: String, folders: [String] = [], base: [String: String] = [:], envs: [Env] = []) {
    self.name = name; self.folders = folders; self.base = base; self.envs = envs
  }

  /// Base + environment; the environment wins.
  public func merged(_ envID: UUID) -> [String: String]? {
    guard let env = envs.first(where: { $0.id == envID }) else { return nil }
    return base.merging(env.vars) { _, new in new }
  }
}

public struct Vault: Codable, Hashable {
  public var projects: [Project] = []
  public init(projects: [Project] = []) { self.projects = projects }

  /// The project whose folder is the longest prefix of `cwd` (both as real paths).
  public func project(for cwd: String) -> Project? {
    var best: (Project, Int)?
    for p in projects {
      for f in p.folders where f != "/" && (cwd == f || cwd.hasPrefix(f + "/")) {
        if f.count > best?.1 ?? -1 { best = (p, f.count) }
      }
    }
    return best?.0
  }
}

/// Real path (no symlinks, /tmp → /private/tmp), matching the getcwd() the CLI sends.
public func realPath(_ path: String) -> String {
  guard let p = realpath(path, nil) else { return path }
  defer { free(p) }
  return String(cString: p)
}

/// What the socket server reads. The app swaps the whole value on every change.
public struct Snapshot {
  public var vault: Vault? // nil = vault locked
  public var active: [UUID: UUID] // project → environment
  public var revision: Int
  public init(vault: Vault?, active: [UUID: UUID], revision: Int) {
    self.vault = vault; self.active = active; self.revision = revision
  }

  public func respond(_ req: Request) -> Response {
    let hit = vault.flatMap { v -> (Project, Env)? in
      guard let p = v.project(for: req.cwd), let envID = active[p.id],
            let e = p.envs.first(where: { $0.id == envID }) else { return nil }
      return (p, e)
    }
    switch req.cmd {
    case "hook":
      guard let (p, e) = hit else { return req.state == "none" ? Response(unchanged: true) : Response(state: "none") }
      let token = "\(p.id):\(e.id):\(revision)"
      if req.state == token { return Response(unchanged: true) }
      return Response(state: token, label: "\(p.name)/\(e.name)", vars: p.merged(e.id))
    case "run":
      if vault == nil { return Response(error: "vault is locked: unlock Kista") }
      guard let (p, e) = hit else { return Response(error: "no active environment for this folder") }
      return Response(label: "\(p.name)/\(e.name)", vars: p.merged(e.id))
    default:
      return Response(error: "unknown command: \(req.cmd)")
    }
  }
}
