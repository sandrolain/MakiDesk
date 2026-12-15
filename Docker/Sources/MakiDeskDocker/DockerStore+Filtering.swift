import AppKit
import Foundation
import MakiDockerCore
import MakiShared
import Observation

extension DockerStore {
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
}
