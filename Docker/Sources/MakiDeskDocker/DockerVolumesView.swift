import MakiShared
import SwiftUI
import MakiDockerCore

struct DockerVolumesView: View {
    @Bindable var store: DockerStore
    @State private var sortOrder = [KeyPathComparator<DockerVolume>(\.name)]

    private var nameComparator: KeyPathComparator<DockerVolume> {
        KeyPathComparator(\DockerVolume.name)
    }

    var body: some View {
        VStack(spacing: 0) {
            DockerSectionHeader(
                title: "Volumes",
                subtitle: "\(store.volumes.count) total · \(store.volumes.filter { $0.isUsed == false }.count) unused",
                store: store
            )
            HStack {
                DockerSectionSearch(text: $store.volumeSearch,
                                    placeholder: "Search volumes",
                                    theme: store.theme)
                Spacer()
                Menu {
                    Picker("Volumes", selection: $store.volumeFilter) {
                        Text("All volumes").tag(DockerVolumeFilter.all)
                        Text("In use").tag(DockerVolumeFilter.inUse)
                        Text("Unused").tag(DockerVolumeFilter.unused)
                        Text("Anonymous").tag(DockerVolumeFilter.anonymous)
                        Text("Named").tag(DockerVolumeFilter.named)
                    }
                } label: {
                    Label("Filter", systemImage: store.volumeFilter == .all
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .menuStyle(.borderlessButton)
                Button("Create volume…") { store.createVolume() }
                    .buttonStyle(.borderless)
                }
            .dockerListToolbar(theme: store.theme)
            if store.filteredVolumes.isEmpty {
                DockerEmptyView(icon: "externaldrive",
                                title: store.volumes.isEmpty ? "No volumes" : "No matching volumes",
                                detail: store.volumes.isEmpty
                                    ? "Named and anonymous volumes appear here."
                                    : "Try another search or clear the filter.")
            } else {
                VStack(spacing: 0) {
                    Table(sortedVolumes, selection: $store.selectedVolumeID,
                          sortOrder: $sortOrder) {
                    TableColumn(dockerTableHeader("Name", theme: store.theme),
                               sortUsing: nameComparator) { volume in
                        HStack(spacing: 5) {
                            Text(volume.name).lineLimit(1)
                            if volume.isAnonymous {
                                DockerBadge(text: "anonymous", tone: .neutral, theme: store.theme)
                            }
                        }
                    }
                    .width(min: 140, ideal: 180, max: 260)
                    TableColumn(dockerTableHeader("Driver", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerVolume.driver)) {
                        Text($0.driver).font(.callout)
                    }
                    .width(min: 60, ideal: 70, max: 90)
                    TableColumn(dockerTableHeader("Size", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerVolume.sizeBytes)) {
                        Text(DockerFormatting.spacedSize($0.size ?? "—"))
                            .font(.callout.monospacedDigit())
                    }
                    .width(min: 60, ideal: 70, max: 90)
                    TableColumn(dockerTableHeader("In use", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerVolume.usageSortOrder)) { volume in
                        Text(volume.isUsed ? "yes" : "no")
                            .font(.callout)
                            .foregroundStyle(volume.isUsed ? store.theme.subtext : store.theme.warning)
                    }
                    .width(min: 50, ideal: 60, max: 80)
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
                    columnTitles: ["Name", "Driver", "Size", "In use"],
                    sortOrder: sortOrder,
                    keyPaths: [\DockerVolume.name, \DockerVolume.driver,
                               \DockerVolume.sizeBytes, \DockerVolume.usageSortOrder]))
                .onChange(of: store.filteredVolumes.map(\.id)) { _, visibleIDs in
                    if let selected = store.selectedVolumeID,
                       visibleIDs.contains(selected) == false {
                        store.selectedVolumeID = nil
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let id = ids.first,
                       let volume = store.volumes.first(where: { $0.name == id }) {
                        Button("Remove volume", role: .destructive) { store.removeVolume(volume) }
                            .disabled(volume.isUsed)
                        Button("Copy name") { store.copyToPasteboard(volume.name) }
                    }
                } primaryAction: { _ in }
                }
            }
        }
        .background(store.theme.background)
    }

    private var sortedVolumes: [DockerVolume] {
        store.filteredVolumes.sorted(using: sortOrder)
    }

}
