import Darwin
import Foundation

public enum HomebrewCLIError: Error, Equatable, LocalizedError, Sendable {
    case executableNotFound
    case commandFailed(String)
    /// The command ran past its time limit and was stopped.
    case timedOut(seconds: Int)

    public var errorDescription: String? {
        switch self {
        case .executableNotFound:
            return "Homebrew was not found. Install it or add it to /opt/homebrew/bin or /usr/local/bin."
        case let .commandFailed(detail):
            return detail
        case let .timedOut(seconds):
            return "Homebrew did not finish within \(seconds) seconds and was stopped."
        }
    }
}

/// Set by the timeout work item, read by the runner after the process exits.
private final class RunOutcome {
    private let lock = NSLock()
    private var didTimeOut = false

    func markTimedOut() {
        lock.lock()
        didTimeOut = true
        lock.unlock()
    }

    var timedOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return didTimeOut
    }
}

public struct HomebrewCLI: Sendable {
    public let executableURL: URL
    public let environment: [String: String]

    public init(executableURL: URL? = nil, environment: [String: String] = ProcessInfo.processInfo.environment) {
        let candidates = [
            "/opt/homebrew/bin/brew",
            "/usr/local/bin/brew",
            "/home/linuxbrew/.linuxbrew/bin/brew",
        ]
        let resolved = executableURL ?? candidates.compactMap { URL(fileURLWithPath: $0) }
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) })
        self.executableURL = resolved ?? URL(fileURLWithPath: "/nonexistent/brew")
        var merged = environment
        merged["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        merged["HOMEBREW_NO_ANALYTICS"] = "1"
        self.environment = merged
    }

    public var isAvailable: Bool {
        FileManager.default.isExecutableFile(atPath: executableURL.path)
    }

    public func run(_ arguments: [String], timeout: TimeInterval = 30) async throws -> String {
        guard isAvailable else { throw HomebrewCLIError.executableNotFound }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                process.environment = environment
                process.standardInput = FileHandle.nullDevice
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do { try process.run() } catch {
                    continuation.resume(throwing: HomebrewCLIError.commandFailed(error.localizedDescription))
                    return
                }
                let stdoutQueue = DispatchQueue(label: "com.makidesk.homebrew.stdout")
                let outcome = RunOutcome()
                var stdout = Data()
                var stderr = Data()
                let group = DispatchGroup()
                group.enter()
                stdoutQueue.async {
                    stdout = out.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    stderr = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let timeoutItem = DispatchWorkItem {
                    outcome.markTimedOut()
                    process.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: timeoutItem)
                // Wait for the main process first. A child process (brew runs Ruby and
                // other tools) can keep the pipes open after it dies, so the readers
                // get a bounded grace period instead of an unbounded wait.
                process.waitUntilExit()
                timeoutItem.cancel()
                if group.wait(timeout: .now() + 5) == .timedOut {
                    continuation.resume(throwing: HomebrewCLIError.timedOut(seconds: Int(timeout)))
                    return
                }
                if outcome.timedOut {
                    continuation.resume(throwing: HomebrewCLIError.timedOut(seconds: Int(timeout)))
                    return
                }
                let text = String(decoding: stdout, as: UTF8.self)
                if process.terminationStatus != 0 {
                    let detail = String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: HomebrewCLIError.commandFailed(detail.isEmpty ? "brew exited with code \(process.terminationStatus)" : detail))
                } else {
                    continuation.resume(returning: text)
                }
            }
        }
    }
}

public struct HomebrewReader: Sendable {
    public let cli: HomebrewCLI

    public init(cli: HomebrewCLI = HomebrewCLI()) { self.cli = cli }

