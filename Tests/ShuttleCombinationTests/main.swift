runTests("Shuttle button combinations", [
    ("Treats simultaneous HID button changes as one set", testAtomicButtonReports),
    ("Resolves overlapping chords and preserves standalone inputs", testOverlapWindowAndStandaloneFallback),
    ("Allows a held set and jog input to replace a shorter button chord", testJogAndRingCombinationsOverridePendingButtons),
    ("Rebinds ring zones and uses the physical return to center", testRingZonesAndRealReturnToCenter),
    ("Prefers exact ring transitions and orders crossed detents", testExactRingTransitionsAndCrossedOrder),
    ("Keeps device state independent and excludes stale holds", testStaleHeldButtonsDoNotRunInNewContext),
    ("Decodes atomic button and wheel reports on all three models", testDecodedButtonSnapshotForAllModels),
    ("Captures the last chosen ring detent on button release", testCaptureWaitsForTheLastRingMovement),
    ("Captures chord sets, jog turns, and return to center", testCaptureRecordsCenterJogAndButtonSets),
])
