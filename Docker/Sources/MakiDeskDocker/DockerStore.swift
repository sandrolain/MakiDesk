import AppKit
import Foundation
import MakiDockerCore
import MakiShared
import Observation

enum DockerSection: String, CaseIterable, Identifiable {
    case containers
    case images
    case volumes
    case networks
    case cleanup

    var id: String { rawValue }

    var title: String {
        switch self {
        case .containers: return "Containers"
        case .images: return "Images"
        case .volumes: return "Volumes"
        case .networks: return "Networks"
        case .cleanup: return "Cleanup"
        }
    }

    var icon: String {
        switch self {
        case .containers: return "shippingbox"
        case .images: return "square.stack.3d.up"
        case .volumes: return "externaldrive"
        case .networks: return "network"
        case .cleanup: return "trash"
        }
    }
}

enum DockerConnectionState: Equatable {
    case locating
    case ready(version: String)
    case failed(String)

    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    var version: String? {
        if case let .ready(version) = self { return version }
        return nil
    }

    var failure: String? {
        if case let .failed(message) = self { return message }
        return nil
    }
}

enum DockerConfirm {
    @MainActor
    static func ask(title: String,
                    message: String,
                    confirm: String,
                    destructive: Bool = true) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = destructive ? .warning : .informational
        alert.messageText = title
        alert.informativeText = message
        // Same rule as the app's own dialogs: the confirm button is the default,
        // except for destructive actions, where Cancel is the default.
        if destructive {
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: confirm)
            if #available(macOS 11.0, *) {
                alert.buttons.last?.hasDestructiveAction = true
            }
            return alert.runModal() == .alertSecondButtonReturn
        }
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

@MainActor
@Observable
final class DockerStore {
    // MARK: - State

    var section: DockerSection = .containers {
        didSet { updateContainerStatsLoop() }
    }
    var containers: [DockerContainer] = []
    var containerStats: [String: DockerContainerStats] = [:]
    var groups: [DockerContainerGroup] = []
    var images: [DockerImage] = []
    var volumes: [DockerVolume] = []
    var networks: [DockerNetwork] = []
    var diskUsage: DockerDiskUsage = .empty
    var contexts: [DockerContext] = []
    var connection: DockerConnectionState = .locating
    var isRefreshing = false
    var isActionRunning = false
    var actionLabel = ""
    var lastError: String?
    var actionError: String?
    var actionMessage: String?
    var lastUpdated: Date?
    var containerSearch = ""
    var imageSearch = ""
    var volumeSearch = ""
    var networkSearch = ""
    var showStopped = true
    var containerStateFilter: DockerContainerStateFilter = .defaultVisibility
    var containerHealthFilter: DockerContainerHealthFilter = .all
    var containerSourceFilter: DockerContainerSourceFilter = .all
    var imageFilter: DockerImageFilter = .all
    var volumeFilter: DockerVolumeFilter = .all
    var networkFilter: DockerNetworkFilter = .all
    var autoRefresh = true {
        didSet { updateRefreshLoop() }
    }
    var selectedContainerID: String?
    /// Multi-selection shown in the list. It lives here, not in the view, so a
    /// refresh can move it to a recreated container.
    var selectedContainerIDs: Set<String> = []
    var selectedImageID: String?
    var selectedVolumeID: String?
    var selectedNetworkID: String?
    var expandedGroups: Set<String> = []
    /// Group IDs already seen by a refresh. A group seen for the first time
    /// is expanded once; after that the user's open/close choice is kept.
    var knownGroupIDs: Set<String> = []
    var settings = DockerSettingsDocument.defaults
    var theme = DockerUITheme()
    var isSettingsPresented = false
    var dockerPath: URL?
    var currentContext: String?

    var attentionItems: [DockerAttentionItem] {
        DockerAttention.items(for: containers)
    }
    var inventoryIsStale: Bool { lastError != nil && lastUpdated != nil }

    @ObservationIgnored var cli: DockerCLI?
    @ObservationIgnored var reader: DockerReader?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var containerStatsTask: Task<Void, Never>?
    @ObservationIgnored private var containerStatsGeneration = 0
    @ObservationIgnored var generation = 0
    /// Bumped by every `connect()`. A slower, older connection must not
    /// overwrite the CLI, contexts or state of a newer one.
    @ObservationIgnored private var connectGeneration = 0
    /// The running action, kept so the user can cancel it and quitting stops it.
    @ObservationIgnored var actionTask: Task<Void, Never>?
    @ObservationIgnored var refreshRequests = DockerRefreshCoalescer()
    private(set) var windowVisible = false
    @ObservationIgnored private var appActive = true
    @ObservationIgnored weak var server: DockerIPCServer?

    // MARK: - Lifecycle

    func start() {
        settings = DockerSettingsStore.load()
        showStopped = settings.showStoppedContainers
        theme = DockerUITheme(document: DockerThemeStore.load())
        Task { await connect() }
    }

