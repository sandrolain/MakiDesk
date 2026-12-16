import Combine
import SwiftUI
import MakiHomebrewCore
import MakiShared

struct HomebrewRootView: View {
    @Bindable var store: HomebrewStore
    @State private var formulaToUninstall: HomebrewFormula?
    @State private var caskToUninstall: HomebrewCask?
    @State private var showCleanupConfirmation = false
    @State private var showAutoremoveConfirmation = false
    @State private var selectedUnusedID: String?
    @State private var theme: HomebrewUITheme

    init(store: HomebrewStore) {
        self.store = store
        _theme = State(initialValue: HomebrewUITheme(document: HomebrewThemeStore.load()))
    }

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            content
        } detail: {
            detail
        }
        .background(theme.background)
        .foregroundStyle(theme.text)
        .tint(theme.accent)
        .preferredColorScheme(theme.isDark ? .dark : .light)
        .onReceive(DistributedNotificationCenter.default()
            .publisher(for: HomebrewThemeSync.didChangeNotification)) { _ in
            theme = HomebrewUITheme(document: HomebrewThemeStore.load())
        }
        .toolbar { toolbar }
        .alert("Homebrew", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: {
            Text(store.errorMessage ?? "")
        }
        .confirmationDialog("Uninstall \(formulaToUninstall?.name ?? "")?",
                            isPresented: Binding(
                                get: { formulaToUninstall != nil },
                                set: { if !$0 { formulaToUninstall = nil } }
                            )) {
            Button("Uninstall", role: .destructive) {
                if let formula = formulaToUninstall { store.uninstall(formula) }
                formulaToUninstall = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the formula and may remove files from its current keg.")
        }
        .confirmationDialog("Uninstall \(caskToUninstall?.token ?? "")?",
                            isPresented: Binding(
                                get: { caskToUninstall != nil },
                                set: { if !$0 { caskToUninstall = nil } }
                            )) {
            Button("Uninstall", role: .destructive) {
                if let cask = caskToUninstall { store.uninstall(cask) }
                caskToUninstall = nil
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove unused dependencies?",
                            isPresented: $showAutoremoveConfirmation) {
            Button("Remove", role: .destructive) { store.autoremove() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This runs brew autoremove. Create a Brewfile backup first if you may need these packages.")
        }
        .confirmationDialog("Run Homebrew cleanup?", isPresented: $showCleanupConfirmation) {
            Button("Clean Up", role: .destructive) { store.cleanup() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes old downloads and cached package versions.")
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Homebrew")
                .font(.headline)
                .foregroundStyle(theme.text)
                .padding(.horizontal, 12)
                .padding(.top, 12)
            ForEach(HomebrewSection.allCases) { section in
                Button {
                    store.section = section
                } label: {
                    HStack {
                        Label(section.title, systemImage: icon(for: section))
                        Spacer()
                        Text(count(for: section))
                            .monospacedDigit()
                            .foregroundStyle(theme.subtext)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .background(store.section == section ? theme.selected : .clear,
                                in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 4) {
                Text(store.statusMessage)
                    .font(.caption)
                    .foregroundStyle(theme.subtext)
                Text(store.inventory.brewVersion)
                    .font(.caption2)
                    .foregroundStyle(theme.subtext)
                    .lineLimit(1)
            }
            .padding(12)
        }
        .frame(minWidth: 210)
        .background(theme.background)
    }

    @ViewBuilder
    private var content: some View {
        Group {
            switch store.section {
            case .formulas:
                formulaList
            case .casks:
                caskList
            case .unused:
                unusedList
            case .cleanup:
                maintenanceView
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.surface)
    }

    @ViewBuilder
    private var detail: some View {
        if store.section == .unused,
           let candidate = store.candidates.first(where: { $0.id == selectedUnusedID }) {
            unusedDetail(candidate)
        } else {
        VStack(alignment: .leading, spacing: 12) {
            Text("Overview")
                .font(.headline)
            summaryRow("Formulae", "\(store.inventory.formulas.count)")
            summaryRow("Casks", "\(store.inventory.casks.count)")
            summaryRow("Formula updates", "\(store.outdatedFormulaCount)")
            summaryRow("Cask updates", "\(store.outdatedCaskCount)")
            summaryRow("Unused candidates", "\(store.candidates.count)")
            Divider()
            Button("Create Brewfile backup") { chooseBrewfileDestination().map(store.backup(to:)) }
            Spacer()
        }
        .padding()
        .frame(minWidth: 260)
        .background(theme.surface)
        }
    }

    private var formulaList: some View {
        List(store.inventory.formulas) { formula in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(formula.name).font(.headline)
                        if formula.outdated {
                            Text("Update").font(.caption2).padding(.horizontal, 5).background(theme.accent.opacity(0.15), in: Capsule())
                        }
                        if formula.isLeaf {
                            Text("Leaf").font(.caption2).foregroundStyle(theme.subtext)
                        }
                    }
                    Text(formula.description).font(.caption).foregroundStyle(theme.subtext).lineLimit(2)
                }
                Spacer()
                if formula.outdated {
                    Button("Upgrade") { store.upgrade(formula) }.disabled(store.isActionRunning)
                }
                Button("Uninstall") { formulaToUninstall = formula }.disabled(store.isActionRunning)
            }
        }
    }

    private var caskList: some View {
        List(store.inventory.casks) { cask in
            HStack {
                VStack(alignment: .leading) {
                    Text(cask.token).font(.headline)
                    if let version = cask.installedVersion {
                        Text("Installed \(version)").font(.caption).foregroundStyle(theme.subtext)
                    }
                }
                Spacer()
                if cask.outdated {
                    Button("Upgrade") { store.upgrade(cask) }.disabled(store.isActionRunning)
                }
                Button("Uninstall") { caskToUninstall = cask }.disabled(store.isActionRunning)
            }
        }
    }

    private var unusedList: some View {
        List(store.candidates, selection: $selectedUnusedID) { candidate in
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.formula.name).font(.headline)
                    usageText(candidate)
                        .font(.caption)
                        .foregroundStyle(theme.subtext)
                }
                Spacer()
                Text("Score \(candidate.score)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(theme.subtext)
                Button("Uninstall") { formulaToUninstall = candidate.formula }
                    .disabled(store.isActionRunning)
            }
        }
    }

    @ViewBuilder
    private func unusedDetail(_ candidate: UnusedCandidate) -> some View {
        let formula = candidate.formula
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(formula.name)
                        .font(.title3.weight(.semibold))
                    if !formula.description.isEmpty {
                        Text(formula.description)
                            .foregroundStyle(theme.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let homepage = formula.officialURL {
                    Link(destination: homepage) {
                        Label("Open official page", systemImage: "safari")
                    }
                }

                Divider()
                Text("Why it is unused")
                    .font(.headline)
                ForEach(Array(candidate.reasons.enumerated()), id: \.offset) { item in
                    Label(item.element, systemImage: "info.circle")
                        .foregroundStyle(theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()
                Text("Usage")
                    .font(.headline)
                detailRow("Last use", lastUseText(formula.lastUsedAt))
                detailRow("Usage signal", formula.usageCount > 0
                          ? "\(formula.usageCount) history match(es) · \(formula.usageConfidence.title)"
                          : formula.usageConfidence.title)
                detailRow("Estimated unused", candidate.unusedDays.map {
                    "\($0) day(s)"
                } ?? "Not enough data")
                detailRow("Installed", dateText(formula.installedAt))

                Divider()
                Text("Details")
                    .font(.headline)
                detailRow("Version", formula.installedVersions.joined(separator: ", "))
                detailRow("Size", byteSize(formula.sizeBytes))
                detailRow("Requested explicitly", formula.installedOnRequest ? "Yes" : "No")
                detailRow("Pinned", formula.pinned ? "Yes" : "No")
                detailRow("Outdated", formula.outdated ? "Yes" : "No")

                if !formula.binaryPaths.isEmpty {
                    Text("Exposed binaries")
                        .font(.headline)
                    ForEach(formula.binaryPaths, id: \.self) { path in
                        Text((path as NSString).lastPathComponent)
                            .font(.caption.monospaced())
                            .foregroundStyle(theme.subtext)
                    }
                }

                if let caveat = formula.caveat, !caveat.isEmpty {
                    Divider()
                    Text("Caveats")
                        .font(.headline)
                    Text(caveat)
                        .font(.caption)
                        .foregroundStyle(theme.subtext)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button(role: .destructive) {
                    formulaToUninstall = formula
                } label: {
                    Label("Uninstall", systemImage: "trash")
                }
                .disabled(store.isActionRunning)
            }
            .padding()
        }
        .frame(minWidth: 300)
        .background(theme.surface)
    }

    private var maintenanceView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Maintenance")
                .font(.title2)
            Text("Always create a Brewfile backup before removing packages.")
                .foregroundStyle(theme.subtext)
            HStack {
                Button("Create Brewfile backup") { chooseBrewfileDestination().map(store.backup(to:)) }
                Button("Cleanup") { showCleanupConfirmation = true }
                    .disabled(store.isActionRunning)
                Button("Remove unused dependencies") { showAutoremoveConfirmation = true }
                    .disabled(store.isActionRunning)
            }
            Divider()
            Text(store.statusMessage)
                .font(.caption)
                .foregroundStyle(theme.subtext)
            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func usageText(_ candidate: UnusedCandidate) -> some View {
        if let days = candidate.unusedDays {
            return Text("Not used for \(days) days · \(candidate.formula.usageConfidence.title)")
        }
        return Text("No usage record · \(candidate.formula.usageConfidence.title)")
    }

    private func summaryRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(theme.subtext)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .foregroundStyle(theme.subtext)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func lastUseText(_ date: Date?) -> String {
        guard let date else { return "No data" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func dateText(_ date: Date?) -> String {
        guard let date else { return "Unknown" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func byteSize(_ bytes: Int64) -> String {
        if bytes <= 0 { return "Unknown" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var size = Double(bytes)
        var unit = 0
        while size >= 1024, unit < units.count - 1 {
            size /= 1024
            unit += 1
        }
        return String(format: "%.1f %@", size, units[unit])
    }

    private func icon(for section: HomebrewSection) -> String {
        switch section {
        case .formulas: "shippingbox"
        case .casks: "app"
        case .unused: "clock.badge.questionmark"
        case .cleanup: "broom"
        }
    }

    private func count(for section: HomebrewSection) -> String {
        switch section {
        case .formulas: "\(store.inventory.formulas.count)"
        case .casks: "\(store.inventory.casks.count)"
        case .unused: "\(store.candidates.count)"
        case .cleanup: "\(store.outdatedFormulaCount + store.outdatedCaskCount)"
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                store.refreshNow()
            } label: {
                if store.isRefreshing {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
            .disabled(store.isRefreshing)
        }
    }
}

/// The save panel belongs to the view layer; the store only receives the URL.
@MainActor
func chooseBrewfileDestination() -> URL? {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Brewfile"
    panel.allowedContentTypes = [.text]
    guard panel.runModal() == .OK else { return nil }
    return panel.url
}
