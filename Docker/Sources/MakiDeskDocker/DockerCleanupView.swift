import MakiShared
import SwiftUI
import MakiDockerCore

struct DockerCleanupView: View {
    @Bindable var store: DockerStore

    var body: some View {
        VStack(spacing: 0) {
            DockerSectionHeader(
                title: "Cleanup",
                subtitle: "Reclaimable \(DockerFormatting.size(store.diskUsage.reclaimableBytes)) of \(DockerFormatting.size(store.diskUsage.totalBytes))",
                store: store
            )
            ScrollView {
                VStack(alignment: .leading, spacing: MakiDesign.Spacing.loose) {
                    if store.isActionRunning == false, let message = store.actionMessage {
                        Label(message, systemImage: "checkmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(store.theme.success)
                            .lineLimit(2)
                    }
                    // One card per row: the five cards are an odd number, and a full-width
                    // row keeps them the same height with or without the prune-all line.
                    LazyVGrid(columns: [GridItem(.flexible())],
                              spacing: MakiDesign.Spacing.comfortable) {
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
        }
        .background(store.theme.background)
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
        VStack(alignment: .leading, spacing: MakiDesign.Spacing.regular) {
            HStack(spacing: MakiDesign.Spacing.regular) {
                Image(systemName: mode.icon)
                    .foregroundStyle(store.theme.accent)
                    .frame(width: 18)
                Text(category.title.isEmpty ? mode.title : category.title)
                    .font(.system(size: MakiDesign.contentFontSize, weight: .semibold))
                    .foregroundStyle(store.theme.text)
                Spacer()
            }
            Text("\(category.total) items · \(category.active) in use")
                .font(.callout)
                .foregroundStyle(store.theme.subtext)
            HStack {
                Text(category.size)
                    .font(.title2.monospacedDigit())
                    .foregroundStyle(store.theme.text)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("reclaim \(store.prunePlan.estimatedSize(for: mode, all: false))")
                    // Always laid out, hidden when equal, so every card keeps the same height.
                    let differs = store.prunePlan.estimatedBytes(for: mode, all: false)
                        != store.prunePlan.estimatedBytes(for: mode, all: true)
                    Text("Prune all: \(store.prunePlan.estimatedSize(for: mode, all: true))")
                        .font(.caption)
                        .foregroundStyle(store.theme.subtext)
                        .opacity(differs ? 1 : 0)
                        .accessibilityHidden(differs == false)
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
        .background(store.theme.surface, in: RoundedRectangle(cornerRadius: MakiDesign.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: MakiDesign.Radius.card).stroke(store.theme.border.opacity(0.5))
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
