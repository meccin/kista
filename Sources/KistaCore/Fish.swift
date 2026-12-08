import Foundation

public enum Fish {
  /// What goes in config.fish (via `kista init fish | source`).
  public static let initScript = """
    function __kista_hook --on-event fish_prompt
        command kista hook fish "$__KISTA_STATE" $__KISTA_KEYS | source
    end

    """

  /// Fish single quotes: only \\ and \' are escapes; newlines are literal.
  public static func quote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'"
  }

  /// Unsets the old keys that went away, exports the new ones, and stores the state for the next prompt.
  /// ponytail: leaving the folder unsets the keys; a value set before Kista is not restored. Save and restore if it bites.
  public static func script(old: [String], vars: [String: String], state: String, label: String) -> String {
    var out = ""
    for k in old where vars[k] == nil && DotEnv.keyProblem(k) == nil { out += "set -eg \(k)\n" }
    let keys = vars.keys.filter { DotEnv.keyProblem($0) == nil }.sorted()
    for k in keys { out += "set -gx \(k) \(quote(vars[k]!))\n" }
    out += "set -g __KISTA_KEYS \(keys.joined(separator: " "))\n"
    out += "set -g __KISTA_STATE \(quote(state))\n"
    out += label.isEmpty ? "set -eg KISTA_ACTIVE\n" : "set -gx KISTA_ACTIVE \(quote(label))\n"
    return out
  }
}
