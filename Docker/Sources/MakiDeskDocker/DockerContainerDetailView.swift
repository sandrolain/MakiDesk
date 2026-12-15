import MakiShared
import SwiftUI
import Charts
import MakiDockerCore

struct DockerContainerDetailView: View {
    @Bindable var store: DockerStore
    let container: DockerContainer

    @State private var tab: Tab = .overview
    @State private var logs = DockerLogsModel()
    @State private var stats = DockerStatsModel()
    @State private var processes = DockerProcessesModel()
    @State private var inspect = DockerInspectModel()

    enum Tab: String, CaseIterable, Identifiable {
        case overview, logs, stats, processes, inspect
        var id: String { rawValue }
        var title: String {
            switch self {
            case .overview: return "Overview"
            case .logs: return "Logs"
            case .stats: return "Stats"
            case .processes: return "Processes"
            case .inspect: return "Inspect"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().overlay(store.theme.border)
            Picker("View", selection: $tab) {
                ForEach(Tab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .padding(.vertical, 8)
            Divider().overlay(store.theme.border)
            switch tab {
            case .overview:
                overview
            case .logs:
                DockerLogsTabView(store: store, container: container, logs: logs)
            case .stats:
                DockerStatsTabView(store: store, container: container, stats: stats)
            case .processes:
                DockerProcessesTabView(store: store, container: container,
                                       processes: processes)
            case .inspect:
                DockerInspectTabView(store: store, container: container, model: inspect)
            }
        }
        .background(store.theme.background)
        .task(id: container.id) { inspect.load(container: container, store: store) }
        .onChange(of: container.id) { _, _ in
            logs.stop()
            stats.stop()
            processes.stop()
            tab = .overview
        }
        .onDisappear { inspect.clear() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 9, height: 9)
                Text(container.displayName)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(store.theme.text)
                    .lineLimit(1)
                if container.health == .unhealthy {
                    DockerBadge(text: "unhealthy", tone: .warning, theme: store.theme)
                } else if container.health == .healthy {
                    DockerBadge(text: "healthy", tone: .success, theme: store.theme)
                }
                Spacer()
                if store.isActionRunning {
                    ProgressView().controlSize(.regular)
                }
            }
            HStack(spacing: 6) {
                Text(container.image)
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
                    .lineLimit(1)
                if let project = container.compose?.project {
                    Text("·").foregroundStyle(store.theme.subtext)
                    Text(project)
                        .font(.callout)
                        .foregroundStyle(store.theme.subtext)
                }
            }
            HStack(spacing: 8) {
                if container.isPaused {
                    Button("Resume", systemImage: "play.fill") {
                        store.perform(.unpause, on: container)
                    }
                    Button("Stop", systemImage: "stop.fill") {
                        store.perform(.stop, on: container)
                    }
                } else if container.isRunning {
                    Button("Stop", systemImage: "stop.fill") {
                        store.perform(.stop, on: container)
                    }
                    Button("Restart", systemImage: "arrow.clockwise") {
                        store.perform(.restart, on: container)
                    }
                } else {
                    Button("Start", systemImage: "play.fill") {
                        store.perform(.start, on: container)
                    }
                        .buttonStyle(.borderedProminent)
                }
                Button("Terminal", systemImage: "terminal") {
                    store.openTerminal(for: container)
                }
                    .disabled(container.isRunning == false)
                Menu {
                    if container.isPaused {
                        Button("Resume", systemImage: "play.fill") {
                            store.perform(.unpause, on: container)
                        }
                    } else if container.isRunning {
                        Button("Pause", systemImage: "pause.fill") {
                            store.perform(.pause, on: container)
                        }
                    }
                    Button("Copy container ID", systemImage: "doc.on.doc") {
                        store.copyToPasteboard(container.id)
                    }
                    Button("Copy name", systemImage: "doc.on.doc") {
                        store.copyToPasteboard(container.name)
                    }
                    Button("Copy docker run command", systemImage: "terminal") {
                        store.copyRunCommand(for: container)
                    }
                    Divider()
                    Button("Copy file to container…", systemImage: "arrow.down.doc") {
                        store.copyFileToContainer(container)
                    }
                    Button("Copy file from container…", systemImage: "arrow.up.doc") {
                        store.copyFileFromContainer(container)
                    }
                    Divider()
                    Button("Kill", systemImage: "xmark.octagon", role: .destructive) {
                        store.perform(.kill, on: container)
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) {
                        store.perform(.remove, on: container)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More")
                .help("More container actions")
                Spacer()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
        .padding(MakiDesign.Spacing.loose)
        .background(store.theme.surface.opacity(0.45))
    }

    private var stateColor: Color { store.theme.color(for: container.state) }

    private var overview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if webPortMappings.isEmpty == false {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Web ports")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(store.theme.text)
                        ForEach(webPortMappings) { mapping in
                            if let url = mapping.browserURL {
                                Link(destination: url) {
                                    HStack(spacing: 8) {
                                        Image(systemName: url.scheme == "https" ? "lock.fill" : "safari")
                                        Text(mapping.display)
                                            .font(.callout.monospacedDigit())
                                        Spacer()
                                        Text(url.absoluteString)
                                            .font(.callout.monospaced())
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    .foregroundStyle(store.theme.accent)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help("Open \(url.absoluteString) in the browser")
                            }
                        }
                    }
                    .padding(MakiDesign.Spacing.comfortable)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(store.theme.surface,
                                in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row, style: .continuous))
                }

                DockerKeyValue(items: [
                    ("State", container.state.label),
                    ("Status", container.status),
                    ("Container ID", container.id),
                    ("Image", container.image),
                    ("Created", container.createdAt),
                    ("Uptime", container.runningFor),
                    ("Ports", container.displayPorts),
                    ("Networks", container.networks.isEmpty ? "—" : container.networks.joined(separator: ", ")),
                    ("Mounts", container.mounts.isEmpty ? "—" : container.mounts),
                    ("Entrypoint", overviewInspectValue(\.entrypoint)),
                    ("Command", overviewInspectValue(\.command)),
                    ("Compose project", container.compose?.project ?? "—"),
                    ("Compose service", container.compose?.service ?? "—"),
                    ("Compose file", container.compose?.configFiles.joined(separator: "\n") ?? "—"),
                ], store: store)

                if let page = DockerRegistryPage(imageReference: container.image) {
                    Link(destination: page.url) {
                        Label("Open image on \(page.registryName)",
                              systemImage: "arrow.up.right.square")
                    }
                    .help("Open \(container.image) in \(page.registryName)")
                }

                if inspect.isLoading && inspect.summary == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Reading container configuration…")
                            .font(.callout)
                            .foregroundStyle(store.theme.subtext)
                    }
                }
                if let error = inspect.error {
                    Text(error).font(.callout).foregroundStyle(store.theme.warning)
                }
                if let summary = inspect.summary {
                    if summary.environment.isEmpty {
                        DockerKeyValue(items: [("Environment", "—")], store: store)
                    } else {
                        DockerEnvironmentTable(environment: summary.environment,
                                               store: store)
                    }
                }

                HStack {
                    Button("Copy ID", systemImage: "doc.on.doc") {
                        store.copyToPasteboard(container.id)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

            }
            .padding(MakiDesign.Spacing.loose)
        }
    }

    private func overviewInspectValue(_ keyPath: KeyPath<DockerInspectSummary, [String]>) -> String {
        guard let summary = inspect.summary else {
            return inspect.isLoading ? "Loading…" : "—"
        }
        let values = summary[keyPath: keyPath]
        return values.isEmpty ? "—" : values.joined(separator: " ")
    }

    private var webPortMappings: [DockerPortMapping] {
        var seenURLs = Set<String>()
        return container.ports.filter { mapping in
            guard let url = mapping.browserURL else { return false }
            return seenURLs.insert(url.absoluteString).inserted
        }
    }
}

private struct DockerEnvironmentTable: View {
    let environment: [String]
    let store: DockerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let keyWidth = keyColumnWidth
            Text("Environment (\(environment.count))")
                .font(.callout.weight(.semibold))
                .foregroundStyle(store.theme.text)
                .padding(.bottom, 6)

