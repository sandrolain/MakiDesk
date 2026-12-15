import MakiShared
import SwiftUI
import MakiDockerCore

func dockerTableHeader(_ title: String, theme: DockerUITheme) -> Text {
    Text(title)
        .font(.callout.weight(.medium))
        .foregroundStyle(theme.text)
}

struct DockerSectionSearch: View {
    @Binding var text: String
    let placeholder: String
    let theme: DockerUITheme

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(theme.subtext)
                .accessibilityHidden(true)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .accessibilityLabel(placeholder)
                .help(placeholder)
            if text.isEmpty == false {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.subtext)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, MakiDesign.Spacing.regular)
        .frame(minWidth: 130, maxWidth: 230)
        .frame(height: 26)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.field, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.field, style: .continuous)
                .stroke(theme.border.opacity(0.7), lineWidth: 1)
        }
    }
}

struct DockerImagesView: View {
    @Bindable var store: DockerStore
    @State private var sortOrder = [KeyPathComparator<DockerImage>(\.primaryTag)]

    private var primaryTagComparator: KeyPathComparator<DockerImage> {
        KeyPathComparator(\DockerImage.primaryTag)
    }

    var body: some View {
        VStack(spacing: 0) {
            DockerSectionHeader(
                title: "Images",
                subtitle: "\(store.images.count) total · \(store.images.filter(\.isDangling).count) dangling",
                store: store
            )
            HStack {
                DockerSectionSearch(text: $store.imageSearch,
                                    placeholder: "Search images",
                                    theme: store.theme)
                Spacer()
                Menu {
                    Picker("Images", selection: $store.imageFilter) {
                        Text("All images").tag(DockerImageFilter.all)
                        Text("In use").tag(DockerImageFilter.inUse)
                        Text("Unused").tag(DockerImageFilter.unused)
                        Text("Dangling").tag(DockerImageFilter.dangling)
                    }
                } label: {
                    Label("Filter", systemImage: store.imageFilter == .all
                          ? "line.3.horizontal.decrease.circle"
                          : "line.3.horizontal.decrease.circle.fill")
                }
                .menuStyle(.borderlessButton)
                Menu("Image actions") {
                    Button("Pull image…") { store.pullImage() }
                    Button("Build image…") { store.buildImage() }
                }
                .menuStyle(.borderlessButton)
                .padding(.trailing, MakiDesign.Spacing.comfortable)
            }
            .frame(height: 30)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .frame(maxWidth: .infinity)
            .background(store.theme.surface)
            Divider().overlay(store.theme.border)
            if store.filteredImages.isEmpty {
                DockerEmptyView(icon: "square.stack.3d.up",
                                title: store.images.isEmpty ? "No images" : "No matching images",
                                detail: store.images.isEmpty
                                    ? "Images appear here after a pull, a build or a Compose start."
                                    : "Try another search or clear the filter.")
            } else {
                VStack(spacing: 0) {
                    Table(sortedImages, selection: $store.selectedImageID,
                          sortOrder: $sortOrder) {
                    TableColumn(dockerTableHeader("Repository:Tag", theme: store.theme),
                               sortUsing: primaryTagComparator) { image in
                        HStack(spacing: 5) {
                            Text(image.primaryTag)
                                .lineLimit(1)
                            if image.isDangling {
                                DockerBadge(text: "dangling", tone: .warning, theme: store.theme)
                            }
                        }
                    }
                    .width(min: 150, ideal: 190, max: 260)
                    TableColumn(dockerTableHeader("ID", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerImage.shortID)) { image in
                        Text(image.shortID).font(.callout.monospaced())
                    }
                    .width(min: 82, ideal: 92, max: 110)
                    TableColumn(dockerTableHeader("Size", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerImage.sizeBytes)) { image in
                        Text(DockerFormatting.spacedSize(image.size))
                            .font(.callout.monospacedDigit())
                    }
                    .width(min: 58, ideal: 70, max: 90)
                    TableColumn(dockerTableHeader("Containers", theme: store.theme),
                               sortUsing: KeyPathComparator(\DockerImage.containers)) { image in
                        Text("\(image.containers)").font(.callout.monospacedDigit())
                    }
                    .width(min: 72, ideal: 82, max: 100)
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
                    columnTitles: ["Repository:Tag", "ID", "Size", "Containers"],
                    sortOrder: sortOrder,
                    keyPaths: [\DockerImage.primaryTag, \DockerImage.shortID,
                               \DockerImage.sizeBytes, \DockerImage.containers]))
                .onChange(of: store.filteredImages.map(\.id)) { _, visibleIDs in
                    if let selected = store.selectedImageID,
                       visibleIDs.contains(selected) == false {
                        store.selectedImageID = nil
                    }
                }
                .contextMenu(forSelectionType: String.self) { ids in
                    if let id = ids.first, let image = store.images.first(where: { $0.id == id }) {
                        Button("Tag image…") { store.tagImage(image) }
                        Button("Push image…") { store.pushImage(image) }
                            .disabled(image.isDangling)
                        Button("Save image archive…") { store.saveImage(image) }
                        Divider()
                        Button("Remove image", role: .destructive) { store.removeImage(image) }
                        Button("Copy image ID") { store.copyToPasteboard(image.id) }
                    }
                } primaryAction: { _ in }
                }
            }
        }
        .background(store.theme.background)
    }

    private var sortedImages: [DockerImage] {
        store.filteredImages.sorted(using: sortOrder)
    }

}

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
                    .padding(.trailing, MakiDesign.Spacing.comfortable)
            }
            .frame(height: 30)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .frame(maxWidth: .infinity)
            .background(store.theme.surface)
            Divider().overlay(store.theme.border)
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
                    .padding(.trailing, MakiDesign.Spacing.comfortable)
            }
            .frame(height: 30)
            .padding(.horizontal, MakiDesign.Spacing.loose)
            .frame(maxWidth: .infinity)
            .background(store.theme.surface)
            Divider().overlay(store.theme.border)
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

