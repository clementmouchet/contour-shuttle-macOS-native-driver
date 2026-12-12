import SwiftUI

struct MappingViewPicker: View {
    static let segmentHeight: CGFloat = 26

    @Binding var selection: MappingViewMode
    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var focusedMode: MappingViewMode?

    private let modes: [MappingViewMode] = [.diagram, .preview, .list]

    var body: some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            glassPicker
        } else {
            standardPicker
        }
        #else
        standardPicker
        #endif
    }

    private var standardPicker: some View {
        Picker("Mapping View", selection: $selection) {
            ForEach(modes, id: \.self) { mode in
                label(for: mode).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .frame(height: Self.segmentHeight)
    }

    #if HAS_LIQUID_GLASS
    @available(macOS 26.0, *)
    private var glassPicker: some View {
        let inset: CGFloat = 2
        let segmentRadius: CGFloat = 6
        return HStack(spacing: 0) {
            ForEach(modes, id: \.self) { mode in
                let selected = selection == mode
                let focused = focusedMode == mode
                Button {
                    selection = mode
                } label: {
                    label(for: mode)
                        .lineLimit(1)
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .padding(.horizontal, 10)
                        .frame(height: Self.segmentHeight)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: segmentRadius).fill(Color.accentColor.opacity(0.18))
                            }
                        }
                        .overlay {
                            if selected || focused {
                                RoundedRectangle(cornerRadius: segmentRadius)
                                    .strokeBorder(Color.accentColor.opacity(focused ? 1 : 0.55), lineWidth: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focusedMode, equals: mode)
                .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
                    moveSelection(with: press, from: mode)
                }
            }
        }
        .padding(inset)
        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: segmentRadius + inset))
        .fixedSize()
        .accessibilityRepresentation { standardPicker }
    }

    private func moveSelection(with press: KeyPress, from mode: MappingViewMode) -> KeyPress.Result {
        guard focusedMode == mode, let index = modes.firstIndex(of: mode) else { return .ignored }
        let movesForward = (press.key == .rightArrow) == (layoutDirection == .leftToRight)
        let next = index + (movesForward ? 1 : -1)
        if modes.indices.contains(next) {
            selection = modes[next]
            focusedMode = modes[next]
        }
        return .handled
    }
    #endif

    private func label(for mode: MappingViewMode) -> Text {
        switch mode {
        case .diagram: Text("Diagram")
        case .preview: Text("Preview")
        case .list: Text("List")
        }
    }
}
