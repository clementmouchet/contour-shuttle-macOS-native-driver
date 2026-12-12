runTests("Profile sidebar selection", [
    ("Shift-click extends from the anchor in sidebar order", testSidebarProfileRange),
    ("Command-click toggles individual profiles and can add a range", testSidebarProfileToggle),
    ("Hiding profiles reconciles the selection and its anchor", testSidebarProfileVisibility),
    ("Selecting All Applications clears deletable profiles", testSidebarProfileFallback),
])
