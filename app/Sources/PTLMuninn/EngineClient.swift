import Foundation

/// A JSON value as the engine sends it. Reading a missing key gives `.null`, never a crash.
enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(_ any: Any?) {
        switch any {
        case let n as NSNumber:
            self = CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .number(n.doubleValue)
        case let s as String: self = .string(s)
        case let a as [Any]: self = .array(a.map { JSONValue($0) })
        case let o as [String: Any]: self = .object(o.mapValues { JSONValue($0) })
        default: self = .null
        }
    }

    static func parse(_ text: String) -> JSONValue {
        guard let data = text.data(using: .utf8),
              let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        else { return .null }
        return JSONValue(any)
    }

    subscript(key: String) -> JSONValue {
        if case .object(let o) = self { return o[key] ?? .null }
        return .null
    }

    subscript(index: Int) -> JSONValue {
        if case .array(let a) = self, a.indices.contains(index) { return a[index] }
        return .null
    }

    var isNull: Bool { self == .null }
    var string: String { if case .string(let s) = self { return s }; return "" }
    var double: Double { if case .number(let n) = self { return n }; return 0 }
    var int: Int { Int(double) }
    var bool: Bool { if case .bool(let b) = self { return b }; return false }
    var array: [JSONValue] { if case .array(let a) = self { return a }; return [] }
    var strings: [String] { array.map(\.string) }
}

struct EngineError: Error, LocalizedError {
    let code: String
    let message: String
    let details: JSONValue
    var errorDescription: String? { message }
}

/// Where the engine and a Python that can run it are, on this Mac.
struct EngineLocation: Sendable {
    let python: String
    let engineDir: URL
    let profilesDir: URL?
    let dataDir: String?
    /// The Python the app carries (app/package.sh): its standard library, and the folder of
    /// the ExifTool that comes with it. Both nil for a Python of this Mac.
    var pythonHome: String? = nil
    var toolsDir: String? = nil

    /// What the engine process is started with, beside the arguments.
    func environment(_ base: [String: String]) -> [String: String] {
        var env = base
        env["PYTHONPATH"] = engineDir.path
        env["PYTHONUNBUFFERED"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        if let home = pythonHome {
            // The app's own Python reads only its own library: nothing the user installed.
            env["PYTHONHOME"] = home
            env["PYTHONNOUSERSITE"] = "1"
            env["PYTHONSAFEPATH"] = "1"
        }
        var path = "/opt/homebrew/bin:/usr/local/bin:" + (base["PATH"] ?? "/usr/bin:/bin")
        if let tools = toolsDir {
            // The ExifTool of the app comes first, and runs with the Perl of macOS.
            path = tools + ":/usr/bin:/bin:/usr/sbin:/sbin:" + path
        }
        env["PATH"] = path
        if let profiles = profilesDir { env["MUNINN_PROFILES"] = profiles.path }
        return env
    }

    static func find() throws -> EngineLocation {
        let env = ProcessInfo.processInfo.environment
        let fm = FileManager.default
        func isEngine(_ url: URL) -> Bool {
            fm.fileExists(atPath: url.appendingPathComponent("muninn/__init__.py").path)
        }
        var engine: URL?
        var profiles: URL?
        if let given = env["MUNINN_ENGINE_DIR"], isEngine(URL(fileURLWithPath: given)) {
            engine = URL(fileURLWithPath: given)
        } else if let res = Bundle.main.resourceURL, isEngine(res.appendingPathComponent("engine")) {
            engine = res.appendingPathComponent("engine")
            profiles = res.appendingPathComponent("profiles")
        } else if var dir = Bundle.main.executableURL?.deletingLastPathComponent() {
            // Running from the checkout (swift run): walk up to the folder that holds engine/.
            for _ in 0..<8 {
                if isEngine(dir.appendingPathComponent("engine")) {
                    engine = dir.appendingPathComponent("engine")
                    profiles = dir.appendingPathComponent("profiles")
                    break
                }
                dir = dir.deletingLastPathComponent()
            }
        }
        guard let engineDir = engine else {
            throw EngineError(code: "no_engine", message: "The engine was not found inside the app.",
                              details: .null)
        }
        if let given = env["MUNINN_PROFILES"] { profiles = URL(fileURLWithPath: given) }

        // The app made by app/package.sh carries its own Python and ExifTool: nothing to install.
        // When that Python does not start, no other is looked for (decision 58): another one
        // is not the Python the app was made and checked with, and /usr/bin/python3, on a Mac
        // without Apple's command line tools, opens a dialog that offers to install them.
        // The person is told why instead, and can report it.
        if env["MUNINN_PYTHON"] == nil,
           let python = Bundle.main.executableURL?.deletingLastPathComponent()
               .appendingPathComponent("muninn-engine").path,
           let home = Bundle.main.resourceURL?.appendingPathComponent("python").path,
           fm.fileExists(atPath: home + "/lib") {
            let tools = Bundle.main.resourceURL?.appendingPathComponent("exiftool").path
            let own = EngineLocation(
                python: python, engineDir: engineDir, profilesDir: profiles,
                dataDir: env["MUNINN_DATA_DIR"], pythonHome: home,
                toolsDir: tools.flatMap { fm.isExecutableFile(atPath: $0 + "/exiftool") ? $0 : nil })
            guard let failure = StartTest.run(own, env: env) else { return own }
            let message = "The Python inside the app did not start: \(failure.reason)"
            FileHandle.standardError.write(Data((message + "\n" + failure.stderr + "\n").utf8))
            throw EngineError(code: "own_python", message: message, details: failure.details(python: python))
        }

        // A build of app/build.sh: the Python of this Mac.
        var candidates = [engineDir.appendingPathComponent(".venv/bin/python").path]
        for folder in ["/opt/homebrew/bin", "/usr/local/bin",
                       "/Library/Frameworks/Python.framework/Versions/Current/bin", "/usr/bin"] {
            candidates += ["python3", "python3.14", "python3.13", "python3.12", "python3.11"]
                .map { folder + "/" + $0 }
        }
        if let given = env["MUNINN_PYTHON"] { candidates.insert(given, at: 0) }
        for path in candidates where fm.isExecutableFile(atPath: path) {
            let location = EngineLocation(python: path, engineDir: engineDir, profilesDir: profiles,
                                          dataDir: env["MUNINN_DATA_DIR"])
            if StartTest.run(location, env: env) == nil { return location }
        }
        throw EngineError(code: "no_python",
                          message: "Python 3.11 or newer was not found on this Mac.", details: .null)
    }
}

/// The start test of a Python, before the engine is started with it: does it run, and is it
/// 3.11 or newer? When it fails, it says why, in words to report: how the Python ended, and
/// the end of what it wrote on standard error.
struct StartTest: Equatable {
    var status: Int32? = nil        // its exit status, when it ended by itself
    var signal: Int32? = nil        // the signal that ended it
    var timedOut = false            // no answer within `limit`
    var launch = ""                 // why it could not be started at all
    var stderr = ""                 // the end of what it wrote on standard error

