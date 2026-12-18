import Foundation

/// The tmux preset (F3 L2): a session named after the workspace, attached or
/// created, so closing and reopening the pane returns to the same session.
public enum TmuxSession {
    /// MakiDesk-created sessions use a dedicated socket so they cannot change the
    /// user's default tmux server or inherit its mutable server options.
    public static let managedSocketName = "makidesk-terminal"
    public static var sessionReselectionRequiredCommand: String {
        shellScriptCommand("""
    # MAKIDESK_SESSION_RESELECTION_REQUIRED
    printf '%s\\n' 'MakiDesk could not verify the saved tmux session. Select it again from the + menu.' >&2
    exec "${SHELL:-/bin/zsh}" -l
    """)
    }

    public struct Reference: Codable, Equatable, Sendable {
        public let target: String
        public let socketName: String?
        public let identity: UUID?
        public let sessionCreated: Int64?
        public let serverPID: Int32?
        public let serverStartTime: Int64?

        public init(target: String,
                    socketName: String?,
                    identity: UUID?,
                    sessionCreated: Int64? = nil,
                    serverPID: Int32? = nil,
                    serverStartTime: Int64? = nil) {
            self.target = target
            self.socketName = socketName
            self.identity = identity
            self.sessionCreated = sessionCreated
            self.serverPID = serverPID
            self.serverStartTime = serverStartTime
        }

        public var hasVerifiableExternalIdentity: Bool {
            guard target.hasPrefix("$"), target.count > 1,
                  target.dropFirst().allSatisfy(\.isNumber),
                  let sessionCreated, sessionCreated >= 0,
                  let serverPID, serverPID > 0,
                  let serverStartTime, serverStartTime >= 0 else { return false }
            return true
        }
    }
    private static let enumerationTimeout: TimeInterval = 5
    private static let commandTimeout: TimeInterval = 2
    private static let sessionOutputLimit = 1024 * 1024
    private static let diagnosticOutputLimit = 16 * 1024
    private static let maximumEnumeratedSessions = 512
    private static let maximumStatusRetries = 5
    private static let managedHistoryLimit = 10_000

    public struct Session: Equatable, Sendable, Identifiable {
        /// Stable tmux target (for example `$3`), safe even when a name has shell syntax.
        public let target: String
        public let name: String
        public let clientCount: Int
        public let socketName: String?
        public let referenceID: UUID?
        public let sessionCreated: Int64?
        public let serverPID: Int32?
        public let serverStartTime: Int64?
        public var id: String { target }

        public init(target: String,
                    name: String,
                    clientCount: Int = 0,
                    socketName: String? = nil,
                    referenceID: UUID? = nil,
                    sessionCreated: Int64? = nil,
                    serverPID: Int32? = nil,
                    serverStartTime: Int64? = nil) {
            self.target = target
            self.name = name
            self.clientCount = clientCount
            self.socketName = socketName
            self.referenceID = referenceID
            self.sessionCreated = sessionCreated
            self.serverPID = serverPID
            self.serverStartTime = serverStartTime
        }
    }

    public typealias UnattachedSession = Session

    private static let statusLock = NSLock()
    private static let statusQueue = DispatchQueue(label: "com.makidesk.terminal.tmux-status",
                                                   qos: .utility)
    private static var statusGenerations: [String: UInt64] = [:]
    private static var globalStatusGenerations: [String: UInt64] = [:]