            HStack(spacing: 10) {
                Text("Name")
                    .frame(width: keyWidth, alignment: .leading)
                Text("Value")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(store.theme.subtext)
            .padding(.vertical, 5)
            Divider().overlay(store.theme.border)

            ForEach(Array(sortedEnvironment.enumerated()), id: \.offset) { _, entry in
                let pair = split(entry)
                HStack(alignment: .top, spacing: 10) {
                    Text(pair.name)
                        .font(.callout.monospaced())
                        .foregroundStyle(store.theme.subtext)
                        .frame(width: keyWidth, alignment: .leading)
                        .lineLimit(2)
                        .textSelection(.enabled)
                    Text(pair.value)
                        .font(.callout.monospaced())
                        .foregroundStyle(store.theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .padding(.vertical, 5)
                Divider().overlay(store.theme.border.opacity(0.4))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func split(_ entry: String) -> (name: String, value: String) {
        guard let separator = entry.firstIndex(of: "=") else {
            return (entry, "")
        }
        return (String(entry[..<separator]), String(entry[entry.index(after: separator)...]))
    }

    private var keyColumnWidth: CGFloat {
        let longestKey = environment.map { split($0).name.count }.max() ?? 0
        return min(max(CGFloat(longestKey) * 8, 150), 220)
    }

    private var sortedEnvironment: [String] {
        environment.sorted { lhs, rhs in
            let leftKey = split(lhs).name
            let rightKey = split(rhs).name
            let order = leftKey.localizedStandardCompare(rightKey)
            return order == .orderedSame ? lhs < rhs : order == .orderedAscending
        }
    }
}

struct DockerLogsTabView: View {
    @Bindable var store: DockerStore
    let container: DockerContainer
    @Bindable var logs: DockerLogsModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Toggle("Follow", isOn: Binding(
                    get: { logs.following },
                    set: { logs.setFollowing($0) }
                ))
                .toggleStyle(.checkbox)
                TextField("Filter lines", text: $logs.query)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 90, maxWidth: 220)
                    .layoutPriority(1)
                Spacer()
                if logs.isActive { ProgressView().controlSize(.small) }
                Text("\(logs.lineCount) lines")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(store.theme.subtext)
                    .lineLimit(1)
                    .fixedSize()
                if logs.dropped > 0 {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .foregroundStyle(store.theme.subtext)
                        .help("\(logs.dropped) older lines trimmed")
                }
                Menu {
                    Toggle("Timestamps", isOn: Binding(
                        get: { logs.timestamps },
                        set: { logs.setTimestamps($0) }
                    ))
                    Divider()
                    Button("Clear logs", systemImage: "trash") { logs.clear() }
                    Button("Restart stream", systemImage: "arrow.clockwise") { logs.restart() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .help("More log actions")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .padding(.vertical, 8)

            Divider().overlay(store.theme.border)

            DockerTextView(text: logs.filteredText,
                           theme: store.theme,
                           followsOutput: logs.following && logs.isFollowingOutput,
                           ansiFormatted: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(store.theme.border)
            HStack {
                Text(logs.status)
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
                Spacer()
                Button("Copy logs") { store.copyToPasteboard(logs.filteredText) }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)
            }
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .padding(.vertical, 6)
        }
        .task(id: "\(container.id)|\(store.executableURL?.path ?? "")") {
            guard let executable = store.executableURL else {
                logs.status = "Docker is not available."
                return
            }
            logs.start(containerID: container.id,
                       executable: executable,
                       context: store.contextName,
                       tail: store.settings.logTail,
                       maxLines: store.settings.logBufferLines,
                       following: logs.following,
                       timestamps: logs.timestamps)
        }
        .onChange(of: store.windowVisible) { _, visible in
            if visible {
                if logs.isActive == false { logs.restart() }
            } else {
                logs.stop()
            }
        }
        .onDisappear { logs.stop() }
    }
}

struct DockerStatsTabView: View {
    @Bindable var store: DockerStore
    let container: DockerContainer
    @Bindable var stats: DockerStatsModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let error = stats.error {
                    Label(
                        stats.isStale
                            ? "Showing last sample from \(stats.lastUpdated?.formatted(date: .omitted, time: .shortened) ?? "earlier") · \(error)"
                            : error,
                        systemImage: stats.isStale ? "clock.arrow.circlepath" : "exclamationmark.triangle.fill"
                    )
                    .font(.callout)
                    .foregroundStyle(store.theme.warning)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
                          spacing: 12) {
                    DockerStatCard(title: "CPU", value: stats.stats.cpuPercent)
                    DockerStatCard(title: "Memory", value: stats.stats.memoryUsage)
                    DockerStatCard(title: "Memory %", value: stats.stats.memoryPercent)
                    DockerStatCard(title: "Network I/O", value: stats.stats.networkIO)
                    DockerStatCard(title: "Block I/O", value: stats.stats.blockIO)
                    DockerStatCard(title: "PIDs", value: stats.stats.pids)
                }
                if stats.history.count > 1 {
                    Chart {
                        ForEach(stats.history) { sample in
                            LineMark(x: .value("Time", sample.date),
                                     y: .value("Percent", sample.cpuPercent),
                                     series: .value("Metric", "CPU"))
                            LineMark(x: .value("Time", sample.date),
                                     y: .value("Percent", sample.memoryPercent),
                                     series: .value("Metric", "Memory"))
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxisLabel("Percent")
                    .frame(height: 190)
                    .padding(MakiDesign.Spacing.comfortable)
                    .background(store.theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row))
                }
                if stats.isRunning {
                    Text("Updates every \(Int(store.settings.statsInterval)) seconds while this tab is visible.")
                        .font(.callout)
                        .foregroundStyle(store.theme.subtext)
                }
            }
            .padding(MakiDesign.Spacing.loose)
        }
        .task(id: container.id) {
            stats.start(container: container, store: store,
                        interval: store.settings.statsInterval)
        }
        .onChange(of: store.windowVisible) { _, visible in
            if visible {
                stats.start(container: container, store: store,
                            interval: store.settings.statsInterval)
            } else {
                stats.stop()
            }
        }
        .onDisappear { stats.stop() }
    }
}

struct DockerProcessesTabView: View {
    @Bindable var store: DockerStore
    let container: DockerContainer
    @Bindable var processes: DockerProcessesModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if processes.isLoading { ProgressView().controlSize(.small) }
                if let error = processes.error {
                    Label(
                        processes.lastUpdated.map {
                            "Showing last result from \($0.formatted(date: .omitted, time: .shortened)) · \(error)"
                        } ?? error,
                        systemImage: processes.lastUpdated == nil
                            ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath"
                    )
                    .foregroundStyle(store.theme.warning)
                    .lineLimit(1)
                } else if let lastUpdated = processes.lastUpdated {
                    Text("Updated \(lastUpdated.formatted(date: .omitted, time: .shortened))")
                        .foregroundStyle(store.theme.subtext)
                } else if container.isRunning == false {
                    Text("Processes are available only while the container is running.")
                        .foregroundStyle(store.theme.subtext)
                }
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") {
                    processes.refreshNow()
                }
                .disabled(processes.isRunning == false)
            }
            .font(.callout)
            .padding(.horizontal, MakiDesign.Spacing.comfortable)
            .padding(.vertical, 8)

