import Foundation

final class ShuttleMacroRunner {
    private struct Run {
        let token: UUID
        var pendingStep: DispatchWorkItem?
    }

    private let enqueue: (Int, DispatchWorkItem) -> Void
    private var runs: [UInt64: Run] = [:]
    private var nextGroups: [UInt64: [String: Int]] = [:]

    init(enqueue: @escaping (Int, DispatchWorkItem) -> Void = { delay, work in
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay), execute: work)
    }) {
        self.enqueue = enqueue
    }

    func run(_ macro: VendorMacro, on deviceID: UInt64, canPerform: (BindingAction) -> Bool,
             performStep: @escaping (BindingAction) -> Bool) {
        guard !macro.groups.isEmpty else { return }
        let index = (nextGroups[deviceID]?[macro.id] ?? 0) % macro.groups.count
        let steps = macro.groups[index]
        guard steps.allSatisfy({ step in
            !step.action.isAssigned || (step.action.kind != .macro && canPerform(step.action))
        }) else { return }

        nextGroups[deviceID, default: [:]][macro.id] = (index + 1) % macro.groups.count
        cancel(on: deviceID)
        let token = UUID()
        runs[deviceID] = Run(token: token)
        schedule(steps, index: 0, iteration: 0, deviceID: deviceID, token: token, performStep: performStep)
    }

    func cancel(on deviceID: UInt64) {
        runs.removeValue(forKey: deviceID)?.pendingStep?.cancel()
    }

    func cancelAll() {
        runs.values.forEach { $0.pendingStep?.cancel() }
        runs.removeAll()
    }

    func resetGroups(on deviceID: UInt64) {
        nextGroups.removeValue(forKey: deviceID)
    }

    func resetGroups() {
        nextGroups.removeAll()
    }

    private func schedule(_ steps: [MacroStep], index: Int, iteration: Int, deviceID: UInt64,
                          token: UUID, performStep: @escaping (BindingAction) -> Bool) {
        guard runs[deviceID]?.token == token else { return }
        guard index < steps.count else {
            cancel(on: deviceID)
            return
        }
        let step = steps[index]
        let actions = step.action.canRepeat ? max(step.action.legacyRepeatCount ?? 1, 1) : 1
        let delay = iteration == 0 ? step.delayMilliseconds ?? 0 : (step.action.legacyRepeatDelay ?? 0) / actions
        let boundedDelay = min(max(delay, 0), Int(Int32.max))
        let work = DispatchWorkItem { [weak self] in
            guard let self, runs[deviceID]?.token == token else { return }
            guard performStep(step.action) else {
                if runs[deviceID]?.token == token { cancel(on: deviceID) }
                return
            }
            if iteration + 1 < actions {
                schedule(steps, index: index, iteration: iteration + 1, deviceID: deviceID,
                         token: token, performStep: performStep)
            } else {
                schedule(steps, index: index + 1, iteration: 0, deviceID: deviceID,
                         token: token, performStep: performStep)
            }
        }
        runs[deviceID]?.pendingStep = work
        enqueue(boundedDelay, work)
    }
}