    /// Reads the active pane's current directory for a terminal attached to a
    /// tmux session. Call from a worker queue.
    public static func currentPaneDirectory(target: String,
                                            executable: URL? = executableURL(),
                                            socketName: String? = nil) -> String? {
        guard target.isEmpty == false, let executable else { return nil }
        guard case let .success(data) = TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["display-message", "-p", "-t", target,
                                                       "#{pane_current_path}"],
            timeout: commandTimeout,
            maximumOutputBytes: diagnosticOutputLimit
        ) else {
            return nil
        }
        guard let directory = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              directory.isEmpty == false else { return nil }
        return directory
    }

    private static let clearQueue = DispatchQueue(label: "com.makidesk.terminal.tmux-clear",
                                                  qos: .userInitiated)

    /// ⌘K for a tmux-backed pane: the terminal only sees tmux's alternate
    /// screen, so the screen and history have to be cleared inside tmux. A
    /// full-screen program or copy mode is left untouched.
    public static func clear(target: String,
                             socketName: String? = nil,
                             executable: URL? = executableURL(),
                             completion: (() -> Void)? = nil) {
        guard target.isEmpty == false, let executable else {
            completion?()
            return
        }
        clearQueue.async {
            defer { completion?() }
            func run(_ arguments: [String]) -> Data? {
                try? TmuxProcessRunner.run(
                    executable: executable,
                    arguments: serverArguments(socketName) + arguments,
                    timeout: commandTimeout,
                    maximumOutputBytes: diagnosticOutputLimit
                ).get()
            }
            guard let state = run(["display-message", "-p", "-t", target,
                                   "#{alternate_on}#{pane_in_mode}"]),
                  String(data: state, encoding: .utf8)?
                      .trimmingCharacters(in: .whitespacesAndNewlines) == "00",
                  run(["send-keys", "-t", target, "C-l"]) != nil else { return }
            // Redrawing pushes the old screen into the history; give the shell
            // time to do it before the history is dropped.
            Thread.sleep(forTimeInterval: 0.15)
            _ = run(["clear-history", "-t", target])
        }
    }

    /// Returns every session, including sessions with clients attached elsewhere.
    /// Call away from the main queue.
    public static func sessions(
        executable: URL? = executableURL(),
        socketName: String? = nil
    ) -> Result<[Session], TmuxCommandFailure> {
        guard let executable else { return .failure(.executableUnavailable) }
        let format: String
        if socketName == managedSocketName {
            format = "#{session_id}\t#{session_name}\t#{session_attached}"
                + "\t#{@makidesk_session_ref}\t#{session_created}\t#{pid}\t#{start_time}"
        } else {
            format = "#{session_id}\t#{session_name}\t#{session_attached}"
                + "\t#{session_created}\t#{pid}\t#{start_time}"
        }
        switch TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["list-sessions", "-F", format],
            timeout: enumerationTimeout,
            maximumOutputBytes: sessionOutputLimit
        ) {
        case let .success(data):
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(.invalidOutput)
            }
            var sessions: [Session] = []
            for line in text.split(whereSeparator: \.isNewline) {
                let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
                let isManagedSocket = socketName == managedSocketName
                let expectedFieldCount = isManagedSocket ? 7 : 6
                let legacyFieldCount = isManagedSocket ? 4 : 3
                let identityOffset = socketName == managedSocketName ? 1 : 0
                guard fields.count == expectedFieldCount || fields.count == legacyFieldCount,
                      let clientCount = Int(fields[2]), clientCount >= 0 else {
                    return .failure(.invalidOutput)
                }
                let sessionCreated: Int64?
                let serverPID: Int32?
                let serverStartTime: Int64?
                if fields.count == expectedFieldCount {
                    let sessionCreatedIndex = 3 + identityOffset
                    let parsedSessionCreated = Int64(fields[sessionCreatedIndex])
                    let parsedServerPID = Int32(fields[sessionCreatedIndex + 1])
                    let parsedServerStartTime = Int64(fields[sessionCreatedIndex + 2])
                    if let parsedSessionCreated, let parsedServerPID, let parsedServerStartTime {
                        sessionCreated = parsedSessionCreated
                        serverPID = parsedServerPID
                        serverStartTime = parsedServerStartTime
                    } else {
                        sessionCreated = nil
                        serverPID = nil
                        serverStartTime = nil
                    }
                } else {
                    sessionCreated = nil
                    serverPID = nil
                    serverStartTime = nil
                }
                sessions.append(Session(target: String(fields[0]),
                                        name: String(fields[1]),
                                        clientCount: clientCount,
                                        socketName: socketName,
                                        referenceID: isManagedSocket
                                            ? UUID(uuidString: String(fields[3])) : nil,
                                        sessionCreated: sessionCreated,
                                        serverPID: serverPID,
                                        serverStartTime: serverStartTime))
                guard sessions.count <= maximumEnumeratedSessions else {
                    return .failure(.tooManySessions)
                }
            }
            return .success(sessions)
        case let .failure(.commandFailed(_, diagnostic))
                    where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                        || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
            return .success([])
        case let .failure(error):
            return .failure(error)
        }
    }

    /// Reads the managed reference marker for one existing session. Use off
    /// the main queue; the caller can then build an identity-checked command.
    public static func sessionReferenceID(
        target: String,
        socketName: String,
        executable: URL? = executableURL()
    ) -> Result<UUID?, TmuxCommandFailure> {
        guard let executable else { return .failure(.executableUnavailable) }
        switch TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["show-environment", "-t", target,
                                                       "MAKIDESK_SESSION_REF"],
            timeout: commandTimeout,
            maximumOutputBytes: diagnosticOutputLimit
        ) {
        case let .success(data):
            guard let value = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) else {
                return .failure(.invalidOutput)
            }
            guard value.hasPrefix("MAKIDESK_SESSION_REF=") else { return .success(nil) }
            return .success(UUID(uuidString: String(value.dropFirst("MAKIDESK_SESSION_REF=".count))))
        case let .failure(.commandFailed(_, diagnostic))
            where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
            return .failure(.sessionMissing)
        case let .failure(error):
            return .failure(error)
        }
    }

    /// Compatibility helper for callers that specifically need sessions with
    /// no clients. New workspace discovery should use `sessions` instead.
    public static func unattachedSessions(
        executable: URL? = executableURL()
    ) -> Result<[Session], TmuxCommandFailure> {
        switch sessions(executable: executable) {
        case let .success(sessions):
            return .success(sessions.filter { $0.clientCount == 0 })
        case let .failure(error):
            return .failure(error)
        }
    }

    /// Applies the preference to a session attached by this terminal. Retries
    /// are invalidated when a newer settings value is requested.
    public static func setStatusBarVisible(
        _ visible: Bool,
        sessionName: String,
        socketName: String? = nil,
        attempt: Int = 0,
        executable: URL? = executableURL(),
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)? = nil
    ) {
        statusLock.lock()
        let requestKey = statusRequestKey(sessionName, socketName: socketName)
        let generation = (statusGenerations[requestKey] ?? 0) &+ 1
        statusGenerations[requestKey] = generation
        statusLock.unlock()
        guard let executable else {
            publishStatusResult(.failure(.executableUnavailable),
                                requestKey: requestKey,
                                generation: generation,
                                completion: completion)
            return
        }
        statusQueue.async {
            applyStatusBar(visible, sessionName: sessionName, requestKey: requestKey,
                           executable: executable,
                           socketName: socketName,
                           attempt: attempt, generation: generation, completion: completion)
        }
    }

    /// Sets tmux's global default and applies it to every current session so
    /// existing session-local overrides cannot hide the user's preference.
    /// Call from any queue; commands and publication are serialized. Callers
    /// should pass the dedicated MakiDesk socket for the app-wide preference.
    public static func setGlobalStatusBarVisible(
        _ visible: Bool,
        socketName: String? = nil,
        attempt: Int = 0,
        executable: URL? = executableURL(),
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)? = nil
    ) {
        statusLock.lock()
        let requestKey = socketName ?? "default"
        let generation = (globalStatusGenerations[requestKey] ?? 0) &+ 1
        globalStatusGenerations[requestKey] = generation
        statusLock.unlock()
        guard let executable else {
            publishGlobalStatusResult(.failure(.executableUnavailable),
                                      socketName: socketName, generation: generation,
                                      completion: completion)
            return
        }
        statusQueue.async {
            applyGlobalStatusBar(visible, executable: executable, attempt: attempt,
                                 socketName: socketName, generation: generation,
                                 completion: completion)
        }
    }

    private static func applyGlobalStatusBar(
        _ visible: Bool,
        executable: URL,
        attempt: Int,
        socketName: String?,
        generation: UInt64,
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)?
    ) {
        guard globalStatusRequestIsCurrent(generation, socketName: socketName) else { return }
        let currentSessions: [Session]
        switch sessions(executable: executable, socketName: socketName) {
        case let .success(found):
            guard found.isEmpty == false else {
                publishGlobalStatusResult(.success(()), socketName: socketName,
                                          generation: generation, completion: completion)
                return
            }
            currentSessions = found
        case let .failure(error):
            retryGlobalStatusIfNeeded(error, visible: visible, executable: executable,
                                      socketName: socketName,
                                      attempt: attempt, generation: generation,
                                      completion: completion)
            return
        }

        let value = visible ? "on" : "off"
        let result = TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["set-option", "-g", "status", value],
            timeout: commandTimeout,
            maximumOutputBytes: diagnosticOutputLimit
        )
        if case let .failure(error) = result {
            retryGlobalStatusIfNeeded(error, visible: visible, executable: executable,
                                      socketName: socketName,
                                      attempt: attempt, generation: generation,
                                      completion: completion)
            return
        }

        guard globalStatusRequestIsCurrent(generation, socketName: socketName) else { return }
        var arguments: [String] = []
        for session in currentSessions {
            if arguments.isEmpty == false { arguments.append(";") }
            if socketName != nil {
                arguments.append(contentsOf: ["set-option", "-t", session.target,
                                              "destroy-unattached", "off", ";",
                                              "set-option", "-t", session.target,
                                              "history-limit", "\(managedHistoryLimit)", ";"])
            }
            arguments.append(contentsOf: ["set-option", "-t", session.target,
                                          "status", value])
        }
        let applyResult = TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + arguments,
            timeout: commandTimeout,
            maximumOutputBytes: diagnosticOutputLimit
        )
        switch applyResult {
        case .success:
            publishGlobalStatusResult(.success(()), socketName: socketName,
                                      generation: generation, completion: completion)
        case let .failure(error):
            retryGlobalStatusIfNeeded(error, visible: visible, executable: executable,
                                      socketName: socketName,
                                      attempt: attempt, generation: generation,
                                      completion: completion)
        }
    }

    private static func retryGlobalStatusIfNeeded(
        _ error: TmuxCommandFailure,
        visible: Bool,
        executable: URL,
        socketName: String?,
        attempt: Int,
        generation: UInt64,
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)?
    ) {
        if shouldRetry(error), attempt < maximumStatusRetries,
           globalStatusRequestIsCurrent(generation, socketName: socketName) {
            statusQueue.asyncAfter(deadline: .now() + 0.4) {
                applyGlobalStatusBar(visible, executable: executable,
                                     attempt: attempt + 1, socketName: socketName,
                                     generation: generation,
                                     completion: completion)
            }
        } else {
            publishGlobalStatusResult(.failure(error), socketName: socketName,
                                      generation: generation,
                                      completion: completion)
        }
    }

    private static func globalStatusRequestIsCurrent(_ generation: UInt64,
                                                     socketName: String?) -> Bool {
        statusLock.lock()
        defer { statusLock.unlock() }
        return globalStatusGenerations[socketName ?? "default"] == generation
    }

    private static func publishGlobalStatusResult(
        _ result: Result<Void, TmuxCommandFailure>,
        socketName: String?,
        generation: UInt64,
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)?
    ) {
        guard let completion else { return }
        DispatchQueue.main.async {
            guard globalStatusRequestIsCurrent(generation, socketName: socketName) else { return }
            completion(result)
        }
    }

    private static func statusRequestKey(_ target: String, socketName: String?) -> String {
        "\(socketName ?? "default")|\(target)"
    }

    private static func statusRequestIsCurrent(_ requestKey: String, generation: UInt64) -> Bool {
        statusLock.lock()
        defer { statusLock.unlock() }
        return statusGenerations[requestKey] == generation
    }

    private static func applyStatusBar(_ visible: Bool, sessionName: String,
                                       requestKey: String,
                                       executable: URL, socketName: String?,
                                       attempt: Int, generation: UInt64,
                                       completion: ((Result<Void, TmuxCommandFailure>) -> Void)?) {
        guard statusRequestIsCurrent(requestKey, generation: generation) else { return }
        let result = TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["set-option", "-t", sessionName,
                                                       "status", visible ? "on" : "off"],
            timeout: commandTimeout,
            maximumOutputBytes: diagnosticOutputLimit
        )
        switch result {
        case .success:
            publishStatusResult(.success(()), requestKey: requestKey,
                                generation: generation, completion: completion)
        case let .failure(.commandFailed(_, diagnostic))
            where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
            // The session may not exist yet when a new terminal surface starts.
            publishStatusResult(.success(()), requestKey: requestKey,
                                generation: generation, completion: completion)
        case let .failure(error):
            if shouldRetry(error), attempt < maximumStatusRetries,
               statusRequestIsCurrent(requestKey, generation: generation) {
                statusQueue.asyncAfter(deadline: .now() + 0.4) {
                    applyStatusBar(visible, sessionName: sessionName, requestKey: requestKey,
                                   executable: executable,
                                   socketName: socketName,
                                   attempt: attempt + 1, generation: generation,
                                   completion: completion)
                }
            } else {
                publishStatusResult(.failure(error), requestKey: requestKey,
                                    generation: generation, completion: completion)
            }
        }
    }

    private static func shouldRetry(_ failure: TmuxCommandFailure) -> Bool {
        switch failure {
        case .timedOut, .outputReadFailed, .commandFailed:
            return true
        case .executableUnavailable, .outputTooLarge, .couldNotStart,
             .invalidOutput, .tooManySessions, .sessionMissing, .sessionIdentityChanged:
            return false
        }
    }

    private static func publishStatusResult(
        _ result: Result<Void, TmuxCommandFailure>,
        requestKey: String,
        generation: UInt64,
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)?
    ) {
        guard let completion else { return }
        DispatchQueue.main.async {
            guard statusRequestIsCurrent(requestKey, generation: generation) else { return }
            completion(result)
        }
    }
    public struct ExistingPaneSession: Equatable, Sendable {
        public let paneID: PaneID
        public let workspaceID: UUID?
        public let socketName: String?
        public let referenceID: UUID?

        public init(paneID: PaneID,
                    workspaceID: UUID?,
                    socketName: String? = nil,
                    referenceID: UUID? = nil) {
            self.paneID = paneID
            self.workspaceID = workspaceID
            self.socketName = socketName
            self.referenceID = referenceID
        }
    }

    public static func name(for workspaceID: UUID) -> String {
        "makidesk-" + workspaceID.uuidString.prefix(8).lowercased()
    }

    /// Stable name for an individual pane, so every split can reconnect to its
    /// own tmux session after the Terminal UI process exits.
    public static func name(for paneID: PaneID) -> String {
        "makidesk-pane-" + paneID.description.lowercased()
    }

    /// The tmux binary, if this Mac has one. Homebrew's two prefixes come
    /// first so the helper finds it even when the login shell's PATH is odd.
    public static func executableURL(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        fixedPaths: [String] = defaultFixedPaths,
        fileManager: FileManager = .default
    ) -> URL? {
        for path in fixedPaths where fileManager.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        let path = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        for component in path.split(separator: ":") {
            let url = URL(fileURLWithPath: String(component)).appendingPathComponent("tmux")
            if fileManager.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    public static let defaultFixedPaths = [
        "/opt/homebrew/bin/tmux",
        "/usr/local/bin/tmux",
        "/usr/bin/tmux",
        "/bin/tmux",
    ]

    public static func command(sessionName: String,
                               executable: String? = nil,
                               shellCommand: String? = nil,
                               environment: [String: String] = [:],
                               socketName: String? = nil,
                               referenceID: UUID? = nil,
                               statusBarVisible: Bool? = nil) -> String {
        let cleaned = sessionName.filter {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_")
        }
        let safe = cleaned.isEmpty ? "makidesk" : cleaned
        let binary = executable ?? executableURL()?.path ?? "tmux"
        var launchEnvironment = environment
        let managedIdentity = socketName == managedSocketName ? (referenceID ?? UUID()) : nil
        if let managedIdentity {
            launchEnvironment["MAKIDESK_SESSION_REF"] = managedIdentity.uuidString
        }
        let environmentArguments = launchEnvironment.keys.sorted().map { key in
            let value = launchEnvironment[key] ?? ""
            return "-e \(key)=\(value)"
        }.joined(separator: " ")
        let environmentSuffix = environmentArguments.isEmpty ? "" : " \(environmentArguments)"
        let server = socketName.map { "-f /dev/null -L \(shellQuoted($0)) " } ?? ""
        let attach = "\(binary) \(server)new-session -A\(environmentSuffix) -s \(safe)"
        var managedOptions = ""
        if let managedIdentity {
            managedOptions = " \\; set-option -s exit-unattached off \\; set-option -g destroy-unattached off \\; set-option -g history-limit \(managedHistoryLimit) \\; set-option -t \(safe) @makidesk_session_ref \(managedIdentity.uuidString)"
        }
        if socketName == managedSocketName, let statusBarVisible {
            let value = statusBarVisible ? "on" : "off"
            managedOptions += " \\; set-option -g status \(value) \\; set-option -t \(safe) status \(value)"
        }
        guard let shellCommand,
              shellCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return attach + managedOptions
        }
        let quoted = "'" + shellCommand.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return "\(attach) \(quoted)\(managedOptions)"
    }

    public static func command(for paneID: PaneID,
                               shellCommand: String? = nil,
                               environment: [String: String] = [:],
                               executable: String? = nil,
                               socketName: String? = nil,
                               referenceID: UUID? = nil,
                               statusBarVisible: Bool? = nil) -> String {
        command(sessionName: name(for: paneID), executable: executable,
                shellCommand: shellCommand, environment: environment,
                socketName: socketName, referenceID: referenceID,
                statusBarVisible: statusBarVisible)
    }

    /// Builds an attach command for a session known to exist. Unlike
    /// `command(sessionName:)`, this never creates a replacement session.
    public static func attachCommand(target: String,
                                     executable: String? = nil,
                                     socketName: String? = nil,
                                     referenceID: UUID? = nil,
                                     sessionCreated: Int64? = nil,
                                     serverPID: Int32? = nil,
                                     serverStartTime: Int64? = nil) -> String {
        let binary = shellQuoted(executable ?? executableURL()?.path ?? "tmux")
        let server = socketName.map { "-f /dev/null -L \(shellQuoted($0)) " } ?? ""
        let session = shellQuoted(target)
        if let referenceID {
            let expected = shellQuoted("MAKIDESK_SESSION_REF=\(referenceID.uuidString)")
            let readReference = "\(binary) \(server)show-environment -t \(session) MAKIDESK_SESSION_REF 2>/dev/null"
            let attach = "\(binary) \(server)attach-session -t \(session)"
            let script = "if [ \"$(\(readReference))\" = \(expected) ]; then exec \(attach); else printf '%s\\n' 'This tmux session is missing or has changed; choose it again from the session list.' >&2; exit 1; fi"
            return shellScriptCommand(script)
        }
        if let sessionCreated, let serverPID, let serverStartTime,
           socketName == nil, target.hasPrefix("$"), target.count > 1,
           target.dropFirst().allSatisfy(\.isNumber) {
            let checks = [
                "#{==:#{session_id},\(target)}",
                "#{==:#{session_created},\(sessionCreated)}",
                "#{==:#{pid},\(serverPID)}",
                "#{==:#{start_time},\(serverStartTime)}"
            ]
            let condition = checks.dropFirst().reduce(checks[0]) {
                "#{&&:\($0),\($1)}"
            }
            let mismatch = "MakiDesk could not verify this tmux session. Select it again from the + menu."
            let mismatchCommand = "display-message -p \(shellQuoted(mismatch))"
            let checkedAttach = [
                binary,
                server + "if-shell -F -t \(session)",
                shellQuoted(condition),
                shellQuoted("attach-session -t \(target)"),
                shellQuoted(mismatchCommand)
            ].joined(separator: " ")
            return checkedAttach
        }
        return "\(binary) \(server)attach-session -t \(session)"
    }

    /// Ghostty wraps configured commands with `exec -l`; scripts therefore
    /// need an explicit shell, while direct tmux commands must not add `exec`.
    private static func shellScriptCommand(_ script: String) -> String {
        "/bin/sh -c \(shellQuoted(script))"
    }

    private static func shellQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func isAttachCommand(_ command: String) -> Bool {
        let parts = command.split(whereSeparator: \.isWhitespace)
        if parts.contains("new-session"), parts.contains("-A") { return sessionName(in: command) != nil }
        return parts.contains("attach-session") && attachedSessionName(in: command) != nil
    }

    public static func isSessionReselectionRequiredCommand(_ command: String) -> Bool {
        command.contains("MAKIDESK_SESSION_RESELECTION_REQUIRED")
    }

    /// Saved managed commands attach only. If the managed server or session
    /// disappeared, opening a workspace must not replay its original command.
    public static func restoreCommand(from command: String) -> String? {
        guard socketName(in: command) == managedSocketName,
              let target = sessionName(in: command),
              let referenceID = sessionReferenceID(in: command) else { return nil }
        return attachCommand(target: target, socketName: managedSocketName,
                             referenceID: referenceID)
    }

    private static func sessionReferenceID(in command: String) -> UUID? {
        guard let range = command.range(of: "MAKIDESK_SESSION_REF=") else { return nil }
        let value = command[range.upperBound...].prefix {
            $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-")
        }
        return UUID(uuidString: String(value))
    }

    /// Attach commands built with a session identity run inside `/bin/sh -c '…'`,
    /// so their tmux arguments are quoted once more. Unwrap that form so the same
    /// parsers read both the plain and the scripted commands.
    private static func unwrapShellScript(_ command: String) -> String {
        let prefix = "/bin/sh -c '"
        guard command.hasPrefix(prefix), command.hasSuffix("'") else { return command }
        let body = command.dropFirst(prefix.count).dropLast()
        return body.replacingOccurrences(of: "'\\''", with: "'")
    }

    public static func attachedSessionName(in command: String) -> String? {
        let command = unwrapShellScript(command)
        let parts = command.split(whereSeparator: \.isWhitespace)
        guard let flag = parts.firstIndex(of: "-t"), parts.indices.contains(flag + 1) else { return nil }
        return String(parts[flag + 1]).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
    }

    public static func target(in command: String) -> String? {
        sessionName(in: command) ?? attachedSessionName(in: command)
    }

    public static func reference(in command: String) -> Reference? {
        guard let target = target(in: command) else { return nil }
        return Reference(target: target,
                        socketName: socketName(in: command),
                        identity: sessionReferenceID(in: command))
    }

    public static func socketName(in command: String) -> String? {
        let command = unwrapShellScript(command)
        let parts = command.split(whereSeparator: \.isWhitespace)
        guard let flag = parts.firstIndex(of: "-L"), parts.indices.contains(flag + 1) else {
            return nil
        }
        return String(parts[flag + 1]).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
    }

    public static func sessionName(in command: String) -> String? {
        let command = unwrapShellScript(command)
        let parts = command.split(whereSeparator: \.isWhitespace)
        let candidate: String
        if let flag = parts.firstIndex(of: "-s"), parts.indices.contains(flag + 1) {
            candidate = String(parts[flag + 1])
        } else if socketName(in: command) == managedSocketName,
                  let target = attachedSessionName(in: command) {
            candidate = target
        } else {
            return nil
        }
        let name = candidate
        guard name.hasPrefix("makidesk-"),
              name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            return nil
        }
        return name
    }

    /// Ends a managed session after the user explicitly closes its pane.
    /// App termination and pane moves detach instead, so the session survives.
    public static func terminate(
        command: String,
        completion: ((Result<Void, TmuxCommandFailure>) -> Void)? = nil
    ) {
        guard let name = sessionName(in: command),
              let executable = executableURL() else {
            completion?(.failure(.executableUnavailable))
            return
        }
        let socketName = socketName(in: command)
        let expectedIdentity = sessionReferenceID(in: command)
        DispatchQueue.global(qos: .utility).async {
            let result: Result<Void, TmuxCommandFailure>
            if let expectedIdentity {
                result = terminateManagedSession(named: name,
                                                 identity: expectedIdentity,
                                                 executable: executable,
                                                 socketName: socketName)
            } else {
                result = terminateSession(named: name, executable: executable,
                                          socketName: socketName)
            }
            guard let completion else { return }
            DispatchQueue.main.async {
                switch result {
                case .success:
                    completion(.success(()))
                case let .failure(error):
                    completion(.failure(error))
                }
            }
        }
    }

    /// Evaluates the session marker and runs kill-session in one tmux server
    /// command, so a replacement session cannot appear between check and kill.
    private static func terminateManagedSession(named name: String,
                                                identity: UUID,
                                                executable: URL,
                                                socketName: String?) -> Result<Void, TmuxCommandFailure> {
        let changedMarker = "MAKIDESK_SESSION_IDENTITY_CHANGED"
        let result = TmuxProcessRunner.run(
                    executable: executable,
                    arguments: serverArguments(socketName) + [
                        "if-shell", "-F", "-t", "\(name):0.0",
                        "#{==:#{@makidesk_session_ref},\(identity.uuidString)}",
                        "kill-session -t \(name)",
                        "display-message -p \(changedMarker)"
                    ],
                    timeout: commandTimeout,
                    maximumOutputBytes: diagnosticOutputLimit
                )
        switch result {
        case let .success(data):
            guard let output = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) else {
                return .failure(.invalidOutput)
            }
            return output == changedMarker ? .failure(.sessionIdentityChanged) : .success(())
        case let .failure(.commandFailed(_, diagnostic))
            where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
            return .failure(.sessionMissing)
        case let .failure(error):
            return .failure(error)
        }
    }

    private static func terminateSession(named name: String,
                                         executable: URL,
                                         socketName: String?) -> Result<Void, TmuxCommandFailure> {
        let killResult = TmuxProcessRunner.run(executable: executable,
                                               arguments: serverArguments(socketName)
                                                + ["kill-session", "-t", name],
                                               timeout: commandTimeout,
                                               maximumOutputBytes: diagnosticOutputLimit)
        switch killResult {
        case .success:
            return .success(())
        case let .failure(.commandFailed(_, diagnostic))
            where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
            return .failure(.sessionMissing)
        case .failure(.timedOut):
            switch TmuxProcessRunner.run(executable: executable,
                                         arguments: serverArguments(socketName)
                                            + ["has-session", "-t", name],
                                         timeout: commandTimeout,
                                         maximumOutputBytes: diagnosticOutputLimit) {
            case .success:
                return .failure(.timedOut)
            case let .failure(.commandFailed(_, diagnostic))
                where TmuxProcessRunner.isNoServerDiagnostic(diagnostic)
                    || TmuxProcessRunner.isMissingSessionDiagnostic(diagnostic):
                return .success(())
            case let .failure(error):
                return .failure(error)
            }
        case let .failure(error):
            return .failure(error)
        }
    }

    /// Lists orphaned per-pane sessions so a crash before the layout's
    /// debounced write does not make a live tmux session unreachable. Call on
    /// a worker queue; launching or querying tmux may block.
    public static func existingPaneSessions(
        executable: URL? = executableURL(),
        socketName: String? = nil
    ) -> Result<[ExistingPaneSession], TmuxCommandFailure> {
        guard let executable else { return .failure(.executableUnavailable) }
        let deadline = ProcessInfo.processInfo.systemUptime + enumerationTimeout
        let listResult = TmuxProcessRunner.run(
            executable: executable,
            arguments: serverArguments(socketName) + ["list-sessions", "-F", "#{session_name}"],
            timeout: enumerationTimeout,
            maximumOutputBytes: sessionOutputLimit
        )
        let names: String
        switch listResult {
        case let .success(data):
            guard let decoded = String(data: data, encoding: .utf8) else {
                return .failure(.invalidOutput)
            }
            names = decoded
        case let .failure(.commandFailed(_, diagnostic))
            where TmuxProcessRunner.isNoServerDiagnostic(diagnostic):
            return .success([])
        case let .failure(error):
            return .failure(error)
        }

        var paneIDs: [PaneID] = []
        for rawName in names.split(whereSeparator: \.isNewline) {
            let name = String(rawName)
            let prefix = "makidesk-pane-"
            guard name.hasPrefix(prefix),
                  let id = UUID(uuidString: String(name.dropFirst(prefix.count))) else {
                continue
            }
            paneIDs.append(PaneID(raw: id))
            guard paneIDs.count <= maximumEnumeratedSessions else {
                return .failure(.tooManySessions)
            }
        }

        var sessions: [ExistingPaneSession] = []
        for paneID in paneIDs {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            guard remaining > 0 else { return .failure(.timedOut) }
            switch sessionMetadata(for: paneID, executable: executable, socketName: socketName,
                                   timeout: min(commandTimeout, remaining / 2)) {
            case let .success(metadata):
                sessions.append(ExistingPaneSession(paneID: paneID,
                                                    workspaceID: metadata.workspaceID,
                                                    socketName: socketName,
                                                    referenceID: metadata.referenceID))
            case .failure(.commandFailed):
                sessions.append(ExistingPaneSession(paneID: paneID, workspaceID: nil,
                                                    socketName: socketName))
            case let .failure(error):
                return .failure(error)
            }
        }
        return .success(sessions)
    }

    private struct SessionMetadata {
        var workspaceID: UUID?
        var referenceID: UUID?
    }

    private static func sessionMetadata(
        for paneID: PaneID,
        executable: URL,
        socketName: String?,
        timeout: TimeInterval
    ) -> Result<SessionMetadata, TmuxCommandFailure> {
        func environmentValue(_ key: String) -> Result<String?, TmuxCommandFailure> {
            switch TmuxProcessRunner.run(
                executable: executable,
                arguments: serverArguments(socketName) + ["show-environment", "-t",
                    name(for: paneID), key],
                timeout: timeout,
                maximumOutputBytes: diagnosticOutputLimit
            ) {
            case let .success(data):
                guard let value = String(data: data, encoding: .utf8) else {
                    return .failure(.invalidOutput)
                }
                guard let raw = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    .split(separator: "=", maxSplits: 1).last else {
                    return .success(nil)
                }
                return .success(String(raw))
            case .failure(.commandFailed):
                return .success(nil)
            case let .failure(error):
                return .failure(error)
            }
        }

        let workspaceValue = environmentValue("MAKIDESK_WORKSPACE_ID")
        let referenceValue = environmentValue("MAKIDESK_SESSION_REF")
        guard case let .success(workspaceRaw) = workspaceValue else {
            if case let .failure(error) = workspaceValue { return .failure(error) }
            return .failure(.invalidOutput)
        }
        guard case let .success(referenceRaw) = referenceValue else {
            if case let .failure(error) = referenceValue { return .failure(error) }
            return .failure(.invalidOutput)
        }
        return .success(SessionMetadata(
            workspaceID: workspaceRaw.flatMap(UUID.init(uuidString:)),
            referenceID: referenceRaw.flatMap(UUID.init(uuidString:))
        ))
    }

    private static func serverArguments(_ socketName: String?) -> [String] {
        socketName.map { ["-f", "/dev/null", "-L", $0] } ?? []
    }
}