    /// A first start can be slow: macOS checks the signature of a downloaded app.
    static let limit: TimeInterval = 60
    /// The characters of standard error that are kept.
    static let kept = 2_000

    /// Runs the test. Nil when the Python works.
    static func run(_ location: EngineLocation, env: [String: String],
                    limit: TimeInterval = StartTest.limit) -> StartTest? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: location.python)
        process.arguments = ["-c", "import sys; sys.exit(0 if sys.version_info >= (3, 11) else 1)"]
        process.environment = location.environment(env)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        // Standard error is read as it comes, so that a Python that writes much never waits.
        let errors = Pipe()
        let written = Written()
        errors.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil; written.close() } else { written.add(chunk) }
        }
        process.standardError = errors
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do {
            try process.run()
        } catch {
            errors.fileHandleForReading.readabilityHandler = nil
            return StartTest(launch: error.localizedDescription)
        }
        var test = StartTest()
        if ended.wait(timeout: .now() + limit) == .timedOut {
            test.timedOut = true
            process.terminate()
            if ended.wait(timeout: .now() + 2) == .timedOut {
                kill(process.processIdentifier, SIGKILL)
                ended.wait()
            }
        }
        written.wait(1)
        errors.fileHandleForReading.readabilityHandler = nil
        test.stderr = String(String(decoding: written.data, as: UTF8.self).suffix(kept))
        if test.timedOut { return test }
        switch process.terminationReason {
        case .uncaughtSignal: test.signal = process.terminationStatus
        default:
            if process.terminationStatus == 0 { return nil }
            test.status = process.terminationStatus
        }
        return test
    }

    /// How it ended: "exit status 1", "killed by signal 9 (SIGKILL)", "did not answer
    /// within 60 s", "could not be started: ...".
    var ending: String {
        if !launch.isEmpty { return "could not be started: \(launch)" }
        if timedOut { return "did not answer within \(Int(Self.limit)) s" }
        if let signal {
            let names: [Int32: String] = [SIGKILL: "SIGKILL", SIGABRT: "SIGABRT", SIGSEGV: "SIGSEGV",
                                          SIGBUS: "SIGBUS", SIGILL: "SIGILL", SIGTERM: "SIGTERM",
                                          SIGTRAP: "SIGTRAP"]
            return "killed by signal \(signal)" + (names[signal].map { " (\($0))" } ?? "")
        }
        return "exit status \(status ?? -1)"
    }

    /// The ending, and the line of standard error that says the most: the last one that
    /// names an error, or the last line.
    var reason: String {
        let lines = stderr.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let telling = ["Error", "error", "dyld", "denied", "not permitted", "not valid", "Killed"]
        let line = lines.last(where: { line in telling.contains(where: line.contains) }) ?? lines.last
        guard let line else { return ending }
        return ending + "; " + String(line.prefix(200))
    }

    /// What the error carries for "Technical details" and for a report.
    func details(python: String) -> JSONValue {
        var details: [String: JSONValue] = [
            "python": .string(python),
            "status": status.map { .number(Double($0)) } ?? .null,
            "signal": signal.map { .number(Double($0)) } ?? .null,
            "timed_out": .bool(timedOut),
            "stderr": .string(stderr),
        ]
        if !launch.isEmpty { details["launch"] = .string(launch) }
        return .object(details)
    }

    /// What standard error holds so far, kept to its last 64 KB, and when it ended.
    private final class Written: @unchecked Sendable {
        private let lock = NSLock()
        private var bytes = Data()
        private let ended = DispatchSemaphore(value: 0)

        func add(_ chunk: Data) {
            lock.lock()
            bytes.append(chunk)
            if bytes.count > 65_536 { bytes = bytes.suffix(65_536) }
            lock.unlock()
        }

        func close() { ended.signal() }

        /// Waits for the end of standard error, for at most `seconds`: a process the Python
        /// started could keep it open.
        func wait(_ seconds: TimeInterval) { _ = ended.wait(timeout: .now() + seconds) }

        var data: Data {
            lock.lock()
            defer { lock.unlock() }
            return bytes
        }
    }
}

