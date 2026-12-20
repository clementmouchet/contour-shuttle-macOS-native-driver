import Foundation

/// Input and shortcut references recognized in the user's current turn.
struct ShuttleRequestGrounding {
    private struct Mention<Value> {
        let range: Range<String.Index>
        let value: Value
    }

    private struct TriggerKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    private let request: String
    private let model: ShuttleModel
    private let command: String
    private let instruction: String
    private let focus: String?
    private let preservationTargets: Set<String>
    private let targets: [Mention<String>]
    private let keys: [Mention<String>]
    private let protectedControls: Set<String>
    private let requestedNote: String?
    private let usesHardwareAliases: Bool

    init(request: String, focus: String?, model: ShuttleModel, usesHardwareAliases: Bool = false) {
        self.request = request
        self.model = model
        self.focus = focus
        self.usesHardwareAliases = usesHardwareAliases
        let parsed = AssistantRequestSyntax.instructionAndNote(request)
        let commandText = AssistantRequestSyntax.keepingNote(parsed.instruction)
        let preservation = AssistantRequestSyntax.trailingPreservation(commandText)
        let preserved = preservation.flatMap { Self(request: $0.target, focus: focus, model: model).explicitPhysicalControl }
        let instruction = preserved == nil ? commandText : (preservation?.main ?? commandText)
        self.instruction = instruction
        preservationTargets = Set([preserved].compactMap { $0 })
        let menuControl = AssistantRequestSyntax.menuAssignment(instruction).map { "menu command \($0.target)" }
        command = Self.fold(menuControl ?? AssistantRequestSyntax.maskingTypedPayloads(in: instruction))
        requestedNote = parsed.note
        targets = Self.controlMentions(in: command, focus: focus, model: model, usesHardwareAliases: usesHardwareAliases)
        keys = Self.keyMentions(in: command, excluding: targets.map(\.range),
                               requiresMarkedSingleCharacterChord: usesHardwareAliases)
        let preservedRanges = command.matches(of: #/\b(?:leave|keep) (?:the )?[^.!?;]{1,55}? (?:alone|unchanged|as it is)\b|\b(?:do not|don['’]t) (?:change|touch) (?:the )?(?:button|btn|taste|bouton|boton) [-#]?[0-9]+\b/#)
            .map(\.range)
        protectedControls = Set(targets.filter { target in preservedRanges.contains { $0.overlaps(target.range) } }.map(\.value))
            .union(preservationTargets)
    }

    var mentionedControls: [String] {
        var seen: Set<String> = []
        return targets.map(\.value).filter { seen.insert($0).inserted }
    }

    var literalControlReferences: [String] {
        targets.prefix(12).map { "\(command[$0.range].debugDescription) = \($0.value)" }
    }

    var literalShortcutReferences: [String] {
        keys.prefix(12).map { "\(command[$0.range].debugDescription) = \($0.value)" }
    }

    var hasLiteralKey: Bool { !keys.isEmpty }

    var literalShortcuts: [Shortcut] { keys.compactMap { AppleIntelligenceDraft.shortcut(for: $0.value) } }

    /// The hardware input and key are runtime facts. Only use this after the intent agent identifies a binding.
    var scopedLiteralBinding: AppleIntelligenceDraftPlan.Edit? {
        guard !negatesRequestedEdit, let key = keys.first, keys.count == 1,
              protectedControls.isDisjoint(with: mentionedControls) else { return nil }
        if let combination = combinedTrigger {
            return .init(trigger: combination, action: "shortcut", value: key.value, note: requestedNote, preservesRepeat: true)
        }
        guard targets.count == 1, let trigger = targets.first?.value,
              trigger != "jog-all", trigger != "shuttle-all",
              !requestsCombination || !command.contains(#/\b(?:jog\w*|shuttle|ring|molette|rueda)\b/#) else { return nil }
        return .init(trigger: trigger, action: "shortcut", value: key.value, note: requestedNote, preservesRepeat: true)
    }

    func protects(_ control: String) -> Bool { protectedControls.contains(control) }

    var negatesRequestedEdit: Bool {
        AssistantRequestSyntax.requestsNegation(instruction)
            || !preservationTargets.isDisjoint(with: mentionedControls)
    }

    var explicitPhysicalControl: String? {
        guard targets.count == 1, let target = targets.first else { return nil }
        let filler: Set<String> = ["the", "la", "le", "die", "el", "des", "du", "del", "dem"]
        return Self.words(in: command).allSatisfy { target.range.overlaps($0.range) || filler.contains($0.value) }
            ? target.value : nil
    }

    var referencesSameAssignment: Bool {
        AssistantRequestSyntax.unquotedText(command)
            .contains(#/\b(?:same (?:key|shortcut|action|binding)|meme (?:touche|raccourci|action)|gleiche[nr]? (?:taste|aktion)|misma tecla|mismo atajo)\b/#)
    }

    var referencesSameShortcutOnly: Bool {
        AssistantRequestSyntax.referencesSameShortcut(instruction)
    }

    var sameShortcutDestination: String? {
        guard !negatesRequestedEdit, let main = AssistantRequestSyntax.sameShortcutInstruction(instruction) else { return nil }
        let controls = Set(Self.controlMentions(in: Self.fold(main), focus: focus, model: model).map(\.value))
        guard controls.count == 1 else { return nil }
        return controls.first
    }

    var transferIntent: ShuttlePhysicalBindingTransfer.Kind? {
        guard !negatesRequestedEdit else { return nil }
        return AssistantRequestSyntax.transferIntent(instruction).flatMap { ShuttlePhysicalBindingTransfer.Kind(rawValue: $0.rawValue) }
    }

    var explicitShortcutChoice: (target: String, option: Int, note: String?)? {
        guard !negatesRequestedEdit, let choice = AssistantRequestSyntax.shortcutChoice(instruction) else { return nil }
        let target: String?
        if let name = choice.target {
            target = Self(request: name, focus: focus, model: model).explicitPhysicalControl
        } else {
            target = focus
        }
        guard let target else { return nil }
        return (target, choice.option, requestedNote)
    }

    var explicitAppCommandBinding: (target: String, command: String, note: String?)? {
        guard !negatesRequestedEdit, let binding = AssistantRequestSyntax.menuAssignment(instruction),
              let target = Self(request: binding.target, focus: focus, model: model).explicitPhysicalControl else { return nil }
        return (target, binding.command, requestedNote)
    }

    var referencesOppositeDirection: Bool {
        command.contains(#/\b(?:other|opposite) direction\b|\bautre sens\b|\botr[oa] (?:direccion|sentido)\b|\bandere richtung\b/#)
    }

    var asksToRestoreSource: Bool {
        command.contains(#/\b(?:put|set|restore) (?:the )?(?:first|original|old bind\w*|source).{0,32}\b(?:back|as it was)\b/#)
    }

    private var requestsCombination: Bool {
        command.contains(#/\b(?:hold|holding|held|together|simultaneously|combination|chord|maintiens|ensemble|halte|juntos|mantengo)\b/#)
            || usesHardwareAliases && command.contains(#/\b(?:keep\s+(?:button|btn)\s+\d+\s+down|gedruckt (?:bleibt|halt\w*)|(?:halte|halt\w*) .{0,45} gedruckt|(?:en|tout en) (?:maintenant|gardant) .{0,45}(?:enfonce\w*|bouton)|(?:mantienes|manteniendo) .{0,45}(?:pulsad\w*|boton))\b/#)
            || zip(targets, targets.dropFirst()).contains { first, second in
                command[first.range.upperBound..<second.range.lowerBound].trimmingCharacters(in: .whitespaces) == "+"
            }
    }

    var hasEditEvidence: Bool {
        let verbText = AssistantRequestSyntax.unquotedText(command)
        return transferIntent != nil || explicitAppCommandBinding != nil || explicitShortcutChoice != nil
            || verbText.contains(#/\b(?:map|bind|assign|set|change|make|give|put|swap|trade|exchange|copy|move|clear|unassign|mets|assigne|copia|pon|asigna|tausche|tauschen|kopiere)\b/#)
            || (!targets.isEmpty && verbText.contains(#/\b(?:send|type|insert text|saisis|tape|tippe|escribe|open|launch|scroll|switch|mute|remove|erase|efface|supprime|entferne|borra|quita)\b/#))
            || (hasLiteralKey && !targets.isEmpty) || referencesSameAssignment || referencesOppositeDirection
    }

    var allowsLookup: Bool {
        guard !hasEditEvidence, !hasLiteralKey, targets.isEmpty else { return false }
        return command.contains(#/\b(?:shortcuts?|raccourcis?|tastenkurzel|atajos?)\b/#)
            && (command.contains("?")
                || command.contains(#/\b(?:what|which|show|list|find|quels?|quelles?|liste|welche|zeige|cuales?|muestra)\b/#))
    }

    func containsEvidence(_ value: String) -> Bool {
        let value = Self.fold(value.trimmingCharacters(in: .whitespacesAndNewlines))
        return !value.isEmpty && Self.fold(request).contains(value)
    }

    func control(_ generated: String, evidence: String? = nil, readsOnly: Bool = false) -> String? {
        let reference = Self.fold(generated.trimmingCharacters(in: .whitespacesAndNewlines))
        let matches = Set(targets.filter { command[$0.range] == reference }.map(\.value))
        let key = matches.count == 1 ? (matches.first ?? reference) : reference
        if let evidence, Self.fold(evidence) != key, !containsEvidence(evidence) { return nil }
        guard readsOnly || !protectedControls.contains(key) else { return nil }
        if mentionedControls.contains(key) {
            // A request for a chord doesn't authorize changing its component controls.
            if requestsCombination && mentionedControls.count > 1 && combinedTrigger != key { return nil }
            return key
        }
        return combinedTrigger == key ? key : nil
    }

    func shortcut(_ value: String?, evidence: String? = nil) -> String? {
        if let evidence, !containsEvidence(evidence) { return nil }
        guard let value, let parsed = AppleIntelligenceDraft.shortcut(for: Self.keyName(Self.fold(value))) else { return nil }
        return keys.first { mention in
            guard let key = AppleIntelligenceDraft.shortcut(for: mention.value) else { return false }
            return parsed.keyCode == key.keyCode && parsed.modifiers == key.modifiers
        }?.value
    }

    func note(_ requested: String?) -> String? {
        guard let requested, let requestedNote, Self.label(requested) == requestedNote else { return nil }
        return requestedNote
    }

    func explicitEdits() -> [AppleIntelligenceDraftPlan.Edit]? {
        if !negatesRequestedEdit, let text = AssistantRequestSyntax.exactText(instruction),
           let target = Self(request: text.control, focus: focus, model: model).explicitPhysicalControl {
            return [.init(trigger: target, action: ActionKind.typeText.rawValue, value: text.value, note: requestedNote)]
        }
        if let scrolls = explicitScrollEdits() { return scrolls }
        guard !negatesRequestedEdit,
              !command.contains("?"), !keys.isEmpty,
              protectedControls.isDisjoint(with: mentionedControls) else { return nil }
        let ranges = targets.map(\.range) + keys.map(\.range)
        let other = Self.words(in: command).filter { word in !ranges.contains { $0.overlaps(word.range) } }
        if let combination = combinedTrigger, keys.count == 1, let key = keys.first,
           other.allSatisfy({ Self.assignmentWords.contains($0.value) || Self.combinationWords.contains($0.value) }) {
            return [.init(trigger: combination, action: "shortcut", value: key.value, note: requestedNote)]
        }
        guard targets.count == keys.count, Set(mentionedControls).count == targets.count,
              requestedNote == nil || targets.count == 1,
              other.allSatisfy({ Self.assignmentWords.contains($0.value) }) else { return nil }
        var result: [AppleIntelligenceDraftPlan.Edit] = []
        let ordered = ranges.sorted { $0.lowerBound < $1.lowerBound }
        for pair in stride(from: 0, to: ordered.count, by: 2) {
            let first = ordered[pair], second = ordered[pair + 1]
            guard let target = targets.first(where: { $0.range == first || $0.range == second }),
                  let key = keys.first(where: { $0.range == first || $0.range == second }) else { return nil }
            result.append(.init(trigger: target.value, action: "shortcut", value: key.value, note: requestedNote))
        }
        return result
    }

    /// Match only complete, independently named scroll assignments. Direction words in a control name
    /// describe the input, while the direction after "scroll" describes the action on that input.
    private func explicitScrollEdits() -> [AppleIntelligenceDraftPlan.Edit]? {
        guard !negatesRequestedEdit, !requestsCombination, keys.isEmpty,
              let first = targets.first, mentionedControls.count == targets.count,
              requestedNote == nil || targets.count == 1,
              protectedControls.isDisjoint(with: mentionedControls) else { return nil }

        let prefix = #/\s*(?:please\s+)?(?:(?:map|bind|assign|set|make)\s+)?(?:the\s+)?/#
        guard command[..<first.range.lowerBound].wholeMatch(of: prefix) != nil else { return nil }

        var edits: [AppleIntelligenceDraftPlan.Edit] = []
        for (index, target) in targets.enumerated() {
            let next = index + 1
            let end = next < targets.count ? targets[next].range.lowerBound : command.endIndex
            let clause = command[target.range.upperBound..<end]
            guard let action = clause.prefixMatch(of: #/\s+(?:(?:should|to)\s+)?scroll\s+([a-z]+)\b/#),
                  let direction = ScrollDirection(rawValue: String(action.1)) else { return nil }

            let remainder = clause[action.range.upperBound...]
            if next < targets.count {
                let separator = #/(?:\s*[,;.]\s*(?:and\s+)?|\s+and\s+|\s*\n\s*)(?:(?:map|bind|assign|set|make)\s+)?(?:the\s+)?/#
                guard remainder.wholeMatch(of: separator) != nil else { return nil }
            } else {
                guard remainder.wholeMatch(of: #/\s*[.!]?\s*/#) != nil else { return nil }
            }
            edits.append(.init(trigger: target.value, action: ActionKind.scroll.rawValue,
                               value: direction.rawValue, note: requestedNote, preservesRepeat: true))
        }
        return edits
    }

    /// Complete transfers can be prepared using the actions already in the draft.
    func explicitTransfers() -> [AppleIntelligenceDraftPlan.Edit]? {
        guard !command.contains("?"), !negatesRequestedEdit,
              keys.isEmpty, requestedNote == nil else { return nil }
        let clauses = command.split(separator: ".", omittingEmptySubsequences: true)
        if let heading = clauses.first, clauses.count == 2,
           heading.contains(#/\b(?:need to )?(?:swap|trade|exchange)(?: (?:these|the|following|pairs|jobs|actions|bindings|mappings))*\s*$/#) {
            let pairs = Self.controlMentions(in: String(clauses[1]), focus: nil, model: model)
            let controls = pairs.map(\.value)
            guard controls.count == 4, Set(controls).count == 4, protectedControls.isDisjoint(with: controls),
                  Self.template(in: String(clauses[1]), for: pairs)
                    .wholeMatch(of: #/inputslot (?:goes with|with) inputslot (?:and )?inputslot (?:goes with|with) inputslot/#) != nil,
                  Self.controlMentions(in: String(heading), focus: nil, model: model).allSatisfy({ controls.contains($0.value) })
            else { return nil }
            return [.init(trigger: controls[1], action: "swap", value: controls[0]),
                    .init(trigger: controls[3], action: "swap", value: controls[2])]
        }

        // An explicit instruction to leave another control alone is not a transfer operand.
        let main = command.replacing(#/(?:[.,;]\s*|\s+)(?:leave (?:the )?(?:(?:button|control)\s+\d{1,2}|others|rest) (?:alone|unchanged|as it is)|(?:taste\s+)?\d{1,2} (?:so lassen|bleibt so))\s*[.]?$/#, with: "")
        let operands = Self.controlMentions(in: main, focus: nil, model: model)
        let controls = operands.map(\.value)
        guard controls.count == 2, controls[0] != controls[1] else { return nil }
        let template = Self.template(in: main, for: operands)
            .replacing(#/^(?:please|bitte|stp|por favor) | (?:please|pls|bitte|stp|por favor)$/#, with: "")
        let action: String
        if template.wholeMatch(of: #/(?:swap|trade|exchange)(?: (?:the|whatever|what|assignments|actions|bindings|mappings|jobs|on|of))* inputslot (?:and|with) inputslot(?: are doing)?|inputslot und inputslot sollen ihre (?:funktionen|belegungen|aktionen) tauschen/#) != nil {
            action = "swap"
        } else if template.wholeMatch(of: #/copy (?:(?:the )?(?:action|binding|job|mapping) )?(?:from )?inputslot (?:to|onto) inputslot|what inputslot does let inputslot do that too|was (?:die |der )?inputslot macht soll (?:auf )?inputslot auch gehen/#) != nil {
            action = "copy"
        } else if template.wholeMatch(of: #/move (?:(?:the )?(?:action|binding|job|mapping) )?(?:from )?inputslot (?:to|onto) inputslot|inputslot s (?:job|action|binding|mapping) belongs (?:in|on) inputslot clear the old (?:button|control|input) after moving it/#) != nil {
            action = "move"
        } else {
            return nil
        }
        guard !protectedControls.contains(controls[1]),
              action == "copy" || !protectedControls.contains(controls[0]) else { return nil }
        return [.init(trigger: controls[1], action: action, value: controls[0])]
    }

    enum DescribedTransfer {
        case transfer([ShuttlePhysicalBindingTransfer])
        case clarification(String)
    }

    /// Resolve descriptions against the effective Preview captions on each selected model.
    func describedTransfer(
        scope: ShuttleDraftControlScope, target: AppleIntelligenceDraftTarget
    ) throws -> DescribedTransfer? {
        guard !negatesRequestedEdit, requestedNote == nil,
              let instruction = AssistantRequestSyntax.namedTransfer(instruction),
              let kind = ShuttlePhysicalBindingTransfer.Kind(rawValue: instruction.kind.rawValue) else { return nil }
        let separator = kind == .swap ? #/(?i)\s+(?:and|with|et|avec)\s+/# : #/(?i)\s+(?:to|onto|sur|vers|à)\s+/#

        struct DeviceCaptions {
            let model: ShuttleModel
            let entries: [String: [DiagramPreview.Entry]]
        }
        let devices = scope.devices.map { device in
            let preview = DiagramPreview(model: device.model, bindings: device.bindings, combinations: device.combinations)
            let rows = (preview.buttons + preview.wheel + preview.combinations).filter { $0.action.isAssigned }
            return DeviceCaptions(model: device.model, entries: Dictionary(grouping: rows) { Self.normalizedCaption($0.caption) })
        }

        struct Operand {
            let name: String
            let caption: String
            let control: String?
        }
        func operand(_ text: Substring) -> Operand {
            let name = AssistantRequestSyntax.operand(text)
            let control = ShuttleRequestGrounding(request: name, focus: scope.focus, model: scope.reference).explicitPhysicalControl
            let exact = Self.normalizedCaption(name)
            let shortened = AssistantRequestSyntax.operand(AssistantRequestSyntax.shortenedOperand(name))
            let caption = devices.contains { $0.entries[exact] != nil } ? exact : Self.normalizedCaption(shortened)
            return Operand(name: name, caption: caption, control: control)
        }
        func isRecognized(_ operand: Operand) -> Bool {
            operand.control != nil || (!operand.caption.isEmpty && devices.contains { $0.entries[operand.caption] != nil })
        }
        func matchingPairs(in body: String) -> [(Operand, Operand)] {
            // Consider each separator because a saved description can contain “and” or “with”.
            AssistantRequestSyntax.operandPairs(in: body, separatedBy: separator).compactMap { first, second in
                let source = operand(first)
                let destination = operand(second)
                guard isRecognized(source), isRecognized(destination) else { return nil }
                return (source, destination)
            }
        }

        let body = instruction.body
        var pairs = matchingPairs(in: body)
        if pairs.isEmpty {
            let stripped = AssistantRequestSyntax.removingOperandArticle(body)
                .replacing(#/(?i) (?:mappings?|bindings?|actions?|commandes?|affectations?)$/#, with: "")
            if stripped != body { pairs = matchingPairs(in: stripped) }
        }
        guard pairs.count <= 1 else {
            return .clarification(String(localized: "Which two controls should I use? More than one pair of descriptions matches."))
        }
        guard let (source, destination) = pairs.first else { return nil }

        let profileID: String?
        if case .existing(let id) = target { profileID = id } else { profileID = nil }
        enum ResolvedOperand {
            case control(ShuttleControl)
            case clarification(String)
        }
        var transfers: [ShuttlePhysicalBindingTransfer] = []
        for device in devices {
            let supported = ShuttlePhysicalBindingTransfer.supportedControls(on: device.model)
            func resolve(_ operand: Operand) throws -> ResolvedOperand {
                if let control = operand.control {
                    let numbering = scope.literalNumbers ? nil : scope.reference
                    let key = try DraftControlPlacement.remappedTrigger(control, from: numbering, on: device.model)
                    if let resolved = scope.physicalControl(key, on: device.model), supported.contains(resolved) {
                        return .control(resolved)
                    }
                } else {
                    let matches = device.entries[operand.caption, default: []]
                    if matches.isEmpty {
                        return .clarification(String(localized: "Which control should I use for “\(operand.name)” on \(device.model.name)?"))
                    }
                    if matches.count > 1 {
                        let controls = ListFormatter.localizedString(byJoining: matches.map(\.title))
                        return .clarification(String(localized: "Which control named “\(operand.name)” should I use on \(device.model.name)? It appears on \(controls)."))
                    }
                    if case .control(let control)? = matches.first?.id, supported.contains(control) {
                        return .control(control)
                    }
                }
                return .clarification(String(localized: "Which button or jog direction should I use for “\(operand.name)” on \(device.model.name)?"))
            }

            switch (try resolve(source), try resolve(destination)) {
            case (.clarification(let question), _), (_, .clarification(let question)):
                return .clarification(question)
            case (.control(let from), .control(let to)):
                let protected = try Set(protectedControls.map {
                    try DraftControlPlacement.remappedTrigger($0, from: scope.literalNumbers ? nil : scope.reference, on: device.model)
                })
                guard !protected.contains(to.key), kind == .copy || !protected.contains(from.key) else { return nil }
                guard from != to else {
                    return .clarification(String(localized: "Both references point to \(from.title) on \(device.model.name). Which other control should I use?"))
                }
                transfers.append(.init(kind: kind, model: device.model, profileID: profileID, source: from, destination: to))
            }
        }
        return .transfer(transfers)
    }

    private static func normalizedCaption(_ text: String) -> String {
        fold(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    var combinedTrigger: String? {
        guard requestsCombination, mentionedControls.count >= 2,
              protectedControls.isDisjoint(with: mentionedControls) else { return nil }
        let buttons = Set(mentionedControls.compactMap { key -> Int? in
            guard key.hasPrefix("button-") else { return nil }
            return Int(key.dropFirst("button-".count))
        })
        let wheels = mentionedControls.filter { !$0.hasPrefix("button-") }
        guard wheels.count <= 1 else { return nil }
        let buttonList = buttons.sorted().map(String.init).joined(separator: "+")
        if let group = wheels.first, group == "jog-all" || group == "shuttle-all" {
            guard !buttons.isEmpty, buttons.allSatisfy((1...model.buttonCount).contains) else { return nil }
            return "\(buttonList)|\(group)"
        }
        let key = wheels.first.map { "\(buttonList)|\($0)" } ?? buttonList
        guard let combination = ShuttleCombination(codingKey: TriggerKey(stringValue: key)),
              combination.isValid(for: model) else { return nil }
        return combination.codingKey.stringValue
    }

    private static func template(in text: String, for mentions: [Mention<String>]) -> String {
        var components: [String] = []
        var start = text.startIndex
        for mention in mentions {
            components.append(String(text[start..<mention.range.lowerBound]))
            components.append(" inputslot ")
            start = mention.range.upperBound
        }
        components.append(String(text[start...]))
        return words(in: components.joined()).map(\.value).joined(separator: " ")
    }

    private static func words(in text: String) -> [Mention<String>] {
        text.matches(of: #/[\p{L}\p{N}]+/#).map { .init(range: $0.range, value: String($0.output)) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func label(_ text: String) -> String {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.last == "." { value.removeLast() }
        return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”‘’«» ").union(.whitespacesAndNewlines))
    }

    private static let button = #/\b(?:buttons?|btn|butons?|boutons?|tasten?|boton(?:es)?)\s*[-#]?\s*([1-9][0-9]?)\b/#
    private static let buttonPair = #/\b(?:buttons|boutons|tasten|botones)\s+[1-9][0-9]?(?:\s*,\s*|\s+(?:and|et|und|y)\s+)([1-9][0-9]?)\b/#
    private static let copyButton = #/\blet\s+([1-9][0-9]?)\s+do that too\b/#
    private static let counterclockwise = #/\b(?:jog[- ](?:left|counter[- ]?clockwise|anticlockwise)|counter[- ]?clockwise jog|jog a la (?:izquierda|izq)|(?:jog|molette) vers la gauche|jog gegen den uhrzeigersinn)\b/#
    private static let clockwise = #/\b(?:jog[- ](?:right|clockwise)|clockwise jog|jog a la (?:derecha|dcha|der)|(?:jog|molette) vers la droite|jog im uhrzeigersinn)\b/#
    private static let transition = #/\bshuttle(?:[- ](?:ring[- ])?transition[: ](?:from )?)([-+−]?[0-7])(?:\s*(?::|→|to)\s*)([-+−]?[0-7])\b/#
    private static let position = #/\b(?:shuttle|ring|bague)[- ](?:(?:(?:ring|position|zone|detent) )*)([-+−]?[0-7])\b/#
    private static let labeledPosition = #/\b(?:shuttle|ring|bague)[- ](?:(?:ring|position|zone|detent) )*(left|right|gauche|droite|[lrgd])\s*([1-7])\b/#
    private static let center = #/\b(?:shuttle|ring|bague)(?: ring)? (?:center|centre|neutral)\b/#

    private static func controlMentions(in command: String, focus: String?, model: ShuttleModel,
                                        usesHardwareAliases: Bool = false) -> [Mention<String>] {
        var candidates = command.matches(of: button).map { Mention(range: $0.range, value: "button-\($0.1)") }
        candidates += command.matches(of: buttonPair).map {
            Mention(range: $0.1.startIndex..<$0.1.endIndex, value: "button-\($0.1)")
        }
        if !candidates.isEmpty {
            candidates += command.matches(of: copyButton).map {
                Mention(range: $0.1.startIndex..<$0.1.endIndex, value: "button-\($0.1)")
            }
        }
        candidates += command.matches(of: counterclockwise).map { .init(range: $0.range, value: "jog-left") }
        candidates += command.matches(of: clockwise).map { .init(range: $0.range, value: "jog-right") }
        if usesHardwareAliases {
            let left = #/\b(?:(?:jog[ -]?(?:wheel|rad)s?|molette du jog|rueda del jog) (?:gegen den uhrzeigersinn|dans le sens antihoraire|en sentido antihorario)|(?:counter[- ]?clockwise|anticlockwise) (?:on the )?jog[ -]?wheel)\b/#
            let right = #/\b(?:(?:jog[ -]?(?:wheel|rad)s?|molette du jog|rueda del jog) (?:im uhrzeigersinn|dans le sens horaire|en sentido horario)|clockwise (?:on the )?jog[ -]?wheel)\b/#
            candidates += command.matches(of: left).map { .init(range: $0.range, value: "jog-left") }
            candidates += command.matches(of: right).map { .init(range: $0.range, value: "jog-right") }
        }
        candidates += command.matches(of: #/\b(?:jog-all|(?:both|all) jog directions|jog in either direction)\b/#)
            .map { .init(range: $0.range, value: "jog-all") }
        candidates += command.matches(of: #/\b(?:shuttle-all|(?:all|every) (?:non-center )?(?:shuttle|ring) (?:positions?|zones?|detents?))\b/#)
            .map { .init(range: $0.range, value: "shuttle-all") }
        candidates += command.matches(of: center).map { .init(range: $0.range, value: ShuttleControl.shuttle(0).key) }
        candidates += command.matches(of: position).compactMap { match in
            Int(match.1.replacingOccurrences(of: "−", with: "-")).map { .init(range: match.range, value: ShuttleControl.shuttle($0).key) }
        }
        candidates += command.matches(of: labeledPosition).compactMap { match in
            let left = match.1.hasPrefix("l") || match.1.hasPrefix("g")
            return Int(match.2).map { .init(range: match.range, value: ShuttleControl.shuttle(left ? -$0 : $0).key) }
        }
        candidates += command.matches(of: transition).compactMap { match in
            guard let from = Int(match.1.replacingOccurrences(of: "−", with: "-")),
                  let to = Int(match.2.replacingOccurrences(of: "−", with: "-")), from != to else { return nil }
            return .init(range: match.range, value: ShuttleControl.shuttleTransition(from: from, to: to).key)
        }
        if let focus {
            candidates += AssistantRequestSyntax.focusRanges(in: command).map { .init(range: $0, value: focus) }
        }
        let positions: [WheelButtonPosition: [String]] = [
            .left: ["button to the left of the wheel", "left-side button"],
            .aboveLeft: ["button above and to the left of the wheel", "button above the wheel on the left"],
            .aboveCenter: ["center button above the wheel", "button above the center of the wheel"],
            .aboveRight: ["button above and to the right of the wheel", "button above the wheel on the right"],
            .right: ["button to the right of the wheel", "right-side button"],
        ]
        for wheelPosition in WheelButtonPosition.allCases {
            for alias in [wheelPosition.controlKey] + (positions[wheelPosition] ?? []) {
                for range in command.ranges(of: alias) {
                    candidates.append(.init(range: range, value: ShuttleControl.button(wheelPosition.number(on: model)).key))
                }
            }
        }
        let ordered = candidates.sorted { lhs, rhs in
            if lhs.range.lowerBound == rhs.range.lowerBound { return lhs.range.upperBound > rhs.range.upperBound }
            return lhs.range.lowerBound < rhs.range.lowerBound
        }
        var mentions: [Mention<String>] = []
        for candidate in ordered where mentions.last?.range.overlaps(candidate.range) != true {
            mentions.append(candidate)
        }
        return mentions
    }

    private static let namedKey = #/(?:f(?:2[0-4]|1\d|[1-9])|left arrow|right arrow|up arrow|down arrow|flecha izquierda|flecha derecha|pfeil links|pfeil rechts|space(?: bar)?|spacebar|espace|espacio|leertaste|escape|esc|echap|return|enter|tab|home|end|delete|backspace|page up|page down|[←→↑↓])(?![\p{L}\p{N}+])/#
    private static let characterKey = #/\b(?:to|send|hit|press|touche|taste|tecla)\s+([a-z0-9])(?=[.!?,;]|$|\s+(?:and|on|for|please|pls)\b)/#

    /// A localized modifier and a one-letter word can occur next to each other in prose.
    static func isUnambiguousLiteral(_ value: String, quoted: Bool) -> Bool {
        let folded = fold(value)
        let parts = folded.split(whereSeparator: \.isWhitespace)
        guard parts.count > 1, let key = parts.last, key.count == 1,
              key.allSatisfy({ $0.isLetter || $0.isNumber }),
              folded.wholeMatch(of: AssistantRequestSyntax.chord) != nil else { return true }
        return quoted || folded.contains { "+–-⌘⌃⌥⇧".contains($0) }
    }

    private static func keyMentions(in command: String, excluding controls: [Range<String.Index>],
                                    requiresMarkedSingleCharacterChord: Bool) -> [Mention<String>] {
        var result: [Mention<String>] = []
        let marked = requiresMarkedSingleCharacterChord ? AssistantRequestSyntax.quotedRanges(in: command) : []
        let characters = command.matches(of: characterKey).map { $0.1.startIndex..<$0.1.endIndex }
        for range in command.matches(of: AssistantRequestSyntax.chord).map(\.range) + command.matches(of: namedKey).map(\.range) + characters {
            if range.lowerBound > command.startIndex {
                let previous = command[command.index(before: range.lowerBound)]
                guard !previous.isLetter, !previous.isNumber, previous != "+", !"⌘⌃⌥⇧".contains(previous) else { continue }
            }
            guard !controls.contains(where: { $0.overlaps(range) }),
                  !result.contains(where: { $0.range.overlaps(range) }) else { continue }
            let value = String(command[range])
            let quoted = marked.contains { AssistantRequestSyntax.operand(command[$0]) == value }
            guard !requiresMarkedSingleCharacterChord || isUnambiguousLiteral(value, quoted: quoted) else { continue }
            let key = keyName(value)
            if AppleIntelligenceDraft.shortcut(for: key) != nil { result.append(.init(range: range, value: key)) }
        }
        return result
    }

    private static func keyName(_ name: String) -> String {
        switch name {
        case "esc", "echap": return "Escape"
        case "espace", "espacio", "leertaste": return "Space"
        case "flecha izquierda", "pfeil links", "←": return "Left Arrow"
        case "flecha derecha", "pfeil rechts", "→": return "Right Arrow"
        case "↑": return "Up Arrow"
        case "↓": return "Down Arrow"
        default:
            return AssistantRequestSyntax.canonicalChord(name)
        }
    }

    private static let assignmentWords: Set<String> = [
        "please", "pls", "map", "bind", "assign", "set", "change", "make", "give", "put", "hit", "send",
        "when", "press", "turn", "to", "on", "a", "the", "key", "shortcut", "and", "thats", "that", "s", "it", "should",
        "just", "only", "button", "control", "for", "use", "with", "instead", "stp", "tap",
        "boutons", "gauche", "droite", "annuler", "retablir", "undo", "redo",
        "associe", "a", "place", "pour", "envoie", "et",
        "mets", "mettre", "assigne", "la", "le", "touche", "sur", "bouton", "juste", "celui", "reste", "pareil",
        "pon", "asigna", "el", "tecla", "al", "con", "solo", "y", "otro", "sentido", "dejalo", "como", "esta",
        "hacia", "lado", "tal", "cual", "mover", "mach", "setze", "leg", "die", "taste", "auf", "nur", "und", "bitte",
    ]
    private static let combinationWords: Set<String> = [
        "while", "i", "hold", "holding", "held", "together", "both", "simultaneously", "combination", "chord", "of",
        "maintiens", "ensemble", "les", "halte", "juntos", "mantengo",
    ]
}
