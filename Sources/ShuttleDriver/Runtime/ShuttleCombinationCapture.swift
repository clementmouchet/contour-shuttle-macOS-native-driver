struct ShuttleCombinationCapture {
    private var held: Set<Int> = []
    private var lastRingMovement: ShuttleCombination?
    private(set) var combination: ShuttleCombination?

    mutating func receive(_ report: ShuttleInputReport, ringPosition: Int) {
        guard combination == nil else { return }

        if !held.isSubset(of: report.buttons) {
            if let lastRingMovement {
                combination = lastRingMovement
                return
            }
            if held.count >= 2 {
                combination = ShuttleCombination(buttons: held)
                return
            }
        }
        let previouslyHeld = held
        held.formIntersection(report.buttons)
        for input in report.inputs {
            if case .button(let number, true) = input { held.insert(number) }
        }
        if held != previouslyHeld { lastRingMovement = nil }
        guard !held.isEmpty, held == report.buttons else { return }

        for input in report.inputs {
            switch input {
            case .jog(let delta) where delta != 0:
                combination = ShuttleCombination(buttons: held, wheel: .jog(delta.signum()))
                return
            case .shuttle(let position) where position != ringPosition:
                lastRingMovement = ShuttleCombination(buttons: held, wheel: .shuttleTransition(from: ringPosition, to: position))
            default: break
            }
        }
    }
}