/// Owns the engine process and speaks the protocol of docs/PROTOCOL.md with it.
/// It knows nothing about photos: it sends requests and hands back answers and events.
final class EngineClient: @unchecked Sendable {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let lock = NSLock()
    private var nextID = 0
    private var waiting: [Int: CheckedContinuation<JSONValue, Error>] = [:]
    private var listeners: [Int: (JSONValue) -> Void] = [:]
    private var buffer = Data()
    private var closed = false

    init(_ location: EngineLocation) throws {
        process.executableURL = URL(fileURLWithPath: location.python)
        var args = ["-m", "muninn"]
        if let dir = location.dataDir { args += ["--data-dir", dir] }
        process.arguments = args + ["serve"]
        process.environment = location.environment(ProcessInfo.processInfo.environment)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.standardError
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                self?.engineEnded()
            } else {
                self?.receive(data)
            }
        }
        try process.run()
    }

    /// Send a request and wait for its answer. Events of the request go to `onEvent`.
    func call(_ method: String, _ params: [String: Any] = [:],
              started: ((Int) -> Void)? = nil,
              onEvent: ((JSONValue) -> Void)? = nil) async throws -> JSONValue {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if closed {
                lock.unlock()
                continuation.resume(throwing: EngineError(
                    code: "engine_stopped", message: "The engine stopped.", details: .null))
                return
            }
            nextID += 1
            let id = nextID
            waiting[id] = continuation
            if let onEvent { listeners[id] = onEvent }
            lock.unlock()
            started?(id)
            write(["id": id, "method": method, "params": params])
        }
    }

    /// Ask a running request to stop. It still sends its own answer.
    func cancel(_ id: Int) {
        lock.lock()
        nextID += 1
        let mine = nextID
        lock.unlock()
        write(["id": mine, "method": "cancel", "params": ["id": id]])
    }

    func stop() {
        try? input.fileHandleForWriting.close()     // the engine stops by itself when stdin closes
    }

    private func write(_ object: [String: Any]) {
        guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
        data.append(0x0A)
        try? input.fileHandleForWriting.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        lock.lock()
        buffer.append(data)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            lines.append(buffer.subdata(in: buffer.startIndex..<newline))
            buffer.removeSubrange(buffer.startIndex...newline)
        }
        lock.unlock()
        for line in lines {
            guard let any = try? JSONSerialization.jsonObject(with: line) else { continue }
            handle(JSONValue(any))
        }
    }

    private func handle(_ message: JSONValue) {
        let id = message["id"].int
        if !message["event"].isNull {
            lock.lock()
            let listener = listeners[id]
            lock.unlock()
            listener?(message["data"])
            return
        }
        lock.lock()
        let continuation = waiting.removeValue(forKey: id)
        listeners.removeValue(forKey: id)
        lock.unlock()
        guard let continuation else { return }
        if message["ok"].bool {
            continuation.resume(returning: message["result"])
        } else {
            let error = message["error"]
            continuation.resume(throwing: EngineError(
                code: error["code"].string, message: error["message"].string,
                details: error["details"]))
        }
    }

    private func engineEnded() {
        lock.lock()
        closed = true
        let pending = waiting
        waiting.removeAll()
        listeners.removeAll()
        lock.unlock()
        for (_, continuation) in pending {
            continuation.resume(throwing: EngineError(
                code: "engine_stopped", message: "The engine stopped unexpectedly.", details: .null))
        }
    }
}
