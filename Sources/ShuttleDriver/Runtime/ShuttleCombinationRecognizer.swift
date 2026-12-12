struct ShuttleCombinationRecognizer {
    typealias Instant = ContinuousClock.Instant

    enum Output: Equatable {
        case button(Int, pressed: Bool)
        case tap(Int)
        case combination(ShuttleCombination)
        case jog(Int, combination: ShuttleCombination?)
        case ring(Int, movement: ShuttleMovement?, transitions: [ShuttleCombination], zone: ShuttleCombination?)
    }

    private enum Press { case buffered, forwarded, consumed }

    private struct PendingMatch {
        let combination: ShuttleCombination
        let deadline: Instant?
    }

    static let overlapWindow: Duration = .milliseconds(120)
    private var held: [Int: Press] = [:]
    private var pending: PendingMatch?
    private var committedButtons: Set<Int>?
    private var ringZone: ShuttleCombination?

    var nextDeadline: Instant? { pending?.deadline }

    mutating func advance(to time: Instant) -> [Output] {
        guard let pending, let deadline = pending.deadline, deadline <= time else { return [] }
        return [commit(pending.combination)]
    }

    mutating func receive(_ report: ShuttleInputReport, ringPosition: Int, configured: Set<ShuttleCombination>,
                          at time: Instant) -> [Output] {
        var outputs = advance(to: time)
        let released = Set(held.keys).subtracting(report.buttons)
        var individualPresses: [Output] = []
        var pressedAny = false
        for input in report.inputs {
            guard case .button(let number, true) = input, held[number] == nil else { continue }
            pressedAny = true
            let participates = configured.contains { $0.buttons.contains(number) }
            held[number] = participates ? .buffered : .forwarded
            if !participates { individualPresses.append(.button(number, pressed: true)) }
        }
        // A button held across a focus/profile reset remains in the physical snapshot.
        // Its original press belonged to the previous context.
        for number in report.buttons where held[number] == nil { held[number] = .forwarded }

        let canMatch = !report.buttons.isEmpty && report.buttons.allSatisfy { held[$0] != .forwarded }
        let wheels = wheelOutputs(for: report, ringPosition: ringPosition, canMatch: canMatch, configured: configured)
        let wheelMatched = wheels.contains { output in
            switch output {
            case .jog(_, let match): match != nil
            case .ring(_, _, let transitions, let zone): !transitions.isEmpty || zone != nil
            default: false
            }
        }

        if wheelMatched {
            pending = nil
            consume(report.buttons)
        } else if let pending, !released.isDisjoint(with: pending.combination.buttons) {
            outputs.append(commit(pending.combination))
        }
        if let committedButtons, !released.isDisjoint(with: committedButtons) { self.committedButtons = nil }
        for number in released.sorted() {
            switch held.removeValue(forKey: number) {
            case .buffered: outputs.append(.tap(number))
            case .forwarded: outputs.append(.button(number, pressed: false))
            case .consumed, nil: break
            }
        }
        outputs += individualPresses
        if pressedAny, canMatch, !wheelMatched, committedButtons == nil {
            outputs += resolveButtonChord(with: report.buttons, configured: configured, at: time)
        }
        outputs += wheels
        return outputs
    }

    private mutating func resolveButtonChord(with buttons: Set<Int>, configured: Set<ShuttleCombination>,
                                             at time: Instant) -> [Output] {
        let exact = ShuttleCombination(buttons: buttons)
        guard configured.contains(exact) else { return [] }

        if configured.contains(where: { $0.wheel != nil && buttons.isSubset(of: $0.buttons) }) {
            // Wait for release so a detent or ring movement can complete the wheel chord.
            pending = PendingMatch(combination: exact, deadline: nil)
        } else if configured.contains(where: {
            $0.wheel == nil && $0.buttons != buttons && buttons.isSubset(of: $0.buttons)
        }) {
            pending = PendingMatch(combination: exact, deadline: time.advanced(by: Self.overlapWindow))
        } else {
            return [commit(exact)]
        }
        return []
    }

    private mutating func wheelOutputs(for report: ShuttleInputReport, ringPosition: Int, canMatch: Bool,
                                       configured: Set<ShuttleCombination>) -> [Output] {
        func match(_ control: ShuttleControl) -> ShuttleCombination? {
            guard canMatch else { return nil }
            let combination = ShuttleCombination(buttons: report.buttons, wheel: control)
            return configured.contains(combination) ? combination : nil
        }

        var outputs: [Output] = []
        var position = ringPosition
        for input in report.inputs {
            switch input {
            case .jog(let delta) where delta != 0:
                outputs.append(.jog(delta, combination: match(.jog(delta.signum()))))
            case .shuttle(let reported) where reported != ringPosition:
                position = reported
            default: break
            }
        }
        if position != ringPosition {
            let movement = ShuttleMovement(from: ringPosition, to: position)
            let transitions = match(movement.control).map { [$0] } ?? movement.crossedControls.compactMap(match)
            let zone = match(.shuttle(position))
            outputs.append(.ring(position, movement: movement, transitions: transitions, zone: zone))
            ringZone = position != 0 ? zone : nil
        } else if position != 0 {
            let zone = match(.shuttle(position))
            if zone != ringZone {
                outputs.append(.ring(position, movement: nil, transitions: [], zone: zone))
                ringZone = zone
            }
        }
        return outputs
    }

    private mutating func commit(_ combination: ShuttleCombination) -> Output {
        pending = nil
        committedButtons = combination.buttons
        consume(combination.buttons)
        return .combination(combination)
    }

    private mutating func consume(_ buttons: Set<Int>) {
        for number in buttons where held[number] == .buffered { held[number] = .consumed }
    }
}
