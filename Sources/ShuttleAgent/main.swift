import Darwin
import Foundation

signal(SIGPIPE, SIG_IGN)
do {
    try await ShuttleAgentCommand.run(Array(CommandLine.arguments.dropFirst()))
} catch {
    let message = "shuttle-oss-agent: \(error.localizedDescription)\n"
    try? FileHandle.standardError.write(contentsOf: Data(message.utf8))
    exit(EXIT_FAILURE)
}
