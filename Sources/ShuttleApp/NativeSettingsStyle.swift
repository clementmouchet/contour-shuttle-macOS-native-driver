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
    private func standardSettingsButton(prominent: Bool) -> some View {
        if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered)
        }
    }
}
