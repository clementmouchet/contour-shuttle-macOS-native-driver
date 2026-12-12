import Foundation

final class SettingsHistory {
    private struct Change {
        let name: String
        let original: Any
        var coalescingKey: AnyHashable?
        let undo: () throws -> Void
        let redo: () throws -> Void
    }

    private static let limit = 100
    private var past: [Change] = []
    private var future: [Change] = []

    var undoName: String? { past.last?.name }
    var redoName: String? { future.last?.name }

    func record<Value: Equatable>(
        _ name: String, from previous: Value, to value: Value,
        coalescingKey: AnyHashable? = nil, apply: @escaping (Value) throws -> Void
    ) {
        guard previous != value else { return }
        let original: Value
        if let coalescingKey, let last = past.last, last.coalescingKey == coalescingKey,
           let initial = last.original as? Value {
            original = initial
            past.removeLast()
        } else {
            original = previous
            finishCoalescing()
        }
        future.removeAll()
        guard original != value else { return }

        past.append(Change(
            name: name, original: original, coalescingKey: coalescingKey,
            undo: { try apply(original) }, redo: { try apply(value) }
        ))
        if past.count > Self.limit { past.removeFirst() }
    }

    func finishCoalescing() {
        guard !past.isEmpty else { return }
        past[past.count - 1].coalescingKey = nil
    }

    func discardRedo() {
        future.removeAll()
    }

    func undo() throws {
        finishCoalescing()
        guard let change = past.last else { return }
        try change.undo()
        past.removeLast()
        future.append(change)
    }

    func redo() throws {
        finishCoalescing()
        guard let change = future.last else { return }
        try change.redo()
        future.removeLast()
        past.append(change)
    }
}