struct DockerCleanupView: View {
    @Bindable var store: DockerStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 12)],
                          spacing: 12) {
                    DockerCleanupCard(store: store, mode: .containers,
                                      category: store.diskUsage.containers)
                    DockerCleanupCard(store: store, mode: .images,
                                      category: store.diskUsage.images)
                    DockerCleanupCard(store: store, mode: .volumes,
                                      category: store.diskUsage.volumes)
                    DockerCleanupCard(store: store, mode: .networks,
                                      category: networkCategory)
                    DockerCleanupCard(store: store, mode: .buildCache,
                                      category: store.diskUsage.buildCache)
                }
                DockerCleanupSummaryActions(store: store)
            }
            .padding(MakiDesign.Spacing.loose)
        }
        .background(store.theme.background)
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Cleanup")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(store.theme.text)
                Text("Reclaimable \(DockerFormatting.size(store.diskUsage.reclaimableBytes)) of \(DockerFormatting.size(store.diskUsage.totalBytes))")
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
            }
            Spacer()
            if store.isActionRunning {
                ProgressView().controlSize(.small)
                Text(store.actionLabel)
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
                    .lineLimit(1)
            } else if let message = store.actionMessage {
                Label(message, systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
                    .lineLimit(2)
            }
            if store.isRefreshing { ProgressView().controlSize(.small) }
            Button("Refresh") { store.refreshNow() }
        }
    }

    private var networkCategory: DockerDiskUsageCategory {
        let unused = store.networks.filter { $0.isUsed == false && $0.isBuiltIn == false }.count
        return DockerDiskUsageCategory(
            title: "Networks",
            total: store.networks.count,
            active: store.networks.count - unused,
            size: "—",
            bytes: 0,
            reclaimable: unused == 0 ? "0" : "\(unused)",
            reclaimableBytes: 0
        )
    }

}

private struct DockerPrunePreviewGroup: Identifiable {
    let title: String
    let items: [String]
    var note: String? = nil

    var id: String { title }
}

