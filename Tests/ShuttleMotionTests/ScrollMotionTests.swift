func testScrollAcceleration() throws {
    let tick = ShuttleScrollMotion.tickInterval
    var motion = ShuttleScrollMotion(targetSpeed: 80, now: 0)
    for index in 1...60 { _ = motion.advance(to: Double(index) * tick) }
    let steadyPixels = (61...120).reduce(0) { total, index in
        total + motion.advance(to: Double(index) * tick)
    }
    try expect((79...81).contains(steadyPixels), "Fractional pixels accumulate at the first detent")

    motion.targetSpeed = 1_850
    let firstOutwardTick = motion.advance(to: 121 * tick)
    for index in 122...179 { _ = motion.advance(to: Double(index) * tick) }
    let fastTick = motion.advance(to: 180 * tick)
    try expect(firstOutwardTick > 2 && firstOutwardTick < fastTick, "Moving outward ramps up pixel speed")

    motion.targetSpeed = 80
    let firstInwardTick = motion.advance(to: 181 * tick)
    for index in 182...239 { _ = motion.advance(to: Double(index) * tick) }
    let slowTick = motion.advance(to: 240 * tick)
    try expect(firstInwardTick < fastTick && firstInwardTick > slowTick && (1...2).contains(slowTick),
               "Moving inward preserves momentum before settling at the inner detent")
}

func testDelayedScrollTick() throws {
    let tick = ShuttleScrollMotion.tickInterval
    var delayed = ShuttleScrollMotion(targetSpeed: 1_850, now: 0)
    var regular = delayed
    let stalledTick = delayed.advance(to: 4)
    let cappedTick = regular.advance(to: 3 * tick)
    try expect(stalledTick == cappedTick && cappedTick > 0, "A delayed tick caps its scroll distance")
    try expect(delayed.advance(to: 4) == 0, "Duplicate timestamps emit no pixels")
    let resumedTick = delayed.advance(to: 4 + tick)
    let nextTick = regular.advance(to: 4 * tick)
    try expect(resumedTick == nextTick, "The next tick resumes from the time of the stalled tick")
}

func testOuterDetentStartsScrollingAndSlowsInward() throws {
    var scrollMotion = ShuttleScrollMotion(targetSpeed: 1_850, now: 0)
    let tick = ShuttleScrollMotion.tickInterval
    let startingDelta = scrollMotion.advance(to: tick)
    let settledDelta = (2...60).map { scrollMotion.advance(to: Double($0) * tick) }.last ?? 0
    scrollMotion.targetSpeed = 80
    let inwardDelta = scrollMotion.advance(to: 61 * tick)
    let slowDelta = (62...120).map { scrollMotion.advance(to: Double($0) * tick) }.last ?? 0
    try expect(startingDelta > 0 && settledDelta > startingDelta, "Pixel scrolling ramps up over several ticks")
    try expect(inwardDelta < settledDelta && slowDelta < inwardDelta && slowDelta > 0,
           "An inward zone change reduces speed gradually")
}
