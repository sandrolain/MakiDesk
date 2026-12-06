import Foundation
import Darwin
import MakiTerminalCore

protocol CopilotUsageProvider: AnyObject {
    func refresh(completion: @escaping (Result<CopilotAccountUsage, Error>) -> Void)
    func cancel()
}

/// Uses GitHub CLI's authenticated, read-only API requests so MakiDesk never
/// reads or stores GitHub credentials itself.
final class GitHubCopilotUsageReader: CopilotUsageProvider {
    private let queue = DispatchQueue(label: "com.makidesk.terminal.copilot-usage",
                                      qos: .utility)
    private let lock = NSLock()
    private var process: Process?
    private var generation: UInt64 = 0
    private var timedOutGeneration: UInt64?
    private var workerRunning = false
    private var pendingRequest: RefreshRequest?

    private struct RefreshRequest {
        let generation: UInt64
        let completion: (Result<CopilotAccountUsage, Error>) -> Void
    }

    func refresh(completion: @escaping (Result<CopilotAccountUsage, Error>) -> Void) {
        lock.lock()
        generation &+= 1
        let request = RefreshRequest(generation: generation, completion: completion)
        let shouldStartWorker = workerRunning == false
        if shouldStartWorker {
            workerRunning = true
        } else {
            pendingRequest = request
        }
        lock.unlock()
        if shouldStartWorker {
            queue.async { [weak self] in self?.drain(request) }
        }
    }

    func cancel() {
        lock.lock()
        generation &+= 1
        pendingRequest = nil
        let active = process
        process = nil
        lock.unlock()
        guard let active, active.isRunning else { return }
        Self.stop(active)
    }

