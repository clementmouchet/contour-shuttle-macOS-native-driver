import Foundation

@MainActor
final class PresetEditBroker {
    private struct Turn {
        let id = UUID()
        var response = PresetEditResponse(stage: .readingPresets, finished: false)
        var task: Task<Void, Never>?
    }

    private let driver: SettingsDriver
    private var listener: PresetEditListener?
    private var turns: [UUID: Turn] = [:]

    init(driver: SettingsDriver) throws {
        self.driver = driver
        listener = try PresetEditListener { [weak self] request, reply in
            Task { @MainActor in
                reply(self?.handle(request) ?? PresetEditResponse(error: PresetEditConnectionError.unavailable.localizedDescription))
            }
        }
    }

    func stop() {
        for sessionID in Array(turns.keys) { cancel(sessionID) }
        listener = nil
    }

    private func handle(_ request: PresetEditRequest) -> PresetEditResponse {
        do {
            switch request {
            case .prepare(let proposal):
                return .init(review: try driver.preparePresetEdit(proposal))
            case .apply(let id):
                return .init(receipt: try driver.applyPresetEdit(id))
            case .discard(let id):
                driver.discardPresetEdit(id)
                return .init()
            case .plan(let sessionID, let messages):
                return try beginTurn(sessionID, messages: messages)
            case .poll(let sessionID):
                return turns[sessionID]?.response ?? .init(error: String(localized: "This preset editing session has ended."))
            case .cancel(let sessionID):
                cancel(sessionID)
                return .init()
            }
        } catch PresetEditTransactionError.changedMappings {
            return .init(error: PresetEditTransactionError.changedMappings.localizedDescription, stale: true)
        } catch {
            return .init(error: error.localizedDescription)
        }
    }

    private func beginTurn(_ sessionID: UUID, messages: [PresetEditMessage]) throws -> PresetEditResponse {
        guard messages.last?.role == .user, messages.last?.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            throw DraftModelError.invalidResponse
        }
        cancel(sessionID)
        let turn = Turn()
        turns[sessionID] = turn
        let snapshot = driver.settings
        turns[sessionID]?.task = Task { [weak self] in
            guard let self else { return }
            let outcome: PresetEditResponse
            do {
                self.advance(.planning, sessionID: sessionID, turnID: turn.id)
                let plan = try await PresetEditPlanner.plan(messages: messages, settings: snapshot, progress: { [weak self] stage in
                    await self?.advance(stage, sessionID: sessionID, turnID: turn.id)
                }, connectedModels: self.driver.devices.map(\.model))
                try Task.checkCancellation()
                switch plan {
                case .proposal(let proposal):
                    guard snapshot == self.driver.settings else { throw PresetEditTransactionError.changedMappings }
                    self.advance(.reviewing, sessionID: sessionID, turnID: turn.id)
                    outcome = .init(review: try self.driver.preparePresetEdit(proposal, verifiedShortcuts: true,
                                                                             usesRequestedNotesOnly: true))
                case .transfer(let proposal, let transfers):
                    guard snapshot == self.driver.settings else { throw PresetEditTransactionError.changedMappings }
                    self.advance(.reviewing, sessionID: sessionID, turnID: turn.id)
                    outcome = .init(review: try self.driver.preparePresetEdit(proposal, verifiedShortcuts: true,
                                                                             physicalTransfers: transfers,
                                                                             usesRequestedNotesOnly: true))
                case .reply(let text, let shortcuts):
                    outcome = .init(message: Self.reply(text, shortcuts: shortcuts), shortcuts: shortcuts.isEmpty ? nil : shortcuts)
                }
            } catch {
                if Task.isCancelled { return }
                outcome = .init(error: error.localizedDescription)
            }
            guard self.turns[sessionID]?.id == turn.id else {
                if let review = outcome.review { self.driver.discardPresetEdit(review.id) }
                return
            }
            self.turns[sessionID]?.response = outcome
            self.turns[sessionID]?.task = nil
        }
        return turn.response
    }

    private func advance(_ stage: PresetEditStage, sessionID: UUID, turnID: UUID) {
        guard turns[sessionID]?.id == turnID else { return }
        turns[sessionID]?.response.stage = stage
    }

    private func cancel(_ sessionID: UUID) {
        guard let turn = turns.removeValue(forKey: sessionID) else { return }
        turn.task?.cancel()
        if let review = turn.response.review { driver.discardPresetEdit(review.id) }
    }

    private static func reply(_ text: String?, shortcuts: [AppShortcutMatch]) -> String {
        let sources = shortcuts.enumerated().map { index, match in
            let location = match.menuPath?.joined(separator: " › ") ?? match.source.title
            return "\(index + 1). \(match.command) · \(match.shortcut.label) · \(location)"
        }
        return ([text].compactMap { $0 } + sources).joined(separator: "\n")
    }
}