struct DockerCleanupSummaryActions: View {
    @Bindable var store: DockerStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cleanup summary")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(store.theme.text)
            DockerKeyValue(items: [
                ("Images", store.diskUsage.images.size),
                ("Containers", store.diskUsage.containers.size),
                ("Volumes", store.diskUsage.volumes.size),
                ("Build cache", store.diskUsage.buildCache.size),
            ], store: store)
            HStack(alignment: .top, spacing: 12) {
                pruneColumn(title: "Prune",
                            reclaim: store.prunePlan.estimatedSize(for: .basic),
                            detail: "Dangling images, unused build cache, stopped containers and unused networks. Volumes are kept.",
                            isDestructive: false) {
                    store.prune(.basic)
                }
                pruneColumn(title: "Prune all",
                            reclaim: store.prunePlan.estimatedSize(for: .all),
                            detail: "Also removes every unused image and unused volumes, including named volumes.",
                            isDestructive: true) {
                    store.prune(.all)
                }
            }
            .disabled(store.isActionRunning)
        }
        .padding(MakiDesign.Spacing.comfortable)
        .background(store.theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.card).stroke(store.theme.border.opacity(0.5))
        }
    }

    private func pruneColumn(title: String,
                             reclaim: String,
                             detail: String,
                             isDestructive: Bool,
                             action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(store.theme.text)
            Text("Reclaimable")
                .font(.caption)
                .foregroundStyle(store.theme.subtext)
            Text(reclaim)
                .font(.title2.monospacedDigit())
                .foregroundStyle(store.theme.warning)
            Text(detail)
                .font(.caption)
                .foregroundStyle(store.theme.subtext)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(title, role: isDestructive ? .destructive : nil, action: action)
                .buttonStyle(.borderedProminent)
                .tint(isDestructive ? store.theme.warning : store.theme.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(MakiDesign.Spacing.comfortable)
        .background(store.theme.background.opacity(0.5), in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.row).stroke(store.theme.border.opacity(0.4))
        }
    }
}

struct DockerCleanupPreviewView: View {
    @Bindable var store: DockerStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                detailHeader(title: "Removal preview",
                             subtitle: "Resources eligible for each prune scope",
                             icon: "trash")
                Text("Docker may refine the build-cache selection when pruning.")
                    .font(.callout)
                    .foregroundStyle(store.theme.subtext)
                pruneScope(title: "Prune",
                           estimate: store.prunePlan.estimatedSize(for: .basic),
                           accent: store.theme.accent,
                           lines: store.prunePlan.lines(for: .basic),
                           resources: standardPruneResources)
                pruneScope(title: "Prune all",
                           estimate: store.prunePlan.estimatedSize(for: .all),
                           accent: store.theme.warning,
                           lines: store.prunePlan.lines(for: .all),
                           resources: allPruneResources)
            }
            .padding(MakiDesign.Spacing.loose)
        }
        .background(store.theme.background)
    }

    private var standardPruneResources: [DockerPrunePreviewGroup] {
        let plan = store.prunePlan
        return [
            DockerPrunePreviewGroup(title: "Containers",
                                    items: plan.stoppedContainers.map { "\($0.name) · \($0.state.label)" }),
            DockerPrunePreviewGroup(title: "Images · dangling",
                                    items: plan.danglingImages.map { "\($0.primaryTag) · \(DockerFormatting.spacedSize($0.size))" }),
            DockerPrunePreviewGroup(title: "Volumes · anonymous",
                                    items: plan.unusedVolumes.filter(\.isAnonymous).map(\.name)),
            DockerPrunePreviewGroup(title: "Networks",
                                    items: plan.unusedNetworks.map(\.name),
                                    note: "Same eligible networks as Prune all."),
            DockerPrunePreviewGroup(title: "Build cache · dangling",
                                    items: [],
                                    note: "Docker selects dangling cache records at execution; this inventory cannot identify that exact subset.")
        ]
    }

    private var allPruneResources: [DockerPrunePreviewGroup] {
        let plan = store.prunePlan
        let cacheItems = plan.buildCache.items.filter { $0.inUse == false }
        return [
            DockerPrunePreviewGroup(title: "Containers",
                                    items: plan.stoppedContainers.map { "\($0.name) · \($0.state.label)" },
                                    note: "Same stopped containers as Prune."),
            DockerPrunePreviewGroup(title: "Images · unused",
                                    items: plan.unusedImages.map { "\($0.primaryTag) · \(DockerFormatting.spacedSize($0.size))" }),
            DockerPrunePreviewGroup(title: "Volumes · unused",
                                    items: plan.unusedVolumes.map { volume in
                                        "\(volume.name) · \(volume.isAnonymous ? "anonymous" : "named")"
                                    }),
            DockerPrunePreviewGroup(title: "Networks",
                                    items: plan.unusedNetworks.map(\.name),
                                    note: "Same eligible networks as Prune."),
            DockerPrunePreviewGroup(title: "Build cache · unused",
                                    items: cacheItems.map { "\($0.name) · \(DockerFormatting.spacedSize($0.size))" })
        ]
    }

    private func pruneScope(title: String,
                            estimate: String,
                            accent: Color,
                            lines: [DockerPruneLine],
                            resources: [DockerPrunePreviewGroup]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(accent)
                Spacer(minLength: 6)
                Text("≈ \(estimate)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(store.theme.subtext)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(lines, id: \.title) { line in
                    HStack {
                        Text(line.title)
                            .font(.callout)
                            .foregroundStyle(store.theme.text)
                        Spacer()
                        Text("\(line.count) · \(DockerFormatting.size(line.bytes))")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(store.theme.subtext)
                    }
                }
            }
            ForEach(resources) { resource in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(resource.title)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(store.theme.text)
                        Spacer()
                        Text("\(resource.items.count)")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(accent)
                    }
                    if let note = resource.note {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(store.theme.subtext)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if resource.items.isEmpty {
                        if resource.note == nil {
                            Text("None").font(.caption).foregroundStyle(store.theme.subtext)
                        }
                    } else {
                        ForEach(resource.items, id: \.self) { item in
                            Text(item)
                                .font(.caption.monospaced())
                                .foregroundStyle(store.theme.subtext)
                                .lineLimit(1)
                                .help(item)
                        }
                    }
                }
                .padding(MakiDesign.Spacing.comfortable)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(store.theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row))
                .overlay {
                    RoundedRectangle(cornerRadius: MakiDesign.Radius.row).stroke(accent.opacity(0.3))
                }
            }
        }
        .padding(MakiDesign.Spacing.comfortable)
        .background(accent.opacity(0.07), in: RoundedRectangle(cornerRadius: MakiDesign.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.card).stroke(accent.opacity(0.22))
        }
    }
}

