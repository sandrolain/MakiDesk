import MakiShared
import SwiftUI
import MakiDockerCore

struct DockerNetworksView: View {
    @Bindable var store: DockerStore
    @State private var sortOrder = [KeyPathComparator<DockerNetwork>(\.name)]

    private var nameComparator: KeyPathComparator<DockerNetwork> {
        KeyPathComparator(\DockerNetwork.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            DockerSectionHeader(
                title: "Networks",
                subtitle: "\(store.networks.count) total · \(store.networks.filter { $0.isUsed == false && $0.isBuiltIn == false }.count) unused",
                store: store
            )
            HStack {
                DockerSectionSearch(text: $store.networkSearch,
                                    placeholder: "Search networks",
                                    theme: store.theme)
                Spacer()
                Menu {
                    Picker("Networks", selection: $store.networkFilter) {
                        Text("All networks").tag(DockerNetworkFilter.all)
                        Text("In use").tag(DockerNetworkFilter.inUse)
                        Text("Unused").tag(DockerNetworkFilter.unused)
                        Text("Built-in").tag(DockerNetworkFilter.builtIn)
                        Text("User-defined").tag(DockerNetworkFilter.userDefined)
                    }
                } label: {
                    Label("Filter", systemImage: store.networkFilter == .all
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .menuStyle(.borderlessButton)
                Button("Create network…") { store.createNetwork() }
                    .buttonStyle(.borderless)
                }
            .dockerListToolbar(theme: store.theme)
            if store.filteredNetworks.isEmpty {
                DockerEmptyView(icon: "network",
                                title: store.networks.isEmpty ? "No networks" : "No matching networks",
                                detail: store.networks.isEmpty
                                    ? "Bridge, host and project networks appear here."
                                    : "Try another search or clear the filter.")
            } else {
                VStack(spacing: 0) {
                    Table(sortedNetworks, selection: $store.selectedNetworkID,
                          sortOrder: $sortOrder) {
                    TableColumn(dockerTableHeader("Name", theme: store.theme),
                               sortUsing: nameComparator) { network in
                        HStack(spacing: 5) {
                            Text(network.name).lineLimit(1)
                            if network.isBuiltIn {
                                DockerBadge(text: "built-in", tone: .neutral, theme: store.theme)
                            }
                        }
                    }
                    .width(min: 140, ideal: 180, max: 260)
                    TableColumn(dockerTableHeader("Driver", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerNetwork.driver)) {
                        Text($0.driver).font(.callout)
                    }
                    .width(min: 60, ideal: 70, max: 90)
                    TableColumn(dockerTableHeader("Scope", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerNetwork.scope)) {
                        Text($0.scope).font(.callout)
                    }
                    .width(min: 50, ideal: 60, max: 80)
                    TableColumn(dockerTableHeader("Containers", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerNetwork.containerCount)) {
                        Text("\($0.containers.count)").font(.callout.monospacedDigit())
                    }
                    .width(min: 60, ideal: 70, max: 90)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .tableStyle(.inset(alternatesRowBackgrounds: false))
                .tableColumnHeaders(.visible)
                .scrollContentBackground(.hidden)
                .background(store.theme.surface)
                .foregroundStyle(store.theme.text)
                .environment(\.colorScheme, store.theme.isDark ? .dark : .light)
                .background(DockerTableHeaderTheme(
                    theme: store.theme,
                    columnTitles: ["Name", "Driver", "Scope", "Containers"],
                    sortOrder: sortOrder,
                    keyPaths: [\DockerNetwork.name, \DockerNetwork.driver,
                               \DockerNetwork.scope, \DockerNetwork.containerCount]))
                .onChange(of: store.filteredNetworks.map(\.id)) { _, visibleIDs in
                    if let selected = store.selectedNetworkID,
                       visibleIDs.contains(selected) == false {
                        store.selectedNetworkID = nil
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let id = ids.first,
                       let network = store.networks.first(where: { $0.id == id }) {
                        Button("Remove network", role: .destructive) { store.removeNetwork(network) }
                            .disabled(network.isUsed || network.isBuiltIn)
                        Button("Connect container…") { store.connectContainer(to: network) }
                            .disabled(network.name == "host" || network.name == "none")
                        Button("Copy network ID") { store.copyToPasteboard(network.id) }
                    }
                } primaryAction: { _ in }
                }
            }
        }
        .background(store.theme.background)
    }

    private var sortedNetworks: [DockerNetwork] {
        store.filteredNetworks.sorted(using: sortOrder)
    }

}
