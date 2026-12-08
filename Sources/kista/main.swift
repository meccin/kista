import Foundation
import KistaCore

// kista init fish                  prints the hook (in config.fish: `kista init fish | source`)
// kista hook fish <state> [keys…]  called by the hook on every prompt; prints the diff for fish
// kista run -- <cmd> [args…]       runs cmd with the active environment of the current folder

func fail(_ msg: String, code: Int32 = 1) -> Never {
  FileHandle.standardError.write(Data("kista: \(msg)\n".utf8))
  exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
let cwd = FileManager.default.currentDirectoryPath // getcwd(): a real path, like the vault's folders

switch args.first {
case "init":
  guard args.dropFirst().first == "fish" else { fail("only fish is supported: kista init fish") }
  print(Fish.initScript, terminator: "")

case "hook":
  guard args.dropFirst().first == "fish" else { fail("usage: kista hook fish <state> [keys…]") }
  let state = args.count > 2 ? args[2] : ""
  let old = Array(args.dropFirst(3))
  guard let resp = Wire.request(Request(cmd: "hook", cwd: cwd, state: state)) else {
    // App closed = everything deactivated. Only clean up if something was loaded.
    if !old.isEmpty || !(state.isEmpty || state == "none") {
      print(Fish.script(old: old, vars: [:], state: "none", label: ""), terminator: "")
    }
    exit(0)
  }
  if resp.unchanged == true { exit(0) }
  if let e = resp.error { fail(e) }
  print(Fish.script(old: old, vars: resp.vars ?? [:], state: resp.state ?? "none", label: resp.label ?? ""),
        terminator: "")

case "run":
  var cmd = args.dropFirst()
  if cmd.first == "--" { cmd = cmd.dropFirst() }
  guard !cmd.isEmpty else { fail("usage: kista run -- <cmd> [args…]") }
  guard let resp = Wire.request(Request(cmd: "run", cwd: cwd)) else { fail("Kista is not running") }
  if let e = resp.error { fail(e) }
  for (k, v) in resp.vars ?? [:] { setenv(k, v, 1) }
  let argv = cmd.map { strdup($0) } + [nil]
  execvp(argv[0], argv)
  fail("could not run \(cmd.first!): \(String(cString: strerror(errno)))", code: 127)

default:
  fail("usage: kista init fish | kista hook fish … | kista run -- <cmd>", code: 2)
}
