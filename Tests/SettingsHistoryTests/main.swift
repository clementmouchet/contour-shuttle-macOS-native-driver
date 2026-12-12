runTests("Settings history", [
    ("Coalesce consecutive edits", testCoalescedTextHistory),
    ("History for no-op edits", testNoOpHistory),
    ("History capacity and ordering", testHistoryCapacity),
    ("Retry failed history operations", testRetryFailedHistoryOperations),
])
