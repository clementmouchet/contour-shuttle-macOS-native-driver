runTests("Shuttle motion", [
    ("Orders crossed detents in both directions", testCrossedDetents),
    ("Defaults to jog and shuttle scrolling", testDefaultWheelBindings),
    ("Starts promptly at the outer detent and slows inward", testOuterDetentStartsScrollingAndSlowsInward),
    ("Accumulates fractional scroll and adjusts speed", testScrollAcceleration),
    ("Caps delayed ticks and resumes from their timestamp", testDelayedScrollTick),
    ("Repeats only eligible actions and controls", testRepeatEligibility),
    ("Scroll speed respects detent bounds and hold settings", testScrollSpeedEligibility),
])
