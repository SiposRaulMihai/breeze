// BreezeHelper — tiny root daemon that writes fan speeds to the SMC.
// Installed by Breeze as a LaunchDaemon. Listens on a Unix socket, accepts
// commands only from the user who installed it, and puts every fan back to
// automatic if the app stops talking to it (crash, quit, sleep) for 15 s.
//
// Protocol (one line per request, one line reply):
//   PING                 -> OK
//   SET <fan> <rpm>      -> OK | ERR <reason>
//   AUTO <fan>           -> OK
//   AUTOALL              -> OK
//   VERSION              -> 1

import Foundation
import CSMC

let socketPath = "/var/run/breeze-fan.sock"
let watchdogSeconds: TimeInterval = 15
let allowedUID: uid_t = CommandLine.arguments.count > 1 ? uid_t(CommandLine.arguments[1]) ?? 0 : 0

setvbuf(stdout, nil, _IOLBF, 0)
func log(_ s: String) { print("[BreezeHelper] \(s)") }

// MARK: - SMC helpers

func readRaw(_ key: String) -> (type: String, bytes: [UInt8])? {
    var type = [CChar](repeating: 0, count: 5)
    var size: UInt32 = 0
    var bytes = [UInt8](repeating: 0, count: 32)
    guard smc_read(key, &type, &size, &bytes) == 0 else { return nil }
    return (String(cString: type), Array(bytes.prefix(Int(size))))
}

func readNumber(_ key: String) -> Double? {
    var v = 0.0
    return smc_read_number(key, &v) == 0 ? v : nil
}

@discardableResult
func write(_ key: String, _ bytes: [UInt8]) -> Bool {
    smc_write(key, bytes, UInt32(bytes.count)) == 0
}

/// Encode a number in whatever format the key already uses.
func encode(_ value: Double, like key: String) -> [UInt8]? {
    guard let raw = readRaw(key) else { return nil }
    switch raw.type {
    case "flt ":
        let f = Float(value)
        return withUnsafeBytes(of: f.bitPattern.littleEndian) { Array($0) }
    case "fpe2":
        let v = UInt16(max(0, min(16383, value)) * 4)
        return [UInt8(v >> 8), UInt8(v & 0xff)]
    case "ui16":
        let v = UInt16(max(0, min(65535, value)))
        return [UInt8(v >> 8), UInt8(v & 0xff)]
    case "ui8 ":
        return [UInt8(max(0, min(255, value)))]
    default:
        return nil
    }
}

let fanCount = Int(readNumber("FNum") ?? 0)
let hasModeKey = readRaw("F0Md") != nil      // Apple Silicon & newer Intel
let hasForceTest = readRaw("Ftst") != nil    // Apple Silicon unlock key
var manualFans = Set<Int>()

func setManualMode(_ fan: Int, _ on: Bool) -> Bool {
    if hasModeKey {
        let key = "F\(fan)Md"
        if write(key, [on ? 1 : 0]) { return true }
        guard on, hasForceTest else { return false }
        // Apple Silicon: thermalmonitord owns the fans until Ftst is set.
        write("Ftst", [1])
        for _ in 0..<20 {
            usleep(250_000)
            if write(key, [1]) { return true }
        }
        return false
    } else {
        // Older Intel: FS! is a bitmask of fans in forced mode.
        guard let raw = readRaw("FS! "), raw.bytes.count == 2 else { return false }
        var mask = UInt16(raw.bytes[0]) << 8 | UInt16(raw.bytes[1])
        if on { mask |= (1 << fan) } else { mask &= ~(1 << fan) }
        return write("FS! ", [UInt8(mask >> 8), UInt8(mask & 0xff)])
    }
}

