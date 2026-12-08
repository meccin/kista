import CryptoKit
import Foundation
import Testing
@testable import KistaCore

// Values that tend to break escaping: quotes, $, backslash, newline, unicode, empty.
let nasty = ["it's", "a\"b", "$HOME ${X}", "back\\slash", "multi\nline\nvalue", "end\\", "café ção ✓", "", "a = b # c"]

@Suite struct DotEnvTests {
  @Test func dialect() {
    let text = """
      # comment
      export API_KEY=abc123
      PORT=3000 # inline
      URL=postgres://u:p@h:5432/db?x=1#frag
      SINGLE='lit $HOME \\n'
      DOUBLE="tab\\tquote\\" nl\\n"
      MULTI="-----BEGIN KEY-----
      line2
      -----END KEY-----"
      SPACED = value with spaces
      EMPTY=
      9BAD=x
      PATH=/bin
      no equals sign
      """
    let r = DotEnv.parse(text)
    #expect(r.vars["API_KEY"] == "abc123")
    #expect(r.vars["PORT"] == "3000")
    #expect(r.vars["URL"] == "postgres://u:p@h:5432/db?x=1#frag")
    #expect(r.vars["SINGLE"] == "lit $HOME \\n")
    #expect(r.vars["DOUBLE"] == "tab\tquote\" nl\n")
    #expect(r.vars["MULTI"] == "-----BEGIN KEY-----\nline2\n-----END KEY-----")
    #expect(r.vars["SPACED"] == "value with spaces")
    #expect(r.vars["EMPTY"] == "")
    #expect(r.vars["9BAD"] == nil && r.vars["PATH"] == nil)
    #expect(r.vars.count == 8)
    #expect(r.warnings.count == 3) // 9BAD, PATH, no equals sign
  }

  @Test func unclosedQuoteDoesNotEatTheRest() {
    let r = DotEnv.parse("A=\"open\nB=2\nC=3")
    #expect(r.vars["A"] == nil && r.vars["B"] == "2" && r.vars["C"] == "3")
    #expect(r.warnings.count == 1)
  }

  @Test func interpolationWarns() {
    #expect(DotEnv.parse("A=${B}/x").warnings.count == 1)
    #expect(DotEnv.parse("A='${B}'").warnings.isEmpty) // single quotes are literal everywhere already
  }

  @Test func renderRoundTrip() {
    let vars = Dictionary(uniqueKeysWithValues: nasty.enumerated().map { ("K\($0.offset)", $0.element) })
    #expect(DotEnv.parse(DotEnv.render(vars)).vars == vars)
  }
}

@Suite struct FishTests {
  /// Runs the script in a real fish (without the user's config) and reads the values back.
  func fish(_ script: String, print keys: [String]) throws -> [String] {
    let file = FileManager.default.temporaryDirectory.appending(path: "kista-\(UUID()).fish")
    try script.write(to: file, atomically: true, encoding: .utf8)
    defer { try? FileManager.default.removeItem(at: file) }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/fish")
    let body = keys.map { "if set -q \($0); printf '%s\\0' \"$\($0)\"; else; printf '<unset>\\0'; end" }
    p.arguments = ["-N", "-c", "set -gx GONE x; source \(file.path); " + body.joined(separator: "; ")]
    let out = Pipe()
    p.standardOutput = out
    try p.run()
    p.waitUntilExit()
    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    return text.split(separator: "\0", omittingEmptySubsequences: false).dropLast().map(String.init)
  }

  @Test(.enabled(if: FileManager.default.fileExists(atPath: "/opt/homebrew/bin/fish")))
  func escapingSurvivesRealFish() throws {
    let vars = Dictionary(uniqueKeysWithValues: nasty.enumerated().map { ("K\($0.offset)", $0.element) })
    let keys = vars.keys.sorted()
    let s = Fish.script(old: ["GONE", "K0"], vars: vars, state: "p:e:1", label: "Wise mind/local")
    let got = try fish(s, print: keys + ["GONE", "__KISTA_STATE", "KISTA_ACTIVE"])
    #expect(got == keys.map { vars[$0]! } + ["<unset>", "p:e:1", "Wise mind/local"])
  }

  @Test(.enabled(if: FileManager.default.fileExists(atPath: "/opt/homebrew/bin/fish")))
  func clearingUnsetsEverything() throws {
    let s = Fish.script(old: ["GONE", "rm -rf /"], vars: [:], state: "none", label: "")
    #expect(!s.contains("rm -rf")) // an invalid key coming from the shell is ignored
    #expect(try fish(s, print: ["GONE", "KISTA_ACTIVE"]) == ["<unset>", "<unset>"])
  }
}

