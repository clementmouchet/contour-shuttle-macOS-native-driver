import Foundation

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

func fail(_ description: String, file: String = #filePath, line: UInt = #line) throws -> Never {
    throw TestFailure(description: "\(file):\(line): \(description)")
}

func expect(_ condition: @autoclosure () -> Bool, _ description: String,
            file: String = #filePath, line: UInt = #line) throws {
    if !condition() { try fail(description, file: file, line: line) }
}

func expectEqual<Value: Equatable>(_ actual: Value, _ expected: Value, _ description: String,
                                   file: String = #filePath, line: UInt = #line) throws {
    if actual != expected {
        try fail("\(description): expected \(expected), got \(actual)", file: file, line: line)
    }
}

func runTests(_ suite: String, _ tests: [(String, () throws -> Void)]) {
    print(suite)
    var passed = 0
    for (name, test) in tests {
        do {
            try test()
            passed += 1
            print("  PASS \(name)")
        } catch {
            reportFailure(name, error)
        }
    }
    finish(passed: passed, total: tests.count)
}

func runAsyncTests(_ suite: String, _ tests: [(String, () async throws -> Void)]) async {
    print(suite)
    var passed = 0
    for (name, test) in tests {
        do {
            try await test()
            passed += 1
            print("  PASS \(name)")
        } catch {
            reportFailure(name, error)
        }
    }
    finish(passed: passed, total: tests.count)
}

private func reportFailure(_ name: String, _ error: any Error) {
    FileHandle.standardError.write(Data("  FAIL \(name): \(error)\n".utf8))
}

private func finish(passed: Int, total: Int) {
    print("  \(passed) of \(total) passed")
    if passed != total { exit(EXIT_FAILURE) }
}
