import Foundation

public struct Request: Codable {
  public var cmd: String // "hook" | "run"
  public var cwd: String
  public var state: String?
  public init(cmd: String, cwd: String, state: String? = nil) { self.cmd = cmd; self.cwd = cwd; self.state = state }
}

public struct Response: Codable, Equatable {
  public var unchanged: Bool?
  public var state: String?
  public var label: String?
  public var vars: [String: String]?
  public var error: String?
  public init(unchanged: Bool? = nil, state: String? = nil, label: String? = nil,
              vars: [String: String]? = nil, error: String? = nil) {
    self.unchanged = unchanged; self.state = state; self.label = label; self.vars = vars; self.error = error
  }
}

/// Local Unix socket: one JSON line for the request, one for the response, then close.
public enum Wire {
  public static let socketPath = NSHomeDirectory() + "/Library/Application Support/Kista/kista.sock"

  /// nil = app closed (no socket, or nobody listening).
  public static func request(_ req: Request, path: String = socketPath) -> Response? {
    guard var addr = address(path) else { return nil }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    configure(fd, timeout: 2) // a hung app must not freeze the prompt
    guard withSockaddr(&addr, { connect(fd, $0, $1) }) == 0, var body = try? JSONEncoder().encode(req) else { return nil }
    body.append(10)
    guard writeAll(fd, body) else { return nil }
    return try? JSONDecoder().decode(Response.self, from: readAll(fd, untilNewline: false))
  }

  /// Creates the socket (folder 0700, socket 0600) and returns the listening fd.
  public static func listen(path: String = socketPath) throws -> Int32 {
    let dir = (path as NSString).deletingLastPathComponent
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    unlink(path) // stale socket from a previous run
    guard var addr = address(path) else { throw POSIXError(.ENAMETOOLONG) }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw POSIXError(.EIO) }
    guard withSockaddr(&addr, { bind(fd, $0, $1) }) == 0, chmod(path, 0o600) == 0, Darwin.listen(fd, 16) == 0 else {
      let code = POSIXErrorCode(rawValue: errno) ?? .EIO
      close(fd)
      throw POSIXError(code)
    }
    return fd
  }

  /// Serves one connection at a time, forever. Run it on its own thread.
  /// ponytail: serial; each request takes microseconds. One thread per connection if it ever becomes a bottleneck.
  public static func serve(_ fd: Int32, handler: (Request) -> Response) -> Never {
    while true {
      let c = accept(fd, nil, nil)
      if c < 0 { continue }
      configure(c, timeout: 1)
      let req = try? JSONDecoder().decode(Request.self, from: readAll(c, untilNewline: true))
      let resp = req.map(handler) ?? Response(error: "invalid request")
      if var out = try? JSONEncoder().encode(resp) { out.append(10); _ = writeAll(c, out) }
      close(c)
    }
  }

  static func address(_ path: String) -> sockaddr_un? {
    var a = sockaddr_un()
    a.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: a.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: bytes) }
    return a
  }

  static func withSockaddr<T>(_ a: inout sockaddr_un, _ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
    withUnsafePointer(to: &a) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
  }

  static func configure(_ fd: Int32, timeout: Int) {
    var on: Int32 = 1 // without this, writing to a client that already closed kills the app with SIGPIPE
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    var tv = timeval(tv_sec: timeout, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  }

  static func readAll(_ fd: Int32, untilNewline: Bool) -> Data {
    var data = Data(), buf = [UInt8](repeating: 0, count: 16384)
    while true {
      let n = read(fd, &buf, buf.count)
      if n <= 0 { break }
      data.append(buf, count: n)
      if untilNewline, buf[..<n].contains(10) { break }
    }
    return data
  }

  static func writeAll(_ fd: Int32, _ data: Data) -> Bool {
    data.withUnsafeBytes { p in
      var off = 0
      while off < p.count {
        let n = write(fd, p.baseAddress! + off, p.count - off)
        if n <= 0 { return false }
        off += n
      }
      return true
    }
  }
}
