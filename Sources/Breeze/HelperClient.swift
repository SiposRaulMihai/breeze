import Foundation

/// Talks to BreezeHelper (root LaunchDaemon) over a Unix socket and installs it.
enum HelperClient {
    static let label = "ro.razzzotto.breeze.helper"
    static let socketPath = "/var/run/breeze-fan.sock"
    static let installedBinary = "/Library/PrivilegedHelperTools/\(label)"
    static let daemonPlist = "/Library/LaunchDaemons/\(label).plist"

    private static let queue = DispatchQueue(label: "breeze.helper.client")

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: installedBinary) }

    static func send(_ commands: [String], completion: ((String?) -> Void)? = nil) {
        queue.async {
            let reply = sendSync(commands)
            if let completion { DispatchQueue.main.async { completion(reply) } }
        }
    }

    /// Blocking round trip. Returns nil if the helper isn't reachable.
    static func sendSync(_ commands: [String]) -> String? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var tv = timeval(tv_sec: 8, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            _ = socketPath.utf8CString.withUnsafeBytes { src in
                memcpy(buf.baseAddress!, src.baseAddress!, min(src.count, buf.count - 1))
            }
        }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard ok == 0 else { return nil }
        let msg = commands.joined(separator: "\n") + "\n"
        _ = msg.withCString { Darwin.send(fd, $0, strlen($0), 0) }
        var buf = [UInt8](repeating: 0, count: 1024)
        let n = recv(fd, &buf, buf.count, 0)
        guard n > 0 else { return nil }
        return String(decoding: buf.prefix(n), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Install / uninstall (asks for the admin password once)

    static func install() throws {
        guard let helper = Bundle.main.url(forResource: "BreezeHelper", withExtension: nil) else {
            throw HelperError("BreezeHelper is missing from the app bundle.")
        }
        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [installedBinary, String(getuid())],
            "RunAtLoad": true,
            "KeepAlive": true,
            "StandardOutPath": "/var/log/breeze-helper.log",
            "StandardErrorPath": "/var/log/breeze-helper.log",
        ]
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("\(label).plist")
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: tmp)

        let script = """
        launchctl bootout system/\(label) 2>/dev/null; \
        mkdir -p /Library/PrivilegedHelperTools && \
        cp \(q(helper.path)) \(q(installedBinary)) && \
        chown root:wheel \(q(installedBinary)) && chmod 755 \(q(installedBinary)) && \
        cp \(q(tmp.path)) \(q(daemonPlist)) && \
        chown root:wheel \(q(daemonPlist)) && chmod 644 \(q(daemonPlist)) && \
        launchctl bootstrap system \(q(daemonPlist))
        """
        try runAsAdmin(script)
    }

    static func uninstall() throws {
        _ = sendSync(["AUTOALL"])
        let script = """
        launchctl bootout system/\(label) 2>/dev/null; \
        rm -f \(q(daemonPlist)) \(q(installedBinary)) \(q(socketPath))
        """
        try runAsAdmin(script)
    }

    private static func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    private static func runAsAdmin(_ shell: String) throws {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source = "do shell script \"\(escaped)\" with administrator privileges"
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err {
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            if code == -128 { throw HelperError("Cancelled.") }
            throw HelperError(err[NSAppleScript.errorMessage] as? String ?? "Install failed.")
        }
    }
}

struct HelperError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
