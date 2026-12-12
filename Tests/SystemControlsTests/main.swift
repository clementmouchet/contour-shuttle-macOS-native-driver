runTests("System controls", [
    ("Keeps the original identifiers and repeat behavior", testExistingSystemActions),
    ("Defines the shortcuts for Spaces, tiling, tools and accessibility", testSystemControlShortcuts),
    ("Constructs one key down and one key up for each shortcut", testSystemControlKeyboardEvents),
    ("Releases Command after App Switch when the driver presses it", testAppSwitchCommandRelease),
])
