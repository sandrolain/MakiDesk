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

    @ObservationIgnored private var cli: DockerCLI?
    @ObservationIgnored private var reader: DockerReader?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var containerStatsTask: Task<Void, Never>?
    @ObservationIgnored private var containerStatsGeneration = 0
    @ObservationIgnored private var generation = 0
    /// Bumped by every `connect()`. A slower, older connection must not
    /// overwrite the CLI, contexts or state of a newer one.
    @ObservationIgnored private var connectGeneration = 0
    /// The running action, kept so the user can cancel it and quitting stops it.
    @ObservationIgnored private var actionTask: Task<Void, Never>?
    @ObservationIgnored private var refreshRequests = DockerRefreshCoalescer()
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
    private func reportActionError(_ error: Error) {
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

    private func updateRefreshLoop() {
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

    // MARK: - Reading

    func refreshNow() {
        Task { await refreshAll(queueIfBusy: true) }
    }

    func refreshAll(queueIfBusy: Bool = false) async {
        guard let reader else { return }
        guard isRefreshing == false else {
            if queueIfBusy { refreshRequests.request() }
            return
        }
        generation += 1
        let currentGeneration = generation
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshRequests.takePendingRequest() {
                Task { @MainActor [weak self] in
                    await self?.refreshAll(queueIfBusy: true)
                }
            }
        }

        var firstError: String?
        var refreshedImages: [DockerImage]?
        var refreshedVolumes: [DockerVolume]?
        var refreshedNetworks: [DockerNetwork]?

        do {
            let list = try await reader.containers()
            guard currentGeneration == generation else { return }
            let previous = containers
            containers = list
            groups = DockerGrouping.groups(list)
            let newGroupIDs = Set(groups.map(\.id)).subtracting(knownGroupIDs)
            expandedGroups.formUnion(newGroupIDs)
            knownGroupIDs.formUnion(newGroupIDs)
            reconcileContainerSelection(previous: previous)
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if let firstError, containers.isEmpty, isConnectionFailure(firstError) {
            // One daemon failure would make the next four commands wait for
            // their own timeout. Stop here and show the actionable banner.
            lastError = firstError
            connection = .failed(firstError)
            updateRefreshLoop()
            return
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.images()
            guard currentGeneration == generation else { return }
            refreshedImages = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.volumes()
            guard currentGeneration == generation else { return }
            refreshedVolumes = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.networks()
            guard currentGeneration == generation else { return }
            refreshedNetworks = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let disk = try await reader.diskUsage()
            guard currentGeneration == generation else { return }
            diskUsage = disk
            if let listedImages = refreshedImages {
                refreshedImages = DockerJSON.mergingDiskUsage(listedImages, with: disk)
            }
            if let listedVolumes = refreshedVolumes {
                refreshedVolumes = DockerJSON.mergingDiskUsage(listedVolumes, with: disk)
            }
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        guard currentGeneration == generation else { return }
        if let refreshedImages {
            images = refreshedImages
        }
        if let refreshedVolumes {
            volumes = refreshedVolumes
        }
        if let refreshedNetworks {
            networks = refreshedNetworks
        }
        if let firstError {
            lastError = firstError
            if containers.isEmpty && images.isEmpty && volumes.isEmpty && networks.isEmpty {
                connection = .failed(firstError)
            }
        } else {
            lastUpdated = Date()
            lastError = nil
            if case let .ready(version) = connection {
                connection = .ready(version: version)
            } else {
                connection = .ready(version: "")
            }
        }
        reconcileImageSelection()
        reconcileVolumeSelection()
        reconcileNetworkSelection()
        updateRefreshLoop()
    }

    private func isConnectionFailure(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("cannot connect")
            || text.contains("failed to connect")
            || text.contains("is the docker daemon running")
            || text.contains("connection refused")
            || text.contains("dial unix")
            || text.contains("no such file or directory")
    }

    /// Follows a recreated container to its new ID (same name) and drops
    /// selections whose container is gone.
    private func reconcileContainerSelection(previous: [DockerContainer]) {
        selectedContainerIDs = DockerContainerSelection.resolve(
            selectedContainerIDs, previous: previous, current: containers
        )
        if let selectedContainerID {
            self.selectedContainerID = DockerContainerSelection.resolve(
                selectedContainerID, previous: previous, current: containers
            )
        }
    }

    private func reconcileImageSelection() {
        guard let selectedImageID else { return }
        if images.contains(where: { $0.id == selectedImageID }) == false {
            self.selectedImageID = nil
        }
    }

    private func reconcileVolumeSelection() {
        guard let selectedVolumeID else { return }
        if volumes.contains(where: { $0.id == selectedVolumeID }) == false {
            self.selectedVolumeID = nil
        }
    }

    private func reconcileNetworkSelection() {
        guard let selectedNetworkID else { return }
        if networks.contains(where: { $0.id == selectedNetworkID }) == false {
            self.selectedNetworkID = nil
        }
    }

    /// A Compose group is expanded the first time it is discovered; after that
    /// the user's choice is kept, so a group the user closed stays closed.
    func isGroupCollapsed(_ id: String) -> Bool {
        expandedGroups.contains(id) == false
    }

    func toggleGroup(_ id: String) {
        if expandedGroups.contains(id) {
            expandedGroups.remove(id)
        } else {
            expandedGroups.insert(id)
        }
    }

    // MARK: - Filtering

    private var containerQuery: String { normalizedQuery(containerSearch) }
    private var imageQuery: String { normalizedQuery(imageSearch) }
    private var volumeQuery: String { normalizedQuery(volumeSearch) }
    private var networkQuery: String { normalizedQuery(networkSearch) }

    var isSearchingContainers: Bool { containerQuery.isEmpty == false }

    private func normalizedQuery(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var filteredGroups: [DockerContainerGroup] {
        groups.compactMap { group in
            let members = group.containers.filter { container in
                containerStateFilter.includes(container, showStopped: showStopped)
                    && containerHealthFilter.includes(container.health)
                    && containerSourceFilter.includes(container)
                    && (containerQuery.isEmpty || container.matches.contains(containerQuery))
            }
            guard members.isEmpty == false else { return nil }
            return DockerContainerGroup(id: group.id,
                                        name: group.name,
                                        compose: group.compose,
                                        containers: members)
        }
    }

    var filteredImages: [DockerImage] {
        images.filter { image in
            imageFilter.includes(image)
                && (imageQuery.isEmpty || image.matches.contains(imageQuery))
        }
    }

    var filteredVolumes: [DockerVolume] {
        volumes.filter { volume in
            volumeFilter.includes(volume)
                && (volumeQuery.isEmpty || volume.matches.contains(volumeQuery))
        }
    }

    var filteredNetworks: [DockerNetwork] {
        networks.filter { network in
            networkFilter.includes(network)
                && (networkQuery.isEmpty || network.matches.contains(networkQuery))
        }
    }

    var selectedContainer: DockerContainer? {
        guard let selectedContainerID else { return nil }
        return containers.first(where: { $0.id == selectedContainerID })
    }

    var selectedImage: DockerImage? {
        guard let selectedImageID else { return nil }
        return images.first(where: { $0.id == selectedImageID })
    }

    var selectedVolume: DockerVolume? {
        guard let selectedVolumeID else { return nil }
        return volumes.first(where: { $0.name == selectedVolumeID })
    }

    var selectedNetwork: DockerNetwork? {
        guard let selectedNetworkID else { return nil }
        return networks.first(where: { $0.id == selectedNetworkID })
    }

    var prunePlan: DockerPrunePlan {
        DockerPrunePlan(containers: containers, images: images,
                        volumes: volumes, networks: networks,
                        diskUsage: diskUsage)
    }

    // MARK: - Actions

    func perform(_ action: DockerContainerAction, on container: DockerContainer) {
        guard let reader, isActionRunning == false else { return }
        let name = container.name
        let requiresConfirmation = action == .remove
            || (action == .kill && settings.confirmDestructiveActions)
        if action.isDestructive, requiresConfirmation {
            let message = action == .remove
                ? "Delete \(name)? If it is running it will be stopped first. This cannot be undone."
                : "Kill \(name)? The process is terminated without a graceful shutdown."
            guard DockerConfirm.ask(title: "\(action.title) \(name)?",
                                    message: message,
                                    confirm: action.title) else { return }
        }
        isActionRunning = true
        actionLabel = "\(action.title) \(name)"
        actionMessage = nil
        actionError = nil

        actionTask = Task {
            do {
                for arguments in action.arguments(containerID: container.id) {
                    _ = try await reader.cli.runChecked(arguments,
                                                        timeout: action == .remove ? 90 : 45)
                }
                actionMessage = "\(action.title) completed for \(name)"
            } catch {
                reportActionError(error)
            }
            isActionRunning = false
            actionTask = nil
            await refreshAll(queueIfBusy: true)
        }
    }

    func performBulk(_ action: DockerContainerAction, ids: Set<String>) {
        guard let reader, isActionRunning == false else { return }
        let selected = containers.filter { container in
            guard ids.contains(container.id) else { return false }
            switch action {
            case .start: return container.isStopped
            case .stop: return container.isRunning || container.isPaused
            case .remove: return true
            case .restart, .pause, .unpause, .kill: return false
            }
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        guard selected.isEmpty == false else { return }
        if action == .remove {
            let names = selected.map(\.name).sorted().joined(separator: ", ")
            guard DockerConfirm.ask(title: "Delete \(selected.count) containers?",
                                    message: "Running containers will be stopped first, then all selected containers will be removed: \(names). This cannot be undone.",
                                    confirm: "Delete containers") else { return }
        }
        isActionRunning = true
        actionLabel = "\(action.title) \(selected.count) containers"
        actionMessage = nil
        actionError = nil
        actionTask = Task {
            do {
                for container in selected {
                    for arguments in action.arguments(containerID: container.id) {
                        _ = try await reader.cli.runChecked(arguments,
                                                            timeout: action == .remove ? 90 : 45)
                    }
                }
                actionMessage = "\(action.title) completed for \(selected.count) containers"
            } catch {
                reportActionError(error)
            }
            isActionRunning = false
            actionTask = nil
            await refreshAll(queueIfBusy: true)
        }
    }

    func performCompose(_ action: DockerComposeAction, on group: DockerContainerGroup) {
        guard let reader, let compose = group.compose, isActionRunning == false else { return }
        if action == .stop {
            let containerIDs = containers
                .filter { $0.compose?.groupKey == compose.groupKey }
                .filter { $0.isRunning || $0.state == .paused }
                .map(\.id)
                .sorted()
            guard containerIDs.isEmpty == false else {
                actionMessage = "No running containers in \(group.name)"
                actionError = nil
                return
            }
            isActionRunning = true
            actionLabel = "Stop project \(group.name)"
            actionMessage = nil
            actionError = nil
            actionTask = Task {
                do {
                    _ = try await reader.cli.runChecked(
                        ["stop", "--time", "10"] + containerIDs,
                        timeout: 120
                    )
                    actionMessage = "Stopped \(containerIDs.count) containers in \(group.name)"
                } catch {
                    reportActionError(error)
                }
                isActionRunning = false
                actionTask = nil
                await refreshAll(queueIfBusy: true)
            }
            return
        }
        guard compose.canRunCompose else {
            actionError = "The Compose file or working directory is no longer available for \(group.name)."
            return
        }
        if action.isDestructive {
            let message = action == .downVolumes
                ? "Stop and remove \(group.name), its networks and the named volumes declared by Compose. This cannot be undone."
                : "Stop and remove the containers and networks of \(group.name). Volumes are kept."
            guard DockerConfirm.ask(title: "\(action.title)?",
                                    message: message,
                                    confirm: action.title) else { return }
        }
        isActionRunning = true
        actionLabel = "\(action.title) \(group.name)"
        actionMessage = nil
        actionError = nil

        actionTask = Task {
            do {
                let services = group.containers.compactMap { $0.compose?.service }
                _ = try await reader.cli.runChecked(
                    action.arguments(compose: compose, services: services),
                                                    timeout: 120)
                actionMessage = "\(action.title) completed for \(group.name)"
            } catch {
                reportActionError(error)
            }
            isActionRunning = false
            actionTask = nil
            await refreshAll(queueIfBusy: true)
        }
    }

    /// Runs a prune scope. `.basic` and `.all` are the aggregate shortcuts;
    /// the category cards pass a resource mode with `all` selecting the
    /// broader scope. Every scope asks for confirmation before running.
    func prune(_ mode: DockerPruneMode, all: Bool = false) {
        guard let reader, isActionRunning == false else { return }
        let isEverything = mode == .all || all
        let title: String
        switch mode {
        case .basic, .all: title = mode.title
        default: title = "\(mode.actionTitle(all: all)) \(mode.resourceTitle)"
        }
        let message = mode.explanation(all: all)
            + "\n\nWill remove (estimate):\n" + prunePlan.summary(for: mode, all: all)
            + "\n\nEstimated reclaimable space: \(prunePlan.estimatedSize(for: mode, all: all)). "
            + "Docker has no dry-run, so the amount actually reclaimed can differ."
        guard DockerConfirm.ask(title: "\(title)?",
                                message: message,
                                confirm: isEverything ? "Prune all" : "Prune") else { return }

        isActionRunning = true
        actionLabel = title
        actionMessage = nil
        actionError = nil
        actionTask = Task {
            do {
                let result = try await reader.cli.run(mode.arguments(all: all),
                                                      timeout: mode.timeout)
                if result.exitCode != 0 {
                    throw DockerCLIError.nonZero(result.exitCode, result.stderr)
                }
                let reclaimed = DockerPruneOutput.reclaimedSummary(result.stdout)
                actionMessage = reclaimed.map { "\(title): \($0)" } ?? "\(title) completed"
            } catch {
                reportActionError(error)
            }
            isActionRunning = false
            actionTask = nil
            await refreshAll(queueIfBusy: true)
        }
    }


    func openTerminal(for container: DockerContainer) {
        guard let server, server.hasClient else {
            if DockerConfirm.ask(
                title: "MakiDesk is not running",
                message: "The container terminal is provided by MakiDesk. Open MakiDesk, then try again.",
                confirm: "Copy command",
                destructive: false
            ) {
                copyToPasteboard("docker exec -it \(container.id) \(settings.defaultShell)")
            }
            return
        }
        if server.sendOpenExec(containerID: container.id,
                               shell: settings.defaultShell,
                               title: "Docker: \(container.name)") == false {
            actionError = "Could not reach MakiDesk to open the terminal."
        }
    }

    func removeImage(_ image: DockerImage) {
        guard isActionRunning == false else { return }
        guard DockerConfirm.ask(
            title: "Remove \(image.primaryTag)?",
            message: "The image \(image.shortID) is removed. If a container still uses it, Docker will refuse.",
            confirm: "Remove image"
        ) else { return }
        runSimple(["image", "rm", image.id], label: "Remove \(image.primaryTag)")
    }

    func pullImage() {
        guard isActionRunning == false else { return }
        guard let reference = promptForText(title: "Pull image",
                                            message: "Enter an image reference, such as nginx:latest.",
                                            placeholder: "registry/repository:tag") else { return }
        runSimple(DockerCommands.imagePull(reference), label: "Pull \(reference)", timeout: 600)
    }

    func buildImage() {
        guard isActionRunning == false else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose build context"
        panel.message = "Select a folder containing a Dockerfile."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let context = panel.url?.path,
              let tag = promptForText(title: "Build image",
                                      message: "Enter the image name and tag.",
                                      placeholder: "my-app:latest") else { return }
        runSimple(DockerCommands.imageBuild(tag: tag, context: context),
                  label: "Build \(tag)", timeout: 1_800)
    }

    func tagImage(_ image: DockerImage) {
        guard isActionRunning == false else { return }
        guard let tag = promptForText(title: "Tag image",
                                      message: "Enter the new repository and tag.",
                                      placeholder: "repository:tag") else { return }
        runSimple(DockerCommands.imageTag(image.id, as: tag),
                  label: "Tag \(image.primaryTag) as \(tag)")
    }

    func pushImage(_ image: DockerImage) {
        guard isActionRunning == false else { return }
        guard image.isDangling == false else {
            actionError = "Tag this image before pushing it to a registry."
            return
        }
        let reference = image.primaryTag
        guard DockerConfirm.ask(title: "Push \(reference)?",
                                message: "Docker will use the credentials configured for the selected Docker context.",
                                confirm: "Push", destructive: false) else { return }
        runSimple(DockerCommands.imagePush(reference), label: "Push \(reference)", timeout: 1_800)
    }

    func saveImage(_ image: DockerImage) {
        guard isActionRunning == false else { return }
        let panel = NSSavePanel()
        panel.title = "Save image archive"
        panel.nameFieldStringValue = "\(image.primaryTag.replacingOccurrences(of: ":", with: "-")).tar"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        runSimple(DockerCommands.imageSave(id: image.id, to: url.path),
                  label: "Save \(image.primaryTag)", timeout: 600)
    }

    func createVolume() {
        guard isActionRunning == false else { return }
        guard let name = promptForText(title: "Create volume",
                                       message: "Choose a name for the new volume.",
                                       placeholder: "volume-name") else { return }
        runSimple(DockerCommands.volumeCreate(name), label: "Create volume \(name)")
    }

    func createNetwork() {
        guard isActionRunning == false else { return }
        guard let name = promptForText(title: "Create network",
                                       message: "Choose a name for the new bridge network.",
                                       placeholder: "network-name") else { return }
        runSimple(DockerCommands.networkCreate(name), label: "Create network \(name)")
    }

    func connectContainer(to network: DockerNetwork) {
        guard isActionRunning == false else { return }
        guard let container = promptForText(title: "Connect container",
                                            message: "Enter a container name or ID to connect to \(network.name).",
                                            placeholder: "container name or ID") else { return }
        runSimple(DockerCommands.networkConnect(network.id, container: container),
                  label: "Connect \(container) to \(network.name)")
    }

    func disconnectContainer(_ container: DockerNetworkContainer, from network: DockerNetwork) {
        guard isActionRunning == false else { return }
        guard DockerConfirm.ask(title: "Disconnect \(container.name)?",
                                message: "The container will lose network access through \(network.name).",
                                confirm: "Disconnect") else { return }
        runSimple(DockerCommands.networkDisconnect(network.id, container: container.id),
                  label: "Disconnect \(container.name) from \(network.name)")
    }

    func copyFileToContainer(_ container: DockerContainer) {
        guard isActionRunning == false else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose file to copy"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let source = panel.url?.path,
              let destination = promptForText(title: "Copy into container",
                                              message: "Enter the destination path inside \(container.name).",
                                              placeholder: "/path/in/container") else { return }
        runSimple(DockerCommands.copyFile(from: source,
                                          to: "\(container.id):\(destination)"),
                  label: "Copy file to \(container.name)", timeout: 300)
    }

    func copyFileFromContainer(_ container: DockerContainer) {
        guard isActionRunning == false else { return }
        guard let source = promptForText(title: "Copy from container",
                                         message: "Enter a file or directory path inside \(container.name).",
                                         placeholder: "/path/in/container") else { return }
        let panel = NSSavePanel()
        panel.title = "Save copied file"
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = URL(fileURLWithPath: source).lastPathComponent
        guard panel.runModal() == .OK, let destination = panel.url?.path else { return }
        runSimple(DockerCommands.copyFile(from: "\(container.id):\(source)",
                                          to: destination),
                  label: "Copy file from \(container.name)", timeout: 300)
    }

    func copyRunCommand(for container: DockerContainer) {
        Task {
            guard let summary = await inspect(container) else {
                actionError = "Could not read the container configuration."
                return
            }
            let hasEnvironment = summary.environment.isEmpty == false
            if hasEnvironment,
               DockerConfirm.ask(title: "Copy command with environment values?",
                                 message: "The command will contain environment variables, which may include secrets, in your clipboard.",
                                 confirm: "Copy command") == false { return }
            copyToPasteboard(DockerRunCommand.make(container: container, inspect: summary))
        }
    }

    func removeVolume(_ volume: DockerVolume) {
        guard isActionRunning == false else { return }
        guard volume.isUsed == false else {
            actionError = "This volume is used by a container and cannot be removed."
            return
        }
        guard DockerConfirm.ask(
            title: "Remove volume \(volume.name)?",
            message: "The volume and its data are removed. This cannot be undone.",
            confirm: "Remove volume"
        ) else { return }
        runSimple(["volume", "rm", volume.name], label: "Remove \(volume.name)")
    }

    func removeNetwork(_ network: DockerNetwork) {
        guard isActionRunning == false else { return }
        guard network.isUsed == false, network.isBuiltIn == false else {
            actionError = "This network is in use or is a built-in network."
            return
        }
        guard DockerConfirm.ask(
            title: "Remove network \(network.name)?",
            message: "The network is removed. This cannot be undone.",
            confirm: "Remove network"
        ) else { return }
        runSimple(["network", "rm", network.id], label: "Remove \(network.name)")
    }

    private func runSimple(_ arguments: [String], label: String, timeout: TimeInterval = 60) {
        guard let reader else { return }
        // Only one action runs at a time. A second start would clear the flag
        // while the first command is still running.
        guard isActionRunning == false else {
            actionError = "Another Docker action is still running. Wait for it to finish, then try again."
            return
        }
        isActionRunning = true
        actionLabel = label
        actionMessage = nil
        actionError = nil
        actionTask = Task {
            do {
                _ = try await reader.cli.runChecked(arguments, timeout: timeout)
                actionMessage = "\(label) completed"
            } catch {
                reportActionError(error)
            }
            isActionRunning = false
            actionTask = nil
            await refreshAll(queueIfBusy: true)
        }
    }

    private func promptForText(title: String, message: String,
                               placeholder: String) -> String? {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        // The first button is the default, so Return continues and Cancel is second.
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }


    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func inspect(_ container: DockerContainer) async -> DockerInspectSummary? {
        guard let reader else { return nil }
        do {
            return try await reader.inspect(id: container.id)
        } catch {
            reportActionError(error)
            return nil
        }
    }

    func processes(for container: DockerContainer) async -> [DockerProcess]? {
        guard let reader else { return nil }
        do {
            return try await reader.processes(id: container.id)
        } catch {
            return nil
        }
    }

    func stats(for container: DockerContainer) async -> DockerContainerStats? {
        guard let reader else { return nil }
        do {
            return try await reader.stats(id: container.id)
        } catch {
            return nil
        }
    }

    func logCommand(containerID: String, follow: Bool, timestamps: Bool) -> [String] {
        DockerCommands.logs(id: containerID, tail: settings.logTail,
                            follow: follow, timestamps: timestamps)
    }

    var executableURL: URL? { cli?.executableURL }
    var contextName: String? { settings.contextName }
    var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }
}
