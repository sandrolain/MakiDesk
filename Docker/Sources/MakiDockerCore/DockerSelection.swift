import Foundation

/// Keeps a container selection attached to the same logical container across
/// inventory refreshes. Recreating a container (for example with
/// `docker compose up --force-recreate`) gives it a new ID but keeps its name,
/// so the name is the identity used to follow it.
public enum DockerContainerSelection {
    /// Returns the selected IDs that still refer to a container in `current`.
    /// An ID that vanished is replaced by the ID of a container with the same
    /// name, when one exists; otherwise it is dropped.
    public static func resolve(_ selected: Set<String>,
                               previous: [DockerContainer],
                               current: [DockerContainer]) -> Set<String> {
        let resolver = Resolver(previous: previous, current: current)
        return Set(selected.compactMap(resolver.resolve))
    }

    /// Single-ID variant of `resolve(_:previous:current:)`.
    public static func resolve(_ selected: String,
                               previous: [DockerContainer],
                               current: [DockerContainer]) -> String? {
        Resolver(previous: previous, current: current).resolve(selected)
    }

    private struct Resolver {
        let currentIDs: Set<String>
        let previousNames: [String: String]
        let currentIDsByName: [String: String]

        init(previous: [DockerContainer], current: [DockerContainer]) {
            currentIDs = Set(current.map(\.id))
            previousNames = Dictionary(previous.map { ($0.id, $0.name) },
                                       uniquingKeysWith: { first, _ in first })
            currentIDsByName = Dictionary(current.map { ($0.name, $0.id) },
                                          uniquingKeysWith: { first, _ in first })
        }

        func resolve(_ id: String) -> String? {
            if currentIDs.contains(id) { return id }
            guard let name = previousNames[id] else { return nil }
            return currentIDsByName[name]
        }
    }
}
