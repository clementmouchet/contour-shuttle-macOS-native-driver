func testRepeatEligibility() throws {
    let shortcut = Shortcut.arrow(1)
    let timed = BindingAction(kind: .shortcut, shortcut: shortcut, repeatIntervalMilliseconds: 40)
    try expect(timed.repeatInterval(for: .button(1)) == 40 && timed.repeatInterval(for: .shuttle(-2)) == 40,
               "A custom cadence applies to held buttons and noncenter detents")
    for control: ShuttleControl in [.jog(-1), .shuttle(0), .shuttleTransition(from: 1, to: 0)] {
        try expect(timed.repeatInterval(for: control) == nil, "Momentary control \(control.key) fires without a repeat timer")
    }

    let held = BindingAction(kind: .shortcut, shortcut: shortcut, repeatIntervalMilliseconds: 40, legacyRepeatCount: -1)
    try expect(held.holdsShortcut && held.repeatInterval(for: .shuttle(2)) == nil,
               "A held key takes precedence over a stored custom cadence")
    let lock = BindingAction(kind: .mouse, repeatIntervalMilliseconds: 40, mouseAction: .rightClickLock)
    try expect(lock.repeatInterval(for: .button(1)) == nil, "A mouse lock toggles once per actuation")
}

func testScrollSpeedEligibility() throws {
    var scroll = BindingAction.shuttleScroll(direction: .up)
    let fastestSpeed = scroll.shuttleScrollSpeed(for: .shuttle(7))
    try expect(fastestSpeed != nil && scroll.shuttleScrollSpeed(for: .shuttle(-7)) == fastestSpeed,
               "Equivalent detents on either side of center use the same speed")
    try expect(scroll.shuttleScrollSpeed(for: .shuttle(-8)) == nil && scroll.shuttleScrollSpeed(for: .shuttle(8)) == nil,
               "Out-of-range detents have no scroll speed")
    scroll.repeatsWhileHeld = false
    try expect(scroll.shuttleScrollSpeed(for: .shuttle(1)) == nil && scroll.repeatInterval(for: .shuttle(1)) == nil,
               "Disabling hold repetition keeps smooth scrolling and its fallback timer off")
}
