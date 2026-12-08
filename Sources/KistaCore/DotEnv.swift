import Foundation

/// .env parser for the common dialect (dotenv/compose): `KEY=VAL`, `export KEY=VAL`, `#` comments,
/// single quotes and backticks are literal, double quotes support \n \r \t \" \\, quoted values may span lines.
/// `${VAR}` is not expanded: it stays literal and produces a warning.
public struct DotEnv {
  public var vars: [String: String] = [:]
  public var warnings: [String] = []
  /// Lines that held something but were not imported (no "=", bad key, unclosed quote).
  public var skipped = 0

  public static func parse(_ text: String) -> DotEnv {
    var r = DotEnv()
    var firstLine: [String: Int] = [:]
    let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    var i = 0
    while i < lines.count {
      let n = i + 1
      var line = Substring(lines[i]).drop(while: \.isWhitespace)
      i += 1
      if line.isEmpty || line.hasPrefix("#") { continue }
      if line.hasPrefix("export ") { line = line.dropFirst(7).drop(while: \.isWhitespace) }
      guard let eq = line.firstIndex(of: "=") else { r.warnings.append("Line \(n): \"\(line)\" has no \"=\" and will be skipped."); r.skipped += 1; continue }
      let key = line[..<eq].trimmingCharacters(in: .whitespaces)
      if let problem = keyProblem(key) { r.warnings.append("Line \(n): \(problem); skipped."); r.skipped += 1; continue }
      var rest = String(line[line.index(after: eq)...].drop(while: { $0 == " " || $0 == "\t" }))

      let value: String
      if let q = rest.first, q == "\"" || q == "'" || q == "`" {
        var body = String(rest.dropFirst())
        let resume = i
        var end = closingQuote(body, q)
        while end == nil, i < lines.count { body += "\n" + lines[i]; i += 1; end = closingQuote(body, q) }
        guard let end else { r.warnings.append("Line \(n): unclosed quote in \(key); skipped."); r.skipped += 1; i = resume; continue }
        let raw = String(body[..<end])
        value = q == "\"" ? unescape(raw) : raw
        if q == "\"", raw.contains("${") { r.warnings.append("\(key): ${…} is not expanded; kept as is.") }
      } else {
        if let hash = rest.range(of: " #") ?? rest.range(of: "\t#") { rest = String(rest[..<hash.lowerBound]) }
        value = rest.trimmingCharacters(in: .whitespaces)
        if value.contains("${") { r.warnings.append("\(key): ${…} is not expanded; kept as is.") }
      }
      if let prev = firstLine[key] { r.warnings.append("Line \(n): \(key) appears again (line \(prev)); the last value wins.") }
      else { firstLine[key] = n }
      r.vars[key] = value
    }
    return r
  }

  /// A .env this parser (and dotenv/compose) reads back unchanged: single quotes when possible, else double.
  public static func render(_ vars: [String: String]) -> String {
    vars.keys.sorted().map { k in
      let v = vars[k]!
      if !v.contains("'"), !v.contains("\n") { return "\(k)='\(v)'" }
      let esc = v.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        .replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r")
      return "\(k)=\"\(esc)\""
    }.joined(separator: "\n") + "\n"
  }

  /// nil if the key works as an environment variable name; otherwise the reason it does not.
  public static func keyProblem(_ key: String) -> String? {
    guard let f = key.unicodeScalars.first, f == "_" || (f.isASCII && CharacterSet.letters.contains(f)),
          key.unicodeScalars.allSatisfy({ $0 == "_" || ($0.isASCII && CharacterSet.alphanumerics.contains($0)) })
    else { return "\"\(key)\" is not a valid variable name" }
    // Exporting/unsetting these would break the shell when leaving the folder (unset PATH, HOME…).
    if reserved.contains(key) || key.hasPrefix("__KISTA") || key == "KISTA_ACTIVE" { return "\(key) is reserved" }
    return nil
  }

  static let reserved: Set<String> = ["PATH", "HOME", "PWD", "OLDPWD", "SHELL", "USER", "LOGNAME", "TERM",
                                      "SHLVL", "TMPDIR", "LANG", "status", "pipestatus", "argv", "fish_pid",
                                      "hostname", "history", "version", "FISH_VERSION", "umask", "_"]

  static func closingQuote(_ s: String, _ q: Character) -> String.Index? {
    var i = s.startIndex
    while i < s.endIndex {
      if q == "\"", s[i] == "\\" { i = s.index(after: i); if i < s.endIndex { i = s.index(after: i) }; continue }
      if s[i] == q { return i }
      i = s.index(after: i)
    }
    return nil
  }

  static func unescape(_ s: String) -> String {
    var out = "", it = s.makeIterator()
    while let c = it.next() {
      guard c == "\\", let n = it.next() else { out.append(c); continue }
      switch n {
      case "n": out.append("\n")
      case "r": out.append("\r")
      case "t": out.append("\t")
      case "\"", "\\": out.append(n)
      default: out.append("\\"); out.append(n)
      }
    }
    return out
  }
}