func setRPM(_ fan: Int, _ rpm: Double) -> String {
    guard fan >= 0, fan < fanCount else { return "ERR no such fan" }
    let lo = readNumber("F\(fan)Mn") ?? 0
    let hi = readNumber("F\(fan)Mx") ?? 10000
    let target = max(lo, min(hi, rpm))
    if !manualFans.contains(fan) {
        guard setManualMode(fan, true) else { return "ERR could not take control of fan" }
        manualFans.insert(fan)
    }
    guard let bytes = encode(target, like: "F\(fan)Tg"), write("F\(fan)Tg", bytes) else {
        return "ERR could not write target"
    }
    return "OK"
}

func setAuto(_ fan: Int) {
    _ = setManualMode(fan, false)
    manualFans.remove(fan)
    if manualFans.isEmpty && hasForceTest { write("Ftst", [0]) }
}

func autoAll() {
    for f in 0..<fanCount { _ = setManualMode(f, false) }
    manualFans.removeAll()
    if hasForceTest { write("Ftst", [0]) }
}

func handle(_ line: String) -> String {
    let p = line.split(separator: " ").map(String.init)
    switch p.first?.uppercased() {
    case "PING": return "OK"
    case "VERSION": return "1"
    case "AUTOALL": autoAll(); return "OK"
    case "AUTO":
        guard p.count == 2, let f = Int(p[1]) else { return "ERR usage" }
        setAuto(f); return "OK"
    case "SET":
        guard p.count == 3, let f = Int(p[1]), let r = Double(p[2]) else { return "ERR usage" }
        return setRPM(f, r)
    default: return "ERR unknown command"
    }
}

// MARK: - Socket server

guard smc_open() == 0 else { log("cannot open SMC"); exit(1) }
log("started, fans=\(fanCount), modeKey=\(hasModeKey), Ftst=\(hasForceTest), uid=\(allowedUID)")

signal(SIGPIPE, SIG_IGN)
for sig in [SIGTERM, SIGINT] {
    signal(sig) { _ in autoAll(); unlink(socketPath); exit(0) }
}

unlink(socketPath)
let server = socket(AF_UNIX, SOCK_STREAM, 0)
var addr = sockaddr_un()
addr.sun_family = sa_family_t(AF_UNIX)
withUnsafeMutableBytes(of: &addr.sun_path) { buf in
    _ = socketPath.utf8CString.withUnsafeBytes { src in memcpy(buf.baseAddress!, src.baseAddress!, min(src.count, buf.count - 1)) }
}
let bound = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
}
guard bound == 0, listen(server, 8) == 0 else { log("bind/listen failed: \(errno)"); exit(1) }
chmod(socketPath, 0o666) // anyone may connect; we check the peer's uid below

var lastContact = Date()

while true {
    var pfd = pollfd(fd: server, events: Int16(POLLIN), revents: 0)
    let ready = poll(&pfd, 1, 1000)

    if !manualFans.isEmpty && Date().timeIntervalSince(lastContact) > watchdogSeconds {
        log("app went quiet — returning fans to automatic")
        autoAll()
    }
    guard ready > 0 else { continue }

    let client = accept(server, nil, nil)
    guard client >= 0 else { continue }
    defer { close(client) }

    var uid: uid_t = 0, gid: gid_t = 0
    guard getpeereid(client, &uid, &gid) == 0, uid == allowedUID || uid == 0 else {
        _ = "ERR not allowed\n".withCString { send(client, $0, strlen($0), 0) }
        continue
    }
    var tv = timeval(tv_sec: 2, tv_usec: 0)
    setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var buf = [UInt8](repeating: 0, count: 512)
    let n = recv(client, &buf, buf.count - 1, 0)
    guard n > 0 else { continue }
    let text = String(decoding: buf.prefix(n), as: UTF8.self)
    var replies: [String] = []
    for line in text.split(whereSeparator: \.isNewline) {
        replies.append(handle(String(line).trimmingCharacters(in: .whitespaces)))
    }
    lastContact = Date()
    let reply = replies.joined(separator: "\n") + "\n"
    _ = reply.withCString { send(client, $0, strlen($0), 0) }
}
