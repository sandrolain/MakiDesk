import Foundation
import AppKit
import Observation
import MakiHomebrewCore

enum HomebrewSection: String, CaseIterable, Identifiable {
    case formulas
    case casks
    case unused
    case cleanup

    var id: String { rawValue }
    var title: String {
        switch self {
        case .formulas: "Formulae"
        case .casks: "Casks"
        case .unused: "Unused"
        case .cleanup: "Maintenance"
        }
    }
}

@MainActor
@Observable
final class HomebrewStore {
    var section: HomebrewSection = .unused
    var inventory = HomebrewInventory()
    var isRefreshing = false
    var isActionRunning = false
    var errorMessage: String?
    var statusMessage = ""

    private let reader = HomebrewReader()
    private var refreshTask: Task<Void, Never>?

    var candidates: [UnusedCandidate] {
        HomebrewAnalysis.candidates(inventory)
    }

    var outdatedFormulaCount: Int {
        inventory.formulas.filter(\.outdated).count
    }

    var outdatedCaskCount: Int {
        inventory.casks.filter(\.outdated).count
    }

    func start() {
        refreshNow()
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
    }

    func refreshNow() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            guard let self else { return }
            self.isRefreshing = true
            self.errorMessage = nil
            do {
                let result = try await reader.inventory()
                guard !Task.isCancelled else { return }
                self.inventory = result
                self.statusMessage = "Updated \(Self.shortTime(result.refreshedAt))"
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = error.localizedDescription
            }
            self.isRefreshing = false
        }
    }

    func uninstall(_ formula: HomebrewFormula) {
        runAction("Uninstall \(formula.name)") {
            try await self.reader.uninstallFormula(formula.name)
            await MainActor.run { self.refreshNow() }
        }
    }

    func uninstall(_ cask: HomebrewCask) {
        runAction("Uninstall \(cask.token)") {
            try await self.reader.uninstallCask(cask.token)
            await MainActor.run { self.refreshNow() }
        }
    }

    func upgrade(_ formula: HomebrewFormula) {
        runAction("Upgrade \(formula.name)") {
            try await self.reader.upgradeFormula(formula.name)
            await MainActor.run { self.refreshNow() }
        }
    }

    func upgrade(_ cask: HomebrewCask) {
        runAction("Upgrade \(cask.token)") {
            try await self.reader.upgradeCask(cask.token)
            await MainActor.run { self.refreshNow() }
        }
    }

    func cleanup() {
        runAction("Cleanup old downloads and cached versions") {
            try await self.reader.cleanup()
            await MainActor.run { self.refreshNow() }
        }
    }

    func autoremove() {
        runAction("Remove unused dependencies") {
            try await self.reader.autoremove()
            await MainActor.run { self.refreshNow() }
        }
    }

    func backup() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Brewfile"
        panel.allowedContentTypes = [.text]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        isActionRunning = true
        statusMessage = "Create Brewfile backup…"
        Task {
            do {
                try await reader.bundleDump(to: url)
                statusMessage = "Brewfile saved"
            } catch {
                errorMessage = error.localizedDescription
            }
            isActionRunning = false
        }
    }

    private func runAction(_ title: String, _ operation: @escaping @Sendable () async throws -> Void) {
        guard !isActionRunning else { return }
        isActionRunning = true
        errorMessage = nil
        statusMessage = "\(title)…"
        Task {
            do {
                try await operation()
                if statusMessage.hasSuffix("…") { statusMessage = "Done" }
            } catch {
                errorMessage = error.localizedDescription
            }
            isActionRunning = false
        }
    }

    private static func shortTime(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}
