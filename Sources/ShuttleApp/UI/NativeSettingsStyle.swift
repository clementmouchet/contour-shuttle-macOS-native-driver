import SwiftUI

extension View {
    @ViewBuilder
    func nativeSettingsButton(prominent: Bool = false) -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            if prominent {
                buttonStyle(.glassProminent)
            } else {
                buttonStyle(.glass)
            }
        } else {
            standardSettingsButton(prominent: prominent)
        }
        #else
        standardSettingsButton(prominent: prominent)
        #endif
    }

    @ViewBuilder
    func nativeSettingsButton(fallback: some PrimitiveButtonStyle) -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(fallback)
        }
        #else
        buttonStyle(fallback)
        #endif
    }

    @ViewBuilder
    func nativeSettingsMenu(compact: Bool = false) -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            menuStyle(.button)
                .modifier(SettingsGlassDropdown(compact: compact))
        } else {
            standardSettingsMenu(compact: compact)
        }
        #else
        standardSettingsMenu(compact: compact)
        #endif
    }

    @ViewBuilder
    func nativeSettingsPicker(fallback: some PickerStyle = DefaultPickerStyle()) -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            pickerStyle(.menu)
                .modifier(SettingsGlassDropdown())
        } else {
            pickerStyle(fallback)
        }
        #else
        pickerStyle(fallback)
        #endif
    }

    @ViewBuilder
    func nativeSettingsGlass(in shape: some Shape, tint: Color? = nil, fallback: some ShapeStyle = Color.clear,
                             visible: Bool = true) -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            glassEffect(visible ? .regular.tint(tint).interactive() : .identity, in: shape)
        } else {
            background { if visible { shape.fill(fallback) } }
        }
        #else
        background { if visible { shape.fill(fallback) } }
        #endif
    }

    @ViewBuilder
    func nativeSettingsGlassContainer() -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func nativeSettingsBadge() -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            glassEffect(.regular, in: Capsule())
        } else {
            background(.quaternary.opacity(0.48), in: Capsule())
        }
        #else
        background(.quaternary.opacity(0.48), in: Capsule())
        #endif
    }

    @ViewBuilder
    private func standardSettingsMenu(compact: Bool) -> some View {
        if compact {
            menuStyle(.borderlessButton)
        } else {
            self
        }
    }

    @ViewBuilder
    private func standardSettingsButton(prominent: Bool) -> some View {
        if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}

struct NativeSettingsPicker<Selection: Hashable, Fallback: PickerStyle, Content: View>: View {
    private let title: Text
    private let selection: Binding<Selection>
    private let fallback: Fallback
    private let content: () -> Content

    init(_ title: LocalizedStringKey, selection: Binding<Selection>,
         fallback: Fallback = DefaultPickerStyle(), @ViewBuilder content: @escaping () -> Content) {
        self.init(Text(title), selection: selection, fallback: fallback, content: content)
    }

    init(_ title: Text, selection: Binding<Selection>,
         fallback: Fallback = DefaultPickerStyle(), @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.selection = selection
        self.fallback = fallback
        self.content = content
    }

    private var picker: some View {
        Picker(selection: selection, content: content) { title }
    }

    var body: some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            LabeledContent {
                picker.labelsHidden().nativeSettingsPicker(fallback: fallback)
            } label: {
                title
            }
        } else {
            picker.pickerStyle(fallback)
        }
        #else
        picker.pickerStyle(fallback)
        #endif
    }
}

#if HAS_LIQUID_GLASS
@available(macOS 26.0, *)
private struct SettingsGlassDropdown: ViewModifier {
    @Environment(\.controlSize) private var controlSize
    var compact = false

    func body(content: Content) -> some View {
        if compact {
            content
                .buttonStyle(.borderless)
                .frame(width: 21, height: 24)
                .glassEffect(.regular.interactive(), in: Circle())
        } else {
            let metrics = buttonMetrics
            content
                .buttonStyle(.borderless)
                .padding(.horizontal, metrics.horizontal)
                .padding(.vertical, metrics.vertical)
                .glassEffect(.regular.interactive(), in: metrics.shape)
        }
    }

    // Match the insets and shape of the native glass button at each control size.
    private var buttonMetrics: (horizontal: CGFloat, vertical: CGFloat, shape: ButtonBorderShape) {
        switch controlSize {
        case .mini: (8, 1, .roundedRectangle(radius: 4))
        case .small: (10, 3, .roundedRectangle(radius: 5))
        case .large: (14, 6, .capsule)
        case .extraLarge: (18, 10, .capsule)
        default: (12, 4, .roundedRectangle(radius: 6))
        }
    }
}
#endif