@Suite struct CryptoTests {
  @Test func sealOpen() throws {
    let key = SymmetricKey(size: .bits256), data = Data("secret".utf8)
    let sealed = try Crypto.seal(data, key: key)
    #expect(try Crypto.open(sealed, key: key) == data)
    #expect(sealed.range(of: data) == nil)
    #expect(throws: (any Error).self) { try Crypto.open(sealed, key: SymmetricKey(size: .bits256)) }
  }

  @Test func backupNeedsTheRightPassword() throws {
    let data = Data("{\"projects\":[]}".utf8)
    let blob = try Crypto.backup(data, password: "correct café")
    #expect(try Crypto.restore(blob, password: "correct café") == data)
    #expect(throws: (any Error).self) { try Crypto.restore(blob, password: "wrong") }
    var tampered = blob
    tampered[tampered.count - 1] ^= 1
    #expect(throws: (any Error).self) { try Crypto.restore(tampered, password: "correct café") }
    #expect(throws: CryptoError.badFormat) { try Crypto.restore(Data("junk".utf8), password: "x") }
  }
}

@Suite struct ModelTests {
  let local = Env(name: "local", vars: ["DB": "local-db", "ONLY_LOCAL": "1"])
  var project: Project { Project(name: "wise", folders: ["/r/wise", "/r/wise-front"], base: ["DB": "base-db", "SMTP": "s"], envs: [local]) }

  @Test func envOverridesBase() {
    #expect(project.merged(local.id) == ["DB": "local-db", "SMTP": "s", "ONLY_LOCAL": "1"])
    #expect(project.merged(UUID()) == nil)
  }

  @Test func longestFolderWins() {
    let inner = Project(name: "inner", folders: ["/r/wise/packages/api"])
    let v = Vault(projects: [project, inner])
    #expect(v.project(for: "/r/wise")?.name == "wise")
    #expect(v.project(for: "/r/wise/src")?.name == "wise")
    #expect(v.project(for: "/r/wise-front/x")?.name == "wise")
    #expect(v.project(for: "/r/wise/packages/api/src")?.name == "inner")
    #expect(v.project(for: "/r/wiser") == nil) // a name prefix does not count
    #expect(v.project(for: "/r") == nil)
  }

  @Test func respond() {
    let p = project
    let unlocked = Snapshot(vault: Vault(projects: [p]), active: [p.id: local.id], revision: 3)
    let token = "\(p.id):\(local.id):3"

    let first = unlocked.respond(Request(cmd: "hook", cwd: "/r/wise/src", state: ""))
    #expect(first == Response(state: token, label: "wise/local", vars: p.merged(local.id)))
    #expect(unlocked.respond(Request(cmd: "hook", cwd: "/r/wise", state: token)) == Response(unchanged: true))
    #expect(unlocked.respond(Request(cmd: "hook", cwd: "/elsewhere", state: token)) == Response(state: "none"))
    #expect(unlocked.respond(Request(cmd: "hook", cwd: "/elsewhere", state: "none")) == Response(unchanged: true))

    let inactive = Snapshot(vault: Vault(projects: [p]), active: [:], revision: 3)
    #expect(inactive.respond(Request(cmd: "hook", cwd: "/r/wise", state: token)) == Response(state: "none"))
    #expect(inactive.respond(Request(cmd: "run", cwd: "/r/wise")).error != nil)

    let locked = Snapshot(vault: nil, active: [p.id: local.id], revision: 3)
    #expect(locked.respond(Request(cmd: "hook", cwd: "/r/wise", state: token)) == Response(state: "none"))
    #expect(locked.respond(Request(cmd: "run", cwd: "/r/wise")).error?.contains("locked") == true)
    #expect(unlocked.respond(Request(cmd: "run", cwd: "/r/wise")).vars == p.merged(local.id))
  }
}

@Suite struct WireTests {
  @Test func requestReachesServer() throws {
    let path = "/tmp/kista-test-\(getpid()).sock"
    defer { unlink(path) }
    #expect(Wire.request(Request(cmd: "hook", cwd: "/"), path: path) == nil) // app closed
    let fd = try Wire.listen(path: path)
    Thread.detachNewThread { Wire.serve(fd) { Response(label: $0.cwd, vars: ["BIG": String(repeating: "x", count: 100_000)]) } }
    let r = Wire.request(Request(cmd: "hook", cwd: "/a/b"), path: path)
    #expect(r?.label == "/a/b" && r?.vars?["BIG"]?.count == 100_000)
    var st = stat()
    stat(path, &st)
    #expect(st.st_mode & 0o777 == 0o600)
  }
}
