import AppKit
import Foundation
import MakiDockerCore
import MakiShared
import Observation

extension DockerStore {
    // MARK: - Reading

    func refreshNow() {
        Task { await refreshAll(queueIfBusy: true) }
    }

    func refreshAll(queueIfBusy: Bool = false) async {
        guard let reader else { return }
        guard isRefreshing == false else {
            if queueIfBusy { refreshRequests.request() }
            return
        }
        generation += 1
        let currentGeneration = generation
        isRefreshing = true
        defer {
            isRefreshing = false
            if refreshRequests.takePendingRequest() {
                Task { @MainActor [weak self] in
                    await self?.refreshAll(queueIfBusy: true)
                }
            }
        }

        var firstError: String?
        var refreshedImages: [DockerImage]?
        var refreshedVolumes: [DockerVolume]?
        var refreshedNetworks: [DockerNetwork]?

        do {
            let list = try await reader.containers()
            guard currentGeneration == generation else { return }
            let previous = containers
            containers = list
            groups = DockerGrouping.groups(list)
            let newGroupIDs = Set(groups.map(\.id)).subtracting(knownGroupIDs)
            expandedGroups.formUnion(newGroupIDs)
            knownGroupIDs.formUnion(newGroupIDs)
            reconcileContainerSelection(previous: previous)
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if let firstError, containers.isEmpty, isConnectionFailure(firstError) {
            // One daemon failure would make the next four commands wait for
            // their own timeout. Stop here and show the actionable banner.
            lastError = firstError
            connection = .failed(firstError)
            updateRefreshLoop()
            return
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.images()
            guard currentGeneration == generation else { return }
            refreshedImages = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.volumes()
            guard currentGeneration == generation else { return }
            refreshedVolumes = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let list = try await reader.networks()
            guard currentGeneration == generation else { return }
            refreshedNetworks = list
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        if Task.isCancelled { return }
        do {
            let disk = try await reader.diskUsage()
            guard currentGeneration == generation else { return }
            diskUsage = disk
            if let listedImages = refreshedImages {
                refreshedImages = DockerJSON.mergingDiskUsage(listedImages, with: disk)
            }
            if let listedVolumes = refreshedVolumes {
                refreshedVolumes = DockerJSON.mergingDiskUsage(listedVolumes, with: disk)
            }
        } catch {
            firstError = firstError ?? error.localizedDescription
        }

        guard currentGeneration == generation else { return }
        if let refreshedImages {
            images = refreshedImages
        }
        if let refreshedVolumes {
            volumes = refreshedVolumes
        }
        if let refreshedNetworks {
            networks = refreshedNetworks
        }
        if let firstError {
            lastError = firstError
            if containers.isEmpty && images.isEmpty && volumes.isEmpty && networks.isEmpty {
                connection = .failed(firstError)
            }
        } else {
            lastUpdated = Date()
            lastError = nil
            if case let .ready(version) = connection {
                connection = .ready(version: version)
            } else {
                connection = .ready(version: "")
            }
        }
        reconcileImageSelection()
        reconcileVolumeSelection()
        reconcileNetworkSelection()
        updateRefreshLoop()
    }

    private func isConnectionFailure(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("cannot connect")
            || text.contains("failed to connect")
            || text.contains("is the docker daemon running")
            || text.contains("connection refused")
            || text.contains("dial unix")
            || text.contains("no such file or directory")
    }

    /// Follows a recreated container to its new ID (same name) and drops
    /// selections whose container is gone.
    private func reconcileContainerSelection(previous: [DockerContainer]) {
        selectedContainerIDs = DockerContainerSelection.resolve(
            selectedContainerIDs, previous: previous, current: containers
        )
        if let selectedContainerID {
            self.selectedContainerID = DockerContainerSelection.resolve(
                selectedContainerID, previous: previous, current: containers
            )
        }
    }

    private func reconcileImageSelection() {
        guard let selectedImageID else { return }
        if images.contains(where: { $0.id == selectedImageID }) == false {
            self.selectedImageID = nil
        }
    }

    private func reconcileVolumeSelection() {
        guard let selectedVolumeID else { return }
        if volumes.contains(where: { $0.id == selectedVolumeID }) == false {
            self.selectedVolumeID = nil
        }
    }

    private func reconcileNetworkSelection() {
        guard let selectedNetworkID else { return }
        if networks.contains(where: { $0.id == selectedNetworkID }) == false {
            self.selectedNetworkID = nil
        }
    }

    /// A Compose group is expanded the first time it is discovered; after that
    /// the user's choice is kept, so a group the user closed stays closed.
    func isGroupCollapsed(_ id: String) -> Bool {
        expandedGroups.contains(id) == false
    }

    func toggleGroup(_ id: String) {
        if expandedGroups.contains(id) {
            expandedGroups.remove(id)
        } else {
            expandedGroups.insert(id)
        }
    }
}
