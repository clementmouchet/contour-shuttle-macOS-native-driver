runTests("Shuttle core", [
    ("Identifies supported USB devices", testUSBIdentification),
    ("Decodes interleaved reports across models", testInterleavedDeviceReports),
    ("Preserves state after malformed reports", testMalformedReportsPreserveState),
    ("Establishes a jog origin on reconnect", testReconnectJogOrigin),
    ("Maps each model’s button bits", testButtonReportBitLayouts),
    ("Decodes mixed input and multi-step jog wrap", testMixedReportAndJogWrap),
    ("Emits every shuttle detent and return to center", testShuttleDetentsAndCenter),
    ("Keeps two devices of the same model independent", testSameModelIndependentState),
])