struct DockerCleanupCard: View {
    @Bindable var store: DockerStore
    let mode: DockerPruneMode
    let category: DockerDiskUsageCategory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: mode.icon)
                    .foregroundStyle(store.theme.accent)
                Text(category.title.isEmpty ? mode.title : category.title)
                    .font(.system(size: 14, weight: .semibold))
                Spacer()
            }
            Text("\(category.total) items · \(category.active) in use")
                .font(.callout)
                .foregroundStyle(store.theme.subtext)
            HStack {
                Text(category.size)
                    .font(.title2.monospacedDigit())
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("reclaim \(store.prunePlan.estimatedSize(for: mode, all: false))")
                    if store.prunePlan.estimatedBytes(for: mode, all: false)
                        != store.prunePlan.estimatedBytes(for: mode, all: true) {
                        Text("Prune all: \(store.prunePlan.estimatedSize(for: mode, all: true))")
                            .font(.caption)
                            .foregroundStyle(store.theme.subtext)
                    }
                }
                .font(.callout)
                .foregroundStyle(store.theme.warning)
            }
            HStack(spacing: 6) {
                Button("Prune") { store.prune(mode, all: false) }
                    .buttonStyle(.bordered)
                Button("Prune all", role: .destructive) {
                    store.prune(mode, all: true)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.small)
            .disabled(store.isActionRunning)
        }
        .padding(MakiDesign.Spacing.comfortable)
        .background(store.theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.row))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.row).stroke(store.theme.border.opacity(0.5))
        }
    }
}

private extension DockerPruneMode {
    var icon: String {
        switch self {
        case .basic, .all: return "trash"
        case .containers: return "shippingbox"
        case .images: return "square.stack.3d.up"
        case .volumes: return "externaldrive"
        case .networks: return "network"
        case .buildCache: return "hammer"
        }
    }
}

struct DockerDetailPane: View {
    @Bindable var store: DockerStore

    var body: some View {
        Group {
            switch store.section {
            case .containers:
                if let container = store.selectedContainer {
                    DockerContainerDetailView(store: store, container: container)
                } else {
                    placeholder("Select a container", icon: "shippingbox")
                }
            case .images:
                if let image = store.selectedImage {
                    DockerImageDetailView(store: store, image: image)
                } else {
                    placeholder("Select an image", icon: "square.stack.3d.up")
                }
            case .volumes:
                if let volume = store.selectedVolume {
                    DockerVolumeDetailView(store: store, volume: volume)
                } else {
                    placeholder("Select a volume", icon: "externaldrive")
                }
            case .networks:
                if let network = store.selectedNetwork {
                    DockerNetworkDetailView(store: store, network: network)
                } else {
                    placeholder("Select a network", icon: "network")
                }
            case .cleanup:
                DockerCleanupDetailView(store: store)
            }
        }
        .background(store.theme.background)
    }

    private func placeholder(_ title: String, icon: String) -> some View {
        DockerEmptyView(icon: icon, title: title,
                        detail: "Choose an item in the list to see its details.")
    }
}

