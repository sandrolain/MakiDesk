import Foundation

/// Runs a command-line tool with a time limit and reads its output in parallel.
///
/// The time limit stops the process itself. A child process that keeps the
/// output pipes open after its parent dies cannot block the caller forever:
/// after the process exits, the readers get a bounded grace period.
public enum BoundedProcess {
    public struct Result: Sendable {
        public let status: Int32
        public let stdout: Data
        public let stderr: Data
    }

    public enum Failure: Error, Equatable, Sendable {
        case launchFailed(String)
        case timedOut
    }

    /// Set by the timeout work item and read after the process exits.
    private final class TimeoutFlag {
        private let lock = NSLock()
        private var fired = false

        func fire() {
            lock.lock()
            fired = true
            lock.unlock()
        }

        var hasFired: Bool {
            lock.lock()
            defer { lock.unlock() }
            return fired
        }
    }

    public static func run(executable: URL,
                           arguments: [String],
                           environment: [String: String],
                           timeout: TimeInterval,
                           grace: TimeInterval = 5) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = arguments
                process.environment = environment
                process.standardInput = FileHandle.nullDevice
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: Failure.launchFailed(error.localizedDescription))
                    return
                }

                let readers = DispatchGroup()
                var stdout = Data()
                var stderr = Data()
                readers.enter()
                DispatchQueue.global(qos: .utility).async {
                    stdout = out.fileHandleForReading.readDataToEndOfFile()
                    readers.leave()
                }
                readers.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderr = err.fileHandleForReading.readDataToEndOfFile()
                    readers.leave()
                }

                let flag = TimeoutFlag()
                let timeoutItem = DispatchWorkItem {
                    flag.fire()
                    process.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutItem)

                process.waitUntilExit()
                timeoutItem.cancel()
                if readers.wait(timeout: .now() + grace) == .timedOut {
                    // A child still holds the pipes. Stop waiting for its output.
                    continuation.resume(throwing: Failure.timedOut)
                    return
                }
                if flag.hasFired {
                    continuation.resume(throwing: Failure.timedOut)
                    return
                }
                continuation.resume(returning: Result(status: process.terminationStatus,
                                                      stdout: stdout,
                                                      stderr: stderr))
            }
        }
    }
}
