import Foundation

/// 简易日志：写文件 + 内存里保留最近 400 行，设置页可查看
public final class Log: @unchecked Sendable {
    public static let shared = Log()

    private let queue = DispatchQueue(label: "livegrab.log")
    private var lines: [String] = []
    private let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    public var fileURL: URL {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("LiveGrab.log")
    }

    public func log(_ level: String, _ message: String) {
        let line = "\(formatter.string(from: Date())) \(level) \(message)"
        queue.sync {
            lines.append(line)
            if lines.count > 400 { lines.removeFirst(lines.count - 400) }
            if let data = (line + "\n").data(using: .utf8) {
                if let handle = try? FileHandle(forWritingTo: fileURL) {
                    defer { try? handle.close() }
                    try? handle.seekToEnd()
                    try? handle.write(contentsOf: data)
                } else {
                    try? data.write(to: fileURL)
                }
            }
        }
    }

    public func info(_ message: String) { log("I", message) }
    public func warn(_ message: String) { log("W", message) }
    public func error(_ message: String) { log("E", message) }

    public func snapshot() -> String {
        queue.sync { lines.joined(separator: "\n") }
    }

    public func clear() {
        queue.sync {
            lines.removeAll()
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
