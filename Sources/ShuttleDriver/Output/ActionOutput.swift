import AppKit
import Carbon.HIToolbox
import CoreGraphics
import IOKit.hidsystem

struct ActionOutput {
    private let source = CGEventSource(stateID: .privateState)
    private let hidSource = CGEventSource(stateID: .hidSystemState)

    private static let modifierKeys: [(flag: CGEventFlags, key: CGKeyCode, sides: UInt64, left: UInt64)] = [
        (.maskControl, CGKeyCode(kVK_Control), UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK), UInt64(NX_DEVICELCTLKEYMASK)),
        (.maskAlternate, CGKeyCode(kVK_Option), UInt64(NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK), UInt64(NX_DEVICELALTKEYMASK)),
        (.maskShift, CGKeyCode(kVK_Shift), UInt64(NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK), UInt64(NX_DEVICELSHIFTKEYMASK)),
        (.maskCommand, CGKeyCode(kVK_Command), UInt64(NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK), UInt64(NX_DEVICELCMDKEYMASK)),
    ]

    static let supportedModifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand]

    func key(_ keyCode: UInt16, pressed: Bool, flags: CGEventFlags, targetPID: pid_t? = nil, autorepeat: Bool = false) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: pressed) else { return }
        event.flags = flags
        if autorepeat { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        post(event, targetPID: targetPID)
    }

    func modifierChanges(from previous: CGEventFlags, to next: CGEventFlags) {
        var synthetic = previous
        // Keep unrelated hardware modifiers and caps lock in the emitted flags.
        var hardware = CGEventSource.flagsState(.hidSystemState)
        for key in Self.modifierKeys where previous.contains(key.flag) {
            // The left-side bit may belong to our earlier synthetic key-down.
            hardware.subtract(CGEventFlags(rawValue: key.left))
            if hardware.rawValue & key.sides == 0 { hardware.subtract(key.flag) }
        }
        for key in Self.modifierKeys where previous.contains(key.flag) != next.contains(key.flag) {
            let isDown = next.contains(key.flag)
            if isDown { synthetic.insert(key.flag) } else { synthetic.remove(key.flag) }
            guard let event = CGEvent(keyboardEventSource: hidSource, virtualKey: key.key, keyDown: isDown) else { continue }
            let sides = Self.modifierKeys.reduce(UInt64(0)) {
                synthetic.contains($1.flag) ? $0 | $1.left : $0
            }
            event.type = .flagsChanged
            event.flags = hardware.union(synthetic).union(CGEventFlags(rawValue: sides))
            event.post(tap: .cghidEventTap)
        }
    }

    func scroll(_ direction: ScrollDirection, lines: Int, flags: CGEventFlags) {
        scroll(direction, amount: Int32(min(max(lines, 1), 200)), units: .line, flags: flags)
    }

    func scrollPixels(_ direction: ScrollDirection, pixels: Int, flags: CGEventFlags) {
        guard pixels > 0 else { return }
        scroll(direction, amount: Int32(clamping: pixels), units: .pixel, flags: flags)
    }

    private func scroll(_ direction: ScrollDirection, amount: Int32, units: CGScrollEventUnit, flags: CGEventFlags) {
        let axes = direction.axes
        guard let event = CGEvent(
            scrollWheelEvent2Source: source, units: units, wheelCount: 2,
            wheel1: axes.vertical * amount, wheel2: axes.horizontal * amount, wheel3: 0
        ) else { return }
        event.flags = CGEventSource.flagsState(.hidSystemState).union(flags)
        event.post(tap: .cghidEventTap)
    }

    func mouse(_ action: MouseAction, pressed: Bool? = nil, flags: CGEventFlags) {
        guard let location = CGEvent(source: nil)?.location else { return }
        let button = action.buttonNumber
        let eventFlags = CGEventSource.flagsState(.hidSystemState).union(flags)
        if let pressed {
            mouseButton(button, isDown: pressed, at: location, clicks: 1, flags: eventFlags)
        } else {
            let clicks: Int64
            switch action {
            case .doubleClick, .rightDoubleClick: clicks = 2
            case .tripleClick: clicks = 3
            default: clicks = 1
            }
            for click in 1...clicks {
                mouseButton(button, isDown: true, at: location, clicks: click, flags: eventFlags)
                mouseButton(button, isDown: false, at: location, clicks: click, flags: eventFlags)
            }
        }
    }

    private func mouseButton(_ number: Int64, isDown: Bool, at location: CGPoint, clicks: Int64, flags: CGEventFlags) {
        let button: CGMouseButton
        let type: CGEventType
        switch number {
        case 0:
            button = .left
            type = isDown ? .leftMouseDown : .leftMouseUp
        case 1:
            button = .right
            type = isDown ? .rightMouseDown : .rightMouseUp
        default:
            button = .center
            type = isDown ? .otherMouseDown : .otherMouseUp
        }
        guard let event = CGEvent(mouseEventSource: hidSource, mouseType: type, mouseCursorPosition: location, mouseButton: button)
        else { return }
        event.setIntegerValueField(.mouseEventButtonNumber, value: number)
        event.setIntegerValueField(.mouseEventClickState, value: clicks)
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    func system(_ action: SystemAction) {
        if action.adjustsOutputVolume {
            if SystemAudio.perform(action) { return }
            guard CGPreflightPostEventAccess() else { return }
        }

        let key: Int32
        switch action {
        case .volumeUp: key = NX_KEYTYPE_SOUND_UP
        case .volumeDown: key = NX_KEYTYPE_SOUND_DOWN
        case .mute: key = NX_KEYTYPE_MUTE
        case .brightnessUp: key = NX_KEYTYPE_BRIGHTNESS_UP
        case .brightnessDown: key = NX_KEYTYPE_BRIGHTNESS_DOWN
        case .playPause: key = NX_KEYTYPE_PLAY
        case .nextTrack: key = NX_KEYTYPE_NEXT
        case .previousTrack: key = NX_KEYTYPE_PREVIOUS
        case .eject: key = NX_KEYTYPE_EJECT
        case .lockComputer, .logOut, .switchUser, .sleep, .restart, .shutDown:
            SessionSystemControls.perform(action)
            return
        case .energyMode:
            EnergySystemControls.openSettings()
            return
        default:
            DesktopSystemControls.perform(action)
            return
        }
        for state in [NX_KEYDOWN, NX_KEYUP] {
            let phase = state << 8
            let flags = action.adjustsOutputVolume ? NSEvent.ModifierFlags(rawValue: UInt(phase)) : []
            let event = NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: 0, context: nil, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS),
                data1: Int((key << 16) | phase), data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    func typeText(_ text: String, targetPID: pid_t) {
        // Send short UTF-16 strings and keep surrogate pairs in the same event.
        var units: [UniChar] = []
        units.reserveCapacity(16)
        for scalar in text.unicodeScalars {
            let next = String(scalar).utf16
            if units.count + next.count > 16 {
                typeTextUnits(units, targetPID: targetPID)
                units.removeAll(keepingCapacity: true)
            }
            units.append(contentsOf: next)
        }
        typeTextUnits(units, targetPID: targetPID)
    }

    private func typeTextUnits(_ units: [UniChar], targetPID: pid_t) {
        guard !units.isEmpty,
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else { return }
        units.withUnsafeBufferPointer { buffer in
            for event in [down, up] {
                event.flags = []
                event.keyboardSetUnicodeString(stringLength: buffer.count, unicodeString: buffer.baseAddress)
                event.postToPid(targetPID)
            }
        }
    }

    func openApplication(_ url: URL) {
        let path = url.standardizedFileURL.path
        // System application locations exported by Contour can include a Cryptex mount.
        let cryptex = "/System/Volumes/Preboot/Cryptexes/App"
        let destination = path.hasPrefix(cryptex + "/System/Applications/") && Bundle(url: url) == nil
            ? URL(fileURLWithPath: String(path.dropFirst(cryptex.count)))
            : url
        NSWorkspace.shared.openApplication(at: destination, configuration: NSWorkspace.OpenConfiguration())
    }

    func openWebsite(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    private func post(_ event: CGEvent, targetPID: pid_t?) {
        if let targetPID {
            event.postToPid(targetPID)
        } else {
            event.post(tap: .cghidEventTap)
        }
    }
}

extension MouseAction {
    var buttonNumber: Int64 {
        switch self {
        case .rightClick, .rightDoubleClick, .rightClickLock: 1
        case .middleClick: 2
        case .fourthClick: 3
        case .fifthClick: 4
        default: 0
        }
    }

    var locksButton: Bool {
        self == .clickLock || self == .rightClickLock
    }
}
