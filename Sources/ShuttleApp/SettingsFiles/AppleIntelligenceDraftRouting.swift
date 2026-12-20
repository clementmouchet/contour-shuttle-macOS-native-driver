import Foundation

typealias ShuttleDraftEdit = AppleIntelligenceDraftPlan.Edit

struct ShuttleDraftControlScope {
    let devices: [AppleIntelligenceDraftModel.DeviceContext]
    let reference: ShuttleModel
    let request: String
    let literalNumbers: Bool
    let hasUnavailableDevices: Bool
    private let mentionedModels: [ShuttleModel]

    var models: [ShuttleModel] { devices.map(\.model) }
    var focus: String? { devices.first { $0.model == reference }?.focusedTrigger }

    init(devices: [AppleIntelligenceDraftModel.DeviceContext], reference: ShuttleModel, request: String) {
        let directive = Self.deviceDirective(request)
        let mentioned = DraftIntentClassifier.mentionedDevices(in: [directive])
        mentionedModels = mentioned
        let sharesDevices = directive.contains(#/(?i)\b(?:all|every|both) (?:selected )?(?:devices?|models?|shuttles?)\b/#)
        let usesReference = directive.contains(#/(?i)\b(?:numbering|as (?:a |the )?reference)\b/#)
        hasUnavailableDevices = !sharesDevices && !usesReference
            && mentioned.contains { model in !devices.contains { $0.model == model } }
        literalNumbers = directive.contains(#/(?i)\b(?:same|identical) (?:numeric(?:al)? )?(?:hardware )?button numbers?\b/#)
        if !sharesDevices, !usesReference, !mentioned.isEmpty {
            self.devices = devices.filter { mentioned.contains($0.model) }
        } else if !sharesDevices, mentioned.isEmpty,
                  let focused = devices.first(where: { $0.model == reference && $0.focusedTrigger != nil }),
                  AssistantRequestSyntax.referencesFocus(in: request) {
            self.devices = [focused]
        } else {
            self.devices = devices
        }
        self.reference = mentioned.count == 1 ? mentioned.first ?? reference : reference
        self.request = Self.removingDeviceQualifier(request, mentioned: mentioned)
    }

    static func deviceDirective(_ request: String) -> String {
        let instruction = AssistantRequestSyntax.instructionAndNote(request).instruction
        var result = ""
        var start = instruction.startIndex
        for range in AssistantRequestSyntax.quotedRanges(in: instruction) {
            result += instruction[start..<range.lowerBound]
            let namesDevice = instruction[..<range.lowerBound].contains(#/(?i)\b(?:on|sur|using|avec)\s+(?:(?:the|le)\s+)?$/#)
            let model = namesDevice ? namedDevice(AssistantRequestSyntax.operand(instruction[range])) : nil
            result += model?.name ?? " "
            start = range.upperBound
        }
        return result + instruction[start...]
    }

    private static func namedDevice(_ name: String) -> ShuttleModel? {
        ShuttleModel.allCases.first { model in
            let aliases = [model.name, model.rawValue, String(model.name.dropFirst("Shuttle".count))]
            return aliases.contains { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }
        }
    }

    private static func removingDeviceQualifier(_ request: String, mentioned: [ShuttleModel]) -> String {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        if let prefix = text.prefixMatch(of: #/(?i)^(?:on|sur)\s+(?:(?:the|le)\s+)?([^,;!?]+),\s*/#),
           DraftIntentClassifier.mentionedDevices(in: [Self.deviceDirective(String(prefix.0))]) == mentioned,
           !mentioned.isEmpty {
            return String(text[prefix.range.upperBound...])
        }
        if let suffix = text.wholeMatch(of: #/(?i)(.+)\s+(?:on|sur)\s+(?:(?:the|le)\s+)?([^,;!?]+?)(?:\s+(?:only|uniquement))?([.!?])?/#) {
            let qualifier = AssistantRequestSyntax.operand(suffix.2)
            let model = namedDevice(qualifier)
            if model.map(mentioned.contains) == true
                || suffix.2.wholeMatch(of: #/(?i)(?:all|every|both) (?:selected )?(?:devices?|models?|shuttles?)/#) != nil {
                return String(suffix.1) + (suffix.3 == "?" ? "?" : "")
            }
        }
        return request
    }

    func explicitlyMentions(_ model: ShuttleModel) -> Bool {
        mentionedModels.contains(model)
    }

    func targets(for id: String?) -> [ShuttleModel] {
        guard let id, id != "all" else { return models }
        return models.filter { model in
            model.rawValue == id && (models.count == 1 || explicitlyMentions(model))
        }
    }

    func remap(
        _ edit: ShuttleDraftEdit, to model: ShuttleModel, numbering: ShuttleModel? = nil,
        exactNumber: Bool? = nil
    ) throws -> ShuttleDraftEdit {
        let source = (exactNumber ?? literalNumbers) ? nil : numbering ?? reference
        var result = edit
        result.trigger = try remappedTrigger(edit.trigger, from: source, to: model)
        if ["copy", "move", "swap"].contains(edit.action), let original = edit.value {
            result.value = try remappedTrigger(original, from: source, to: model)
        }
        result.model = model
        return result
    }

    private func remappedTrigger(_ key: String, from reference: ShuttleModel?, to model: ShuttleModel) throws -> String {
        let parts = key.split(separator: "|", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[1] == "shuttle-all" || parts[1] == "jog-all" else {
            return try DraftControlPlacement.remappedTrigger(key, from: reference, on: model)
        }
        let numbers = parts[0].split(separator: "+", omittingEmptySubsequences: false)
        let buttons = numbers.compactMap { Int($0) }
        guard buttons.count == numbers.count, Set(buttons).count == buttons.count else { throw DraftModelError.invalidResponse }
        let mapped = try buttons.map { try DraftControlPlacement.placedButton($0, from: reference, on: model) }.sorted()
        return mapped.map(String.init).joined(separator: "+") + "|" + parts[1]
    }

    func physicalControl(_ key: String, on model: ShuttleModel) -> ShuttleControl? {
        ShuttleControl.standard(for: model).first { $0.key == key } ?? ShuttleControl(transitionKey: key)
    }
}

struct ShuttleDraftShortcutSyntax {
    enum Binding {
        case named(String, alternate: String?)
        case previous(AppShortcutMatch)
    }

    static func overview(_ request: String) -> Bool {
        request.trimmingCharacters(in: .whitespacesAndNewlines).wholeMatch(of: #/(?i)(?:(?:what|which) (?:keyboard )?shortcuts does (?:this|the|the selected) app(?:lication)? have|(?:show|list) (?:me )?(?:the )?(?:(?:available|keyboard) )?shortcuts for (?:this|the) app(?:lication)?|quels raccourcis (?:a|propose) cette application|welche tastenkürzel hat diese app|¿?qué atajos tiene esta aplicación)\s*[.?]?/#) != nil
    }

    static func question(_ request: String) -> String? {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.wholeMatch(of: #/(?i)(?:what(?:'s| is) (?:the )?(?:keyboard )?shortcut (?:for|to)|which (?:keyboard )?shortcut for|quel est le raccourci (?:pour|de)|welches tastenkürzel (?:für|öffnet)|¿?cuál es el atajo (?:para|de))\s+([^.?;!\r\n]+)[?.]?/#)
            .flatMap { commandName(String($0.1)) }
    }

    enum RequestedBinding {
        case choice(Int)
        case command(String)
    }

    static func mapping(
        _ request: String, grounding: ShuttleRequestGrounding, reference: ShuttleModel, focus: String?,
        hasLinkedApp: Bool, standardShortcuts: [AppShortcutMatch]
    ) -> (trigger: String, binding: RequestedBinding, note: String?)? {
        if let choice = grounding.explicitShortcutChoice {
            return (choice.target, .choice(choice.option), choice.note)
        }
        if let named = grounding.explicitAppCommandBinding {
            return (named.target, .command(named.command), named.note)
        }
        guard hasLinkedApp || !standardShortcuts.isEmpty else { return nil }
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let mapping = text.wholeMatch(of: #/(?i)(?:please )?(?:map|bind|assign|set)\s+([^.?!,;\r\n]+?)\s+to\s+([^.?!,;\r\n]+)[.!]?/#)
        else { return nil }
        let first = String(mapping.1)
        let second = String(mapping.2).trimmingCharacters(in: .whitespacesAndNewlines)
        func trigger(_ text: String) -> String? {
            ShuttleRequestGrounding(request: text, focus: focus, model: reference).explicitPhysicalControl
        }
        if let number = option(first), let target = trigger(second) {
            return (target, .choice(number), nil)
        }
        let target: String
        let action: String
        if let input = trigger(first) {
            target = input
            action = second
        } else if let input = trigger(second) {
            target = input
            action = first
        } else {
            return nil
        }
        if let number = option(action) {
            return (target, .choice(number), nil)
        }
        guard let command = commandName(action) else { return nil }
        let named = action.contains(#/^["“'‘«].+["”'’»]$/#) || action.contains(#/(?i)\scommand$/#)
        let candidate = ShuttleRequestGrounding(request: command, focus: nil, model: reference)
        let standardCommand = standardShortcuts.contains { ShuttleDraftShortcutLookup.titleMatches($0, query: command) }
        guard hasLinkedApp || standardCommand, !candidate.referencesSameAssignment, !candidate.referencesOppositeDirection,
              candidate.mentionedControls.isEmpty, candidate.shortcut(command) == nil,
              named || standardCommand || (!candidate.hasEditEvidence && command.split(whereSeparator: \.isWhitespace).count >= 2),
              !command.contains(#/(?i)\b(?:option [0-9]+|(?:new|different|another) (?:keyboard )?shortcut|call it|label it|name it|leave|keep|with repeat)\b/#),
              named || !command.contains(#/(?i)^(?:none|unassigned|scroll(?:ing)?|smooth scroll|type|insert text|hold|press|send|open|switch profiles?|run(?: (?:a |the )?macro)?)(?:\b|$)/#),
              !command.contains(#/(?:https?:\/\/|[⌘⌃⌥⇧]|(?:cmd|command|option|control|ctrl|shift)\s*\+)/#)
        else { return nil }
        return (target, .command(command), nil)
    }

    static func selectedOption(in request: String) -> Int? {
        guard !request.contains(#/(?i)\b(?:not|don.t|instead of|rather than|sauf|except|außer|salvo)\b/#) else { return nil }
        let options = request.matches(of: #/(?i)\b(?:option|opción|variante|alternativa)\s+([0-9]+)\b/#).compactMap { Int($0.1) }
        if options.count == 1 { return options.first }
        return Int(request.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func option(_ request: String) -> Int? {
        request.trimmingCharacters(in: .whitespacesAndNewlines)
            .wholeMatch(of: #/(?i)(?:option|opción|variante|alternativa)\s+([0-9]+)/#).flatMap { Int($0.1) }
    }

    private static func commandName(_ value: String) -> String? {
        let punctuation = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?\"“”'‘’«»"))
        let command = value.trimmingCharacters(in: punctuation)
            .replacing(#/(?i)^the\s+/#, with: "").replacing(#/(?i)\s+command$/#, with: "")
            .trimmingCharacters(in: punctuation)
        return AppShortcutLookup.isValidQuery(command) ? command : nil
    }

    static func wheelLayout(_ request: String) -> Bool {
        request.contains(#/(?i)\b(?:suggest|recommend|populate|fill|set up)\b/#)
            && request.contains(#/(?i)\b(?:buttons? (?:near|around|next to|above) (?:the )?(?:wheel|jog)|wheel buttons?)\b/#)
    }
}

final class ShuttleDraftShortcutLookup {
    typealias Sources = AppleIntelligenceDraftModel.ShortcutSources
    typealias Trace = AppleIntelligenceDraftModel.Trace

    enum Resolution {
        case match(AppShortcutMatch)
        case reply(AppleIntelligenceDraftPlan)
    }

    private let bundleID: String?
    private let sources: Sources
    private let activity: AppleIntelligenceDraftActivity.Reporter?
    private let progress: (@Sendable (PresetEditStage) async -> Void)?
    private var menu: DriverResponse?

    var hasLinkedApp: Bool { bundleID != nil }
    var standardShortcuts: [AppShortcutMatch] { hasLinkedApp ? [] : DraftShortcuts.standardMacOS() }

    static func forTarget(
        _ target: AppleIntelligenceDraftTarget, bundleID: String?, sources: Sources,
        activity: AppleIntelligenceDraftActivity.Reporter?, progress: (@Sendable (PresetEditStage) async -> Void)?,
        menu: DriverResponse? = nil
    ) -> ShuttleDraftShortcutLookup? {
        if let bundleID {
            guard AppShortcutLookup.isValidBundleID(bundleID) else { return nil }
        } else {
            guard case .existing(profileID: nil) = target else { return nil }
        }
        return .init(bundleID: bundleID, sources: sources, activity: activity, progress: progress, menu: menu)
    }

    init(bundleID: String?, sources: Sources, activity: AppleIntelligenceDraftActivity.Reporter?,
         progress: (@Sendable (PresetEditStage) async -> Void)?, menu: DriverResponse? = nil) {
        self.bundleID = bundleID
        self.sources = sources
        self.activity = activity
        self.progress = progress
        self.menu = menu
    }

    func overview(topic: String?) async throws -> [AppShortcutMatch] {
        try Task.checkCancellation()
        guard let bundleID else { return [] }
        let response = try await readMenu()
        await activity?(.init(.lookingUpShortcuts))
        let result = await AppShortcutLookup.discover(bundleID: bundleID, terms: topic.map { [$0] } ?? [],
                                                       live: { _ in response }, documentation: { bundle in
            await self.activity?(.init(.readingHelp))
            return await self.sources.catalog(bundle)
        })
        try Task.checkCancellation()
        await report(result.matches)
        return result.matches
    }

    func lookUp(_ command: String, alternate: String? = nil, exactTitle: Bool = false) async throws -> [AppShortcutMatch] {
        try Task.checkCancellation()
        guard let bundleID else {
            let catalog = standardShortcuts
            let matches = [command, alternate].compactMap { $0 }.lazy
                .map { query in catalog.filter { Self.titleMatches($0, query: query) } }
                .first { !$0.isEmpty } ?? []
            await report(matches, command: command)
            return matches
        }
        let response = try await readMenu()
        await activity?(.init(.lookingUpShortcuts))
        let alternate = alternate.flatMap { AppShortcutLookup.isValidQuery($0) && $0.caseInsensitiveCompare(command) != .orderedSame ? $0 : nil }
        let live: (String) async -> DriverResponse = { _ in
            var response = response
            if exactTitle {
                let titles = [command, alternate].compactMap { $0 }
                response.appMenuShortcuts = response.appMenuShortcuts?.filter { match in
                    titles.contains { Self.titleMatches(match, query: $0) }
                }
            }
            return response
        }
        let documentation: (String, String) async -> [AppShortcutMatch] = { bundle, query in
            await self.activity?(.init(.readingHelp, detail: query))
            let matches = await self.sources.documentation(bundle, query)
            return exactTitle ? matches.filter { Self.titleMatches($0, query: query) } : matches
        }
        let result = if let alternate {
            await AppShortcutLookup.lookUp(bundleID: bundleID, queries: [command, alternate], live: live, documentation: documentation)
        } else {
            await AppShortcutLookup.lookUp(bundleID: bundleID, query: command, live: live, documentation: documentation)
        }
        try Task.checkCancellation()
        await report(result.matches, command: command)
        return result.matches
    }

    func resolve(_ binding: ShuttleDraftShortcutSyntax.Binding, trace: (@Sendable (Trace) -> Void)?) async throws -> Resolution {
        switch binding {
        case .previous(let previous):
            let matches = try await lookUp(previous.command, exactTitle: true)
            guard let verified = matches.first(where: {
                $0.command == previous.command && $0.menuPath == previous.menuPath && $0.shortcut == previous.shortcut
                    && ($0.source.kind == .standardMacOS) == (previous.source.kind == .standardMacOS)
            }) else { return .reply(unverified(command: previous.command, trace: trace)) }
            return .match(verified)
        case .named(let command, let alternate):
            let matches = try await lookUp(command, alternate: alternate, exactTitle: true)
            guard let match = matches.first else { return .reply(unverified(command: command, trace: trace)) }
            if Self.distinctKeys(matches) {
                trace?(.clarification(.ambiguousShortcut))
                return .reply(.init(edits: [], clarification: String(localized: "I found several shortcuts for that command. Which option should I use?"),
                                    shortcutAnswer: Array(matches.prefix(6))))
            }
            return .match(match)
        }
    }

    func unverified(command: String? = nil, trace: (@Sendable (Trace) -> Void)?) -> AppleIntelligenceDraftPlan {
        trace?(.clarification(.unverifiedShortcut))
        let message = if bundleID == nil {
            command.map { String(localized: "I couldn’t find a standard macOS shortcut for “\($0)”. Which keys should the control send?") }
                ?? String(localized: "I couldn’t verify a standard macOS shortcut. Which keys should the control send?")
        } else {
            command.map { String(localized: "I couldn’t verify a shortcut for “\($0)”.") }
                ?? String(localized: "I couldn’t find any shortcuts for the selected application.")
        }
        return .init(edits: [], clarification: [message, menu?.error].compactMap { $0 }.joined(separator: " "))
    }

    static func distinctKeys(_ matches: [AppShortcutMatch]) -> Bool {
        guard let first = matches.first?.shortcut else { return false }
        return matches.dropFirst().contains { $0.shortcut.keyCode != first.keyCode || $0.shortcut.modifiers != first.modifiers }
    }

    static func titleMatches(_ match: AppShortcutMatch, query: String) -> Bool {
        func words(_ text: String) -> [String] {
            text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        }
        let title = words(match.command)
        let path = (match.menuPath ?? []).flatMap(words)
        let requested = words(query)
        return requested == title || requested == path + title || requested == title + path
            || (match.source.kind == .standardMacOS && requested == words(match.displayCommand))
    }

    func readMenu() async throws -> DriverResponse {
        try Task.checkCancellation()
        guard let bundleID else { return .init(appMenuShortcuts: standardShortcuts) }
        if let menu { return menu }
        await progress?(.lookingUpShortcuts)
        await activity?(.init(.readingMenus))
        let response = await sources.menu(bundleID)
        try Task.checkCancellation()
        let detail = switch response.appMenuShortcuts?.count ?? 0 {
        case 0: response.error ?? String(localized: "No menu shortcuts were found.")
        case 1: String(localized: "Found one shortcut in the app menus.")
        case let count: String(localized: "Found \(count) shortcuts in the app menus.")
        }
        await activity?(.init(.readingMenus, detail: detail))
        menu = response
        return response
    }

    private func report(_ matches: [AppShortcutMatch], command: String? = nil) async {
        let detail: String
        if let command, matches.isEmpty {
            detail = String(localized: "No shortcut found for “\(command)”.")
        } else {
            detail = switch matches.count {
            case 0: String(localized: "No shortcuts found.")
            case 1: String(localized: "Found one shortcut.")
            case let count: String(localized: "Found \(count) shortcut options.")
            }
        }
        await activity?(.init(.lookingUpShortcuts, detail: detail))
    }
}