    public func inventory() async throws -> HomebrewInventory {
        guard cli.isAvailable else { throw HomebrewCLIError.executableNotFound }

        async let versionTask = cli.run(["--version"], timeout: 10)
        async let prefixTask = cli.run(["--prefix"], timeout: 10)
        async let infoTask = cli.run(["info", "--json=v2", "--installed"], timeout: 45)
        async let leavesTask = cli.run(["leaves"], timeout: 20)
        async let caskTask = cli.run(["list", "--cask", "--versions"], timeout: 20)
        async let outdatedCaskTask = cli.run(["outdated", "--cask", "--json=v2"], timeout: 30)

        let version = try await versionTask
        let prefix = try await prefixTask
        let info = try await infoTask
        let leaves = try await leavesTask
        let caskVersions = try await caskTask
        let outdatedCasks = try await outdatedCaskTask

        let leafNames = Set(leaves.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) })
        return await Task.detached(priority: .utility) {
            var formulas = parseFormulas(info, leafNames: leafNames)
            let casks = parseCasks(caskVersions, outdatedJSON: outdatedCasks)
            enrichFormulas(&formulas, cli: cli, prefix: prefix)
            return HomebrewInventory(
                formulas: formulas,
                casks: casks,
                brewVersion: version.trimmingCharacters(in: .whitespacesAndNewlines),
                prefix: prefix.trimmingCharacters(in: .whitespacesAndNewlines),
                refreshedAt: Date()
            )
        }.value
    }

    public func uninstallFormula(_ name: String) async throws {
        _ = try await cli.run(["uninstall", name], timeout: 120)
    }

    public func uninstallCask(_ token: String) async throws {
        _ = try await cli.run(["uninstall", "--cask", token], timeout: 120)
    }

    public func upgradeFormula(_ name: String) async throws {
        _ = try await cli.run(["upgrade", name], timeout: 300)
    }

    public func upgradeCask(_ token: String) async throws {
        _ = try await cli.run(["upgrade", "--cask", token], timeout: 300)
    }

    public func cleanup() async throws {
        _ = try await cli.run(["cleanup"], timeout: 300)
    }

    public func autoremove() async throws {
        _ = try await cli.run(["autoremove"], timeout: 300)
    }

    public func bundleDump(to url: URL) async throws {
        _ = try await cli.run(["bundle", "dump", "--file=\(url.path)", "--force"], timeout: 60)
    }
}

private func parseFormulas(_ json: String, leafNames: Set<String>) -> [HomebrewFormula] {
    guard let data = json.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let entries = root["formulae"] as? [[String: Any]] else { return [] }

    return entries.compactMap { entry in
        guard let name = entry["name"] as? String else { return nil }
        let fullName = entry["full_name"] as? String ?? name
        let description = entry["desc"] as? String ?? ""
        let pinned = entry["pinned"] as? Bool ?? false
        let outdated = entry["outdated"] as? Bool ?? false
        let caveat = entry["caveats"] as? String
        let homepage = entry["homepage"] as? String
        let installed = (entry["installed"] as? [[String: Any]]) ?? []
        let versions = installed.compactMap { $0["version"] as? String }
        let installedOnRequest = installed.contains { $0["installed_on_request"] as? Bool == true }
        var formula = HomebrewFormula(
            name: name,
            fullName: fullName,
            description: description,
            installedVersions: versions,
            installedOnRequest: installedOnRequest,
            pinned: pinned,
            outdated: outdated,
            caveat: caveat,
            homepage: homepage,
            isLeaf: leafNames.contains(name)
        )
        if let first = installed.first,
           let time = first["time"] as? Double {
            formula.installedAt = Date(timeIntervalSince1970: time)
        }
        return formula
    }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
}

private func parseCasks(_ output: String, outdatedJSON: String) -> [HomebrewCask] {
    var outdatedNames = Set<String>()
    if let data = outdatedJSON.data(using: .utf8),
       let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let entries = root["casks"] as? [[String: Any]] {
        for entry in entries {
            if let name = entry["name"] as? String { outdatedNames.insert(name) }
            if let token = entry["token"] as? String { outdatedNames.insert(token) }
        }
    }
    let casks = output.split(separator: "\n").compactMap { (line: Substring) -> HomebrewCask? in
        let fields = line.split(whereSeparator: { $0.isWhitespace })
        guard let token = fields.first else { return nil }
        let version = fields.dropFirst().first.map(String.init)
        return HomebrewCask(token: String(token), name: String(token),
                            description: "", installedVersion: version,
                            currentVersion: nil,
                            outdated: outdatedNames.contains(String(token)), caveat: nil)
    }.sorted { (lhs: HomebrewCask, rhs: HomebrewCask) in
        lhs.token.localizedCaseInsensitiveCompare(rhs.token) == .orderedAscending
    }
    return casks
}