            if processes.processes.isEmpty {
                DockerEmptyView(
                    icon: processes.error == nil ? "gearshape.2" : "exclamationmark.triangle",
                    title: processes.error == nil ? "No processes" : "Could not load processes",
                    detail: processes.error ?? "The process list will appear when available."
                )
            } else {
                Table(processes.processes) {
                    TableColumn(dockerTableHeader("PID", theme: store.theme), value: \.pid).width(64)
                    TableColumn(dockerTableHeader("PPID", theme: store.theme), value: \.parentPID).width(68)
                    TableColumn(dockerTableHeader("User", theme: store.theme), value: \.user).width(96)
                    TableColumn(dockerTableHeader("State", theme: store.theme), value: \.state).width(76)
                    TableColumn(dockerTableHeader("CPU", theme: store.theme), value: \.cpuPercent).width(68)
                    TableColumn(dockerTableHeader("Memory", theme: store.theme), value: \.memoryPercent).width(82)
                    TableColumn(dockerTableHeader("Elapsed", theme: store.theme), value: \.elapsed).width(92)
                    TableColumn(dockerTableHeader("Command", theme: store.theme), value: \.command)
                }
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .tableColumnHeaders(.visible)
                .scrollContentBackground(.hidden)
                .background(store.theme.surface)
                .foregroundStyle(store.theme.text)
                .environment(\.colorScheme, store.theme.isDark ? .dark : .light)
                .background(DockerTableHeaderTheme<DockerProcess>(
                    theme: store.theme,
                    columnTitles: ["PID", "PPID", "User", "State", "CPU", "Memory", "Elapsed", "Command"],
                    sortOrder: [],
                    keyPaths: []))
            }
        }
        .task(id: container.id) {
            processes.start(container: container, store: store, interval: 5)
        }
        .onChange(of: store.windowVisible) { _, visible in
            if visible {
                processes.start(container: container, store: store, interval: 5)
            } else {
                processes.stop()
            }
        }
        .onDisappear { processes.stop() }
    }
}

