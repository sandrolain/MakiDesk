import SwiftUI
import MakiHomebrewCore

struct HomebrewRootView: View {
    @Bindable var store: HomebrewStore
    @State private var formulaToUninstall: HomebrewFormula?
    @State private var caskToUninstall: HomebrewCask?
    @State private var showCleanupConfirmation = false
    private let theme: HomebrewUITheme

    init(store: HomebrewStore) {
        self.store = store
        theme = HomebrewUITheme(document: HomebrewThemeStore.load())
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
        .tint(theme.accent)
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

    @ViewBuilder
    private var detail: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Overview")
                .font(.headline)
            summaryRow("Formulae", "\(store.inventory.formulas.count)")
            summaryRow("Casks", "\(store.inventory.casks.count)")
            summaryRow("Formula updates", "\(store.outdatedFormulaCount)")
            summaryRow("Cask updates", "\(store.outdatedCaskCount)")
            summaryRow("Unused candidates", "\(store.candidates.count)")
            Divider()
            Button("Create Brewfile backup") { store.backup() }
            Spacer()
        }
        .padding()
        .frame(minWidth: 260)
        .background(theme.surface)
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
        List(store.candidates) { candidate in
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

    private var maintenanceView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Maintenance")
                .font(.title2)
            Text("Always create a Brewfile backup before removing packages.")
                .foregroundStyle(theme.subtext)
            HStack {
                Button("Create Brewfile backup") { store.backup() }
                Button("Cleanup") { showCleanupConfirmation = true }
                    .disabled(store.isActionRunning)
                Button("Remove unused dependencies") { store.autoremove() }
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