private func directorySize(at url: URL) -> Int64 {
    guard let enumerator = FileManager.default.enumerator(
        at: url,
        includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey],
        options: [.skipsHiddenFiles]
    ) else { return 0 }
    var bytes: Int64 = 0
    for case let fileURL as URL in enumerator {
        guard let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey,
                                                                  .fileSizeKey,
                                                                  .totalFileAllocatedSizeKey]),
              values.isRegularFile == true else { continue }
        bytes += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
    }
    return bytes
}

private func enrichFormulas(_ formulas: inout [HomebrewFormula], cli: HomebrewCLI, prefix: String) {
    let now = Date()
    for index in formulas.indices {
        let name = formulas[index].name
        let cellar = (prefix as NSString).deletingLastPathComponent + "/Cellar"
        let formulaRoot = (cellar as NSString).appendingPathComponent(name)
        formulas[index].sizeBytes = directorySize(at: URL(fileURLWithPath: formulaRoot))
        if let values = try? FileManager.default.contentsOfDirectory(atPath: formulaRoot),
           let newest = values.compactMap({ value -> URL? in
               let url = URL(fileURLWithPath: formulaRoot).appendingPathComponent(value)
               return (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true ? url : nil
           }).first {
            if let values = try? newest.resourceValues(forKeys: [.contentModificationDateKey]),
               let date = values.contentModificationDate {
                formulas[index].installedAt = date
            }
        }

        let optBin = (prefix as NSString).appendingPathComponent("bin")
        if let binEntries = try? FileManager.default.contentsOfDirectory(atPath: optBin) {
            var matches: [String] = []
            for entry in binEntries {
                let path = (optBin as NSString).appendingPathComponent(entry)
                guard let destination = try? FileManager.default.destinationOfSymbolicLink(atPath: path),
                      destination.contains("/\(name)/") || destination.contains("/\(name)@") else { continue }
                matches.append(path)
                if let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentAccessDateKey]),
                   let accessDate = values.contentAccessDate,
                   formulas[index].lastUsedAt == nil || accessDate > (formulas[index].lastUsedAt ?? .distantPast) {
                    formulas[index].lastUsedAt = accessDate
                    formulas[index].usageConfidence = .estimated
                }
            }
            formulas[index].binaryPaths = matches
        }

        parseShellHistory(for: &formulas[index])
        if formulas[index].lastUsedAt == nil,
           let installedAt = formulas[index].installedAt,
           installedAt < now {
            formulas[index].usageCount = 0
            formulas[index].usageConfidence = .unknown
        }
    }
}

private func parseShellHistory(for formula: inout HomebrewFormula) {
    let home = NSHomeDirectory()
    for historyName in ["zsh_history", "bash_history"] {
        let url = URL(fileURLWithPath: home).appendingPathComponent(".\(historyName)")
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]),
              let text = String(data: data, encoding: .utf8) else { continue }
        var last: Date?
        var count = 0
        for rawLine in text.components(separatedBy: .newlines) {
            var command = rawLine
            var timestamp: TimeInterval?
            if rawLine.hasPrefix(": "), let separator = rawLine.range(of: ";") {
                let prefix = String(rawLine[..<separator.lowerBound])
                let parts = prefix.split(separator: ":")
                if parts.count >= 3, let epoch = TimeInterval(parts[1].trimmingCharacters(in: .whitespaces)) {
                    timestamp = epoch
                }
                command = String(rawLine[separator.upperBound...])
            }
            let first = command.split(whereSeparator: \.isWhitespace).first.map(String.init)
            guard first == formula.name || formula.binaryPaths.contains(where: { $0.hasSuffix("/\(first ?? "")") }) else { continue }
            count += 1
            if let timestamp {
                let date = Date(timeIntervalSince1970: timestamp)
                if last == nil || date > last! { last = date }
            }
        }
        if let last {
            if formula.lastUsedAt == nil || last > formula.lastUsedAt! {
                formula.lastUsedAt = last
            }
            formula.usageCount = max(formula.usageCount, count)
            formula.usageConfidence = .measured
        }
    }
}
