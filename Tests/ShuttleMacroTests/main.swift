runTests("Shuttle macro playback", [
    ("Schedules step delays, repeats, and one-shot actions in order", testMacroDelayAndRepeatOrder),
    ("Bounds legacy delays", testMacroDelayBounds),
    ("Rotates groups independently per macro and device", testGroupRotationIsPerMacroAndDevice),
    ("Rejects nested or unavailable actions before starting a group", testInvalidGroupLeavesExistingPlaybackAndCycleInPlace),
    ("Scopes replacement and cancellation to their device", testReplacementAndCancellationAreScopedToDevice),
    ("Aborts remaining steps when the target changes", testLosingOutputTargetStopsTheRemainingSteps),
    ("Ignores the old callback after a replacement starts", testReplacementDuringCallbackDoesNotResumeTheOldRun),
])
