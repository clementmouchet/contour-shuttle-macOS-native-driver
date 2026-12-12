func testDefaultWheelBindings() throws {
    let freshSettings = MappingSettings()
    for model in ShuttleModel.allCases {
        let bindings = freshSettings.bindings(for: model, profileID: nil)
        for (direction, scrollDirection) in [(-1, ScrollDirection.up), (1, ScrollDirection.down)] {
            let jog = bindings[.jog(direction)]
            try expect(jog.kind == .scroll && jog.scrollDirection == scrollDirection && jog.scrollLines == 1,
                   "Jog defaults to one line of vertical scrolling per detent")

            var previousSpeed = 0.0
            for detent in 1...7 {
                let control = ShuttleControl.shuttle(direction * detent)
                let shuttle = bindings[control]
                try expect(shuttle.usesSmoothShuttleScroll && shuttle.scrollDirection == scrollDirection,
                       "Shuttle defaults to smooth vertical scrolling")
                let speed = shuttle.shuttleScrollSpeed(for: control) ?? 0
                try expect(speed > previousSpeed, "Outer shuttle zones scroll faster")
                previousSpeed = speed
            }
        }
        try expect(!bindings[.shuttle(0)].isAssigned, "Centered shuttle leaves scrolling stopped")
    }

    let smoothScroll = BindingAction.shuttleScroll(direction: .down)
    try expect(smoothScroll.shuttleScrollSpeed(for: .shuttle(0)) == nil, "Smooth scrolling requires a noncenter zone")
    try expect(smoothScroll.shuttleScrollSpeed(for: .shuttleTransition(from: 1, to: 0)) == nil, "Transition bindings stay discrete")
    var customScroll = smoothScroll
    customScroll.repeatIntervalMilliseconds = 100
    try expect(customScroll.shuttleScrollSpeed(for: .shuttle(7)) == nil && customScroll.repeatInterval(for: .shuttle(7)) == 100,
           "A configured line-repeat cadence keeps its interval")
}