struct DockerImageDetailView: View {
    @Bindable var store: DockerStore
    let image: DockerImage

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                detailHeader(title: image.primaryTag,
                             subtitle: image.shortID,
                             icon: "square.stack.3d.up")
                DockerKeyValue(items: [
                    ("Repository", image.primaryTag),
                    ("Image ID", image.id),
                    ("Size", DockerFormatting.spacedSize(image.size)),
                    ("Unique size", DockerFormatting.spacedSize(image.uniqueSize ?? "—")),
                    ("Created", image.createdAt),
                    ("Containers", "\(image.containers)"),
                    ("Dangling", image.isDangling ? "yes" : "no"),
                ], store: store)
                if image.repoTags.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tags").font(.callout).foregroundStyle(store.theme.subtext)
                        ForEach(image.repoTags, id: \.self) { tag in
                            Text(tag).font(.callout.monospaced())
                        }
                    }
                }
                HStack {
                    Button("Remove image", role: .destructive) { store.removeImage(image) }
                    Button("Copy ID") { store.copyToPasteboard(image.id) }
                }
            }
            .padding(MakiDesign.Spacing.loose)
        }
    }
}

struct DockerVolumeDetailView: View {
    @Bindable var store: DockerStore
    let volume: DockerVolume

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                detailHeader(title: volume.name,
                             subtitle: volume.driver,
                             icon: "externaldrive")
                DockerKeyValue(items: [
                    ("Name", volume.name),
                    ("Driver", volume.driver),
                    ("Scope", volume.scope),
                    ("Size", DockerFormatting.spacedSize(volume.size ?? "—")),
                    ("In use", volume.isUsed ? "yes" : "no"),
                    ("Compose project", volume.composeProject ?? "—"),
                    ("Mountpoint", volume.mountpoint),
                ], store: store)
                HStack {
                    Button("Remove volume", role: .destructive) { store.removeVolume(volume) }
                        .disabled(volume.isUsed)
                    Button("Copy name") { store.copyToPasteboard(volume.name) }
                }
            }
            .padding(MakiDesign.Spacing.loose)
        }
    }
}

struct DockerNetworkDetailView: View {
    @Bindable var store: DockerStore
    let network: DockerNetwork

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                detailHeader(title: network.name,
                             subtitle: network.driver,
                             icon: "network")
                DockerKeyValue(items: [
                    ("Name", network.name),
                    ("ID", network.id),
                    ("Driver", network.driver),
                    ("Scope", network.scope),
                    ("Subnet", network.subnet ?? "—"),
                    ("Gateway", network.gateway ?? "—"),
                    ("Internal", network.internalNetwork ? "yes" : "no"),
                    ("Compose project", network.composeProject ?? "—"),
                    ("Containers", "\(network.containers.count)"),
                ], store: store)
                if network.containers.isEmpty == false {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Connected containers")
                            .font(.callout)
                            .foregroundStyle(store.theme.subtext)
                        ForEach(network.containers) { container in
                            HStack {
                                Text(container.name).font(.callout)
                                Spacer()
                                Text(container.ipv4 ?? "—")
                                    .font(.callout.monospaced())
                                    .foregroundStyle(store.theme.subtext)
                                Button("Disconnect") {
                                    store.disconnectContainer(container, from: network)
                                }
                                .buttonStyle(.borderless)
                                .disabled(network.name == "host" || network.name == "none")
                            }
                        }
                    }
                }
                HStack {
                    Button("Remove network", role: .destructive) { store.removeNetwork(network) }
                        .disabled(network.isUsed || network.isBuiltIn)
                    Button("Copy ID") { store.copyToPasteboard(network.id) }
                }
            }
            .padding(MakiDesign.Spacing.loose)
        }
    }
}

struct DockerCleanupDetailView: View {
    @Bindable var store: DockerStore

    var body: some View {
        DockerCleanupPreviewView(store: store)
    }
}

@ViewBuilder
func detailHeader(title: String, subtitle: String, icon: String) -> some View {
    HStack(spacing: 10) {
        Image(systemName: icon)
            .font(.title)
            .foregroundStyle(.secondary)
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title2.weight(.semibold))
            Text(subtitle).font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct DockerKeyValue: View {
    let items: [(String, String)]
    let store: DockerStore

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { entry in
                HStack(alignment: .top, spacing: 10) {
                    Text(entry.element.0)
                        .font(.callout)
                        .foregroundStyle(store.theme.subtext)
                        .frame(width: 132, alignment: .leading)
                    Text(entry.element.1)
                        .font(.callout)
                        .foregroundStyle(store.theme.text)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                Divider().overlay(store.theme.border.opacity(0.4))
            }
        }
    }
}