    private func drain(_ first: RefreshRequest) {
        var next: RefreshRequest? = first
        while let request = next {
            let result = Result { try readUsage(generation: request.generation) }
            lock.lock()
            let isCurrent = generation == request.generation
            next = pendingRequest
            pendingRequest = nil
            if next == nil { workerRunning = false }
            lock.unlock()

            if isCurrent {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.lock.lock()
                    let stillCurrent = self.generation == request.generation
                    self.lock.unlock()
                    guard stillCurrent else { return }
                    request.completion(result)
                }
            }
        }
    }

    private func readUsage(generation expected: UInt64) throws -> CopilotAccountUsage {
        guard let executable = Self.githubExecutable() else { throw ReaderError.githubUnavailable }
        let loginData = try run(executable: executable,
                                arguments: ["api", "user", "--jq", ".login"],
                                generation: expected,
                                maximumOutputBytes: 4 * 1024)
        guard let login = String(data: loginData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              Self.isValidLogin(login) else {
            throw ReaderError.invalidAccount
        }
        let date = Date()
        let components = Calendar.current.dateComponents([.year, .month], from: date)
        guard let year = components.year, let month = components.month else {
            throw ReaderError.invalidResponse
        }
        let prefix = "users/\(login)/settings/billing"
        let period = "year=\(year)&month=\(month)"
        let premiumData = try? run(
            executable: executable,
            arguments: ["api", "\(prefix)/premium_request/usage?\(period)&product=Copilot"],
            generation: expected,
            maximumOutputBytes: 512 * 1024
        )
        let creditData = try? run(
            executable: executable,
            arguments: ["api", "\(prefix)/ai_credit/usage?\(period)"],
            generation: expected,
            maximumOutputBytes: 512 * 1024
        )
        guard premiumData != nil || creditData != nil else {
            throw ReaderError.usageUnavailable
        }
        let premiumObject = premiumData.flatMap(Self.jsonObject)
        let creditObject = creditData.flatMap(Self.jsonObject)
        guard let usage = CopilotAccountUsageParser.parse(
            premiumRequests: premiumObject,
            aiCredits: creditObject,
            premiumRequestsReportAvailable: premiumData != nil,
            aiCreditsReportAvailable: creditData != nil,
            updatedAt: date
        ) else {
            throw ReaderError.invalidResponse
        }
        return usage
    }

    private func run(executable: String,
                     arguments: [String],
                     generation expected: UInt64,
                     maximumOutputBytes: Int) throws -> Data {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: executable)
        child.arguments = arguments
        let output = Pipe()
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        let accumulator = OutputAccumulator(maximumBytes: maximumOutputBytes)

        lock.lock()
        guard generation == expected else { lock.unlock(); throw ReaderError.cancelled }
        process = child
        lock.unlock()
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            try? output.fileHandleForReading.close()
            lock.lock()
            if process === child { process = nil }
            lock.unlock()
        }

        do {
            try child.run()
        } catch {
            throw ReaderError.launchFailed
        }
        lock.lock()
        let cancelled = generation != expected || process !== child
        lock.unlock()
        if cancelled {
            Self.stop(child)
            throw ReaderError.cancelled
        }

        output.fileHandleForReading.readabilityHandler = { handle in
            let shouldContinue = accumulator.read(handle)
            if shouldContinue == false, child.isRunning { child.terminate() }
        }
        let timeoutWork = DispatchWorkItem { [weak self, weak child] in
            guard let self, let child, child.isRunning else { return }
            self.lock.lock()
            let shouldStop = self.generation == expected && self.process === child
            if shouldStop { self.timedOutGeneration = expected }
            self.lock.unlock()
            if shouldStop { Self.stop(child) }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 12,
                                                      execute: timeoutWork)
        let finished = accumulator.finished.wait(timeout: .now() + 14) == .success
        if finished == false, child.isRunning { Self.stop(child) }
        child.waitUntilExit()
        timeoutWork.cancel()

        lock.lock()
        let timedOut = timedOutGeneration == expected
        let stillCurrent = generation == expected
        lock.unlock()
        guard stillCurrent else { throw ReaderError.cancelled }
        if timedOut || finished == false { throw ReaderError.timeout }
        if accumulator.exceededLimit { throw ReaderError.invalidResponse }
        guard child.terminationStatus == 0 else { throw ReaderError.usageUnavailable }
        return accumulator.data
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        process.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    private static func jsonObject(_ data: Data) -> Any? {
        try? JSONSerialization.jsonObject(with: data)
    }

    private static func isValidLogin(_ login: String) -> Bool {
        (1...39).contains(login.count)
            && login.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    private static func githubExecutable() -> String? {
        let candidates = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]
        if let path = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
            return path
        }
        for directory in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let candidate = String(directory) + "/gh"
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return nil
    }

    private enum ReaderError: LocalizedError {
        case githubUnavailable, launchFailed, invalidAccount, invalidResponse
        case usageUnavailable, timeout, cancelled

        var errorDescription: String? {
            switch self {
            case .githubUnavailable:
                return "GitHub CLI was not found. Install `gh` to show Copilot usage."
            case .launchFailed:
                return "GitHub CLI could not start."
            case .invalidAccount:
                return "GitHub CLI did not return a valid account."
            case .invalidResponse:
                return "GitHub returned an invalid Copilot usage report."
            case .usageUnavailable:
                return "Copilot billing usage is unavailable. Check GitHub CLI authentication and billing permissions."
            case .timeout:
                return "GitHub Copilot usage request timed out."
            case .cancelled:
                return "GitHub Copilot usage refresh was cancelled."
            }
        }
    }
}

private final class OutputAccumulator {
    private let lock = NSLock()
    private let maximumBytes: Int
    private var storage = Data()
    private var didFinish = false
    private var didExceedLimit = false
    let finished = DispatchSemaphore(value: 0)

    init(maximumBytes: Int) {
        self.maximumBytes = maximumBytes
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    var exceededLimit: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didExceedLimit
    }

    func read(_ handle: FileHandle) -> Bool {
        let chunk = handle.availableData
        lock.lock()
        defer { lock.unlock() }
        guard chunk.isEmpty == false else {
            finishLocked()
            return false
        }
        guard chunk.count <= maximumBytes - storage.count else {
            didExceedLimit = true
            finishLocked()
            return false
        }
        storage.append(chunk)
        return true
    }

    private func finishLocked() {
        guard didFinish == false else { return }
        didFinish = true
        finished.signal()
    }
}
