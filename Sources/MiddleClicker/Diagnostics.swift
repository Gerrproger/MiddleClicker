import Foundation
import Darwin

struct DiagnosticOptions {
    let writeLog: Bool
    let writeStatus: Bool

    init(arguments: [String]) {
        writeLog = arguments.contains("--write-log")
        writeStatus = arguments.contains("--write-status")
    }
}

func validateStateDirectoryArgument(in arguments: [String]) throws {
    let flags = arguments.indices.filter { arguments[$0] == "--state-directory" }
    guard let index = flags.first else { return }
    guard flags.count == 1, arguments.indices.contains(index + 1),
          !arguments[index + 1].isEmpty, !arguments[index + 1].hasPrefix("--") else {
        throw NSError(domain: "MiddleClicker", code: 7, userInfo: [
            NSLocalizedDescriptionKey: "--state-directory requires one directory path."])
    }
}

func recordInstanceID(_ id: String, in descriptor: Int32) throws {
    let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    try file.truncate(atOffset: 0)
    try file.seek(toOffset: 0)
    try file.write(contentsOf: Data(id.utf8))
}

final class StatusStore {
    private let directory: URL
    private let instanceID: String
    private let writeFile: (Data, URL) throws -> Void
    private let setAvailable: (Bool) throws -> Void
    private var lastWritten: Data?
    private var hasPublished = false
    private var isAvailable = true
    private var statusURL: URL { directory.appendingPathComponent("status.json") }

    init(directory: URL, instanceID: String, setAvailable: @escaping (Bool) throws -> Void = { _ in },
         writeFile: @escaping (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }) {
        self.directory = directory
        self.instanceID = instanceID
        self.setAvailable = setAvailable
        self.writeFile = writeFile
    }

    func publish(_ values: [String: Any]) throws {
        var status = values
        status["instanceID"] = instanceID
        do {
            let data = try JSONSerialization.data(withJSONObject: status, options: [.prettyPrinted, .sortedKeys])
            if data == lastWritten && FileManager.default.fileExists(atPath: statusURL.path) { return }
            try writeFile(data, statusURL)
            if !isAvailable {
                try setAvailable(true)
                isAvailable = true
            }
            lastWritten = data
            hasPublished = true
        } catch {
            // A previous snapshot must not be presented as the current one.
            lastWritten = nil
            if isAvailable {
                do { try setAvailable(false); isAvailable = false } catch { }
            }
            if hasPublished { try? FileManager.default.removeItem(at: statusURL) }
            throw error
        }
    }

    func close() throws {
        guard hasPublished else { return }
        if FileManager.default.fileExists(atPath: statusURL.path) {
            try FileManager.default.removeItem(at: statusURL)
        }
        hasPublished = false
        lastWritten = nil
    }

    static func read(from directory: URL) throws -> Data {
        let unavailable = NSError(domain: "MiddleClicker", code: 6, userInfo: [
            NSLocalizedDescriptionKey: "No current status. Start MiddleClicker with --write-status."])
        let descriptor = Darwin.open(directory.appendingPathComponent("instance.lock").path, O_RDONLY)
        guard descriptor >= 0 else { throw unavailable }
        defer { Darwin.close(descriptor) }
        if flock(descriptor, LOCK_SH | LOCK_NB) == 0 {
            flock(descriptor, LOCK_UN)
            throw unavailable
        }
        guard errno == EWOULDBLOCK || errno == EAGAIN else { throw unavailable }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
        let id = String(decoding: file.readDataToEndOfFile(), as: UTF8.self)
        let data = try Data(contentsOf: directory.appendingPathComponent("status.json"))
        guard let status = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let storedID = status["instanceID"] as? String, !id.isEmpty, storedID == id else {
            throw unavailable
        }
        return data
    }
}

struct DiagnosticLog {
    let directory: URL
    let enabled: Bool

    func append(_ message: String) throws {
        guard enabled else { return }
        let url = directory.appendingPathComponent("activity.log")
        let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(message)\n".utf8)
        let manager = FileManager.default
        if manager.fileExists(atPath: url.path) {
            let attributes = try manager.attributesOfItem(atPath: url.path)
            if let size = attributes[.size] as? NSNumber, size.intValue < 65_536 {
                let handle = try FileHandle(forWritingTo: url)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: line)
                return
            }
        }
        try line.write(to: url, options: .atomic)
    }
}