struct DockerStatCard: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title2.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MakiDesign.Spacing.comfortable)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row))
    }
}

struct DockerInspectTabView: View {
    @Bindable var store: DockerStore
    let container: DockerContainer
    @Bindable var model: DockerInspectModel
    @State private var revealEnvironment = false

    var body: some View {
        VStack(spacing: 0) {
            if model.isLoading {
                DockerLoadingView(title: "Reading inspect…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let summary = model.summary {
                VStack(alignment: .leading, spacing: 8) {
                    if let error = model.error {
                        Text(error).font(.callout).foregroundStyle(store.theme.warning)
                    }
                    if summary.environment.isEmpty == false {
                        DisclosureGroup(isExpanded: $revealEnvironment) {
                            Text(revealEnvironment
                                 ? summary.environment.joined(separator: "\n")
                                 : "Environment values are hidden because they can contain secrets.")
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                                .foregroundStyle(revealEnvironment ? store.theme.text : store.theme.subtext)
                        } label: {
                            Text("Environment (\(summary.environment.count))")
                                .font(.callout.weight(.medium))
                        }
                        .padding(.horizontal, MakiDesign.Spacing.loose)
                        .padding(.top, 8)
                    }
                    if summary.labels.isEmpty == false {
                        DisclosureGroup {
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(summary.labels.sorted(by: { $0.key < $1.key }), id: \.key) { pair in
                                    Text("\(pair.key)=\(pair.value)")
                                        .font(.callout.monospaced())
                                        .textSelection(.enabled)
                                }
                            }
                        } label: {
                            Text("Labels (\(summary.labels.count))")
                                .font(.callout.weight(.medium))
                        }
                        .padding(.horizontal, MakiDesign.Spacing.loose)
                    }
                    HStack {
                        Text("Raw JSON")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Button("Copy JSON") { store.copyToPasteboard(summary.rawJSON) }
                            .buttonStyle(.bordered)
                            .controlSize(.regular)
                    }
                    .padding(.horizontal, MakiDesign.Spacing.loose)
                    .padding(.top, 8)
                    Text("Environment values are redacted in this JSON. Reveal them above when needed.")
                        .font(.callout)
                        .foregroundStyle(store.theme.subtext)
                        .padding(.horizontal, MakiDesign.Spacing.loose)
                    DockerTextView(text: summary.rawJSON, theme: store.theme,
                                   syntaxHighlighted: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.secondary)
                    Text("No inspect data")
                        .font(.system(size: 18, weight: .semibold))
                    Text(model.error ?? "Select the container again.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// A minimal progress indicator with no card or enclosing surface.
private struct DockerLoadingView: View {
    let title: String

    var body: some View {
        ProgressView(title)
            .controlSize(.regular)
    }
}
