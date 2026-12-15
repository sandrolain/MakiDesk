import MakiShared
import SwiftUI
import MakiDockerCore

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
            }
            .dockerListToolbar(theme: store.theme)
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
