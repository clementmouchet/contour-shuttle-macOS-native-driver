import Foundation

enum DraftIntentClassifier {
    static func mentionedDevices(in requests: some Sequence<String>) -> [ShuttleModel] {
        func identifierParts(_ text: String) -> [String] {
            text.lowercased().split { !$0.isASCII || (!$0.isLetter && !$0.isNumber) }.map(String.init)
        }
        let identifiers = Set(requests.flatMap { request in
            let words = identifierParts(request)
            return words + zip(words, words.dropFirst()).map { first, second in first + second }
        })
        return ShuttleModel.allCases.filter { model in
            let name = identifierParts(model.name).joined()
            let shortName = name.hasPrefix("shuttle") ? String(name.dropFirst("shuttle".count)) : name
            return identifiers.contains(name) || identifiers.contains(shortName)
        }
    }

    static func mentionsNumber(_ number: Int, in text: String) -> Bool {
        text.split { $0.wholeNumberValue == nil }.contains { digits in
            let decimal = digits.compactMap(\.wholeNumberValue).map(String.init).joined()
            return Int(decimal) == number
        }
    }
}