    /// A cancelled command is a result the user asked for, not an error alert.
    func reportActionError(_ error: Error) {
        if let cli = error as? DockerCLIError, cli == .cancelled {
            actionMessage = "\(actionLabel) cancelled"
        } else {
            actionError = error.localizedDescription
        }
    }

    /// Cancels the running action. The CLI runner terminates the docker process.
    func cancelAction() {
        actionTask?.cancel()
    }

    func stop() {
        actionTask?.cancel()
        refreshTask?.cancel()
        refreshTask = nil
        containerStatsGeneration += 1
        containerStatsTask?.cancel()
        containerStatsTask = nil
        containerStats = [:]
    }

    func setWindowVisible(_ visible: Bool) {
        windowVisible = visible
        updateRefreshLoop()
        updateContainerStatsLoop()
    }

    func setAppActive(_ active: Bool) {
        appActive = active
        updateRefreshLoop()
        updateContainerStatsLoop()
    }

    func reloadTheme() {
        theme = DockerUITheme(document: DockerThemeStore.load())
    }

    // MARK: - Connection

    private func connect() async {
        connectGeneration += 1
        let token = connectGeneration
        connection = .locating
        updateContainerStatsLoop()
        lastError = nil

        let executable: URL?
        if let path = settings.dockerPath,
           FileManager.default.isExecutableFile(atPath: path) {
            executable = URL(fileURLWithPath: path)
        } else {
            executable = await DockerExecutableLocator.locate()
        }
        guard token == connectGeneration else { return }

        guard let executable else {
            dockerPath = nil
            cli = nil
            reader = nil
            connection = .failed("The docker command was not found. Install Docker Desktop, OrbStack or colima, or choose the binary in Settings.")
            return
        }

        dockerPath = executable
        settings.dockerPath = executable.path
        let cli = DockerCLI(executableURL: executable, context: settings.contextName)
        self.cli = cli
        let reader = DockerReader(cli: cli)
        self.reader = reader

        let loadedContexts = (try? await reader.contexts()) ?? []
        guard token == connectGeneration else { return }
        contexts = loadedContexts
        currentContext = settings.contextName
            ?? contexts.first(where: \.isCurrent)?.name

        do {
            let version = try await reader.daemonVersion()
            guard token == connectGeneration else { return }
            connection = .ready(version: version)
            updateRefreshLoop()
            updateContainerStatsLoop()
            await refreshAll()
        } catch {
            guard token == connectGeneration else { return }
            connection = .failed(error.localizedDescription)
            updateRefreshLoop()
        }
    }

    func reconnect() {
        Task { await connect() }
    }

    func selectContext(_ name: String?) {
        settings.contextName = name
        _ = DockerSettingsStore.save(settings)
        currentContext = name ?? contexts.first(where: \.isCurrent)?.name
        Task { await connect() }
    }

    func updateDockerPath(_ path: String?) {
        settings.dockerPath = path
        _ = DockerSettingsStore.save(settings)
        Task { await connect() }
    }

    func saveSettings() {
        settings = settings.normalized()
        showStopped = settings.showStoppedContainers
        _ = DockerSettingsStore.save(settings)
        updateRefreshLoop()
        updateContainerStatsLoop()
    }

    func updateRefreshLoop() {
        let shouldRun = windowVisible && appActive && autoRefresh && connection.isReady
        guard shouldRun else {
            refreshTask?.cancel()
            refreshTask = nil
            return
        }
        guard refreshTask == nil else { return }
        let interval = max(2, settings.refreshInterval)
        refreshTask = Task { [weak self] in
            while Task.isCancelled == false {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { break }
                guard let self else { return }
                // A timer tick can land while a previous inventory is still
                // reading. Keep one pending pass so changes made during that
                // read are visible on the next cycle, just like a manual
                // refresh request.
                await self.refreshAll(queueIfBusy: true)
            }
        }
    }

    private func updateContainerStatsLoop() {
        let shouldRun = windowVisible && appActive && section == .containers
            && connection.isReady
        guard shouldRun else {
            containerStatsGeneration += 1
            containerStatsTask?.cancel()
            containerStatsTask = nil
            containerStats = [:]
            return
        }
        guard containerStatsTask == nil else { return }
        containerStatsGeneration += 1
        let generation = containerStatsGeneration
        let interval = max(1, settings.statsInterval)
        containerStatsTask = Task { [weak self] in
            while Task.isCancelled == false {
                guard let self else { return }
                do {
                    let latest = try await self.reader?.stats() ?? [:]
                    guard Task.isCancelled == false,
                          generation == self.containerStatsGeneration else { return }
                    self.containerStats = latest
                } catch {
                    guard Task.isCancelled == false,
                          generation == self.containerStatsGeneration else { return }
                    self.containerStats = [:]
                }
                let nanos = UInt64(interval * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func stats(for container: DockerContainer) -> DockerContainerStats? {
        containerStats[container.name]
    }
}
