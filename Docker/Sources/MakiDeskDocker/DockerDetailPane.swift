import MakiShared
import SwiftUI
import MakiDockerCore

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
