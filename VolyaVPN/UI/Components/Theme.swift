import SwiftUI
import UIKit

extension Color {
    static let volyaPrimary = Color(hex: 0x6C5CE7)
    static let volyaIndigo = Color(hex: 0x818CF8)
    static let volyaSecondary = Color(hex: 0x00CEC9)
    static let volyaBackground = Color(hex: 0x0D1117)
    static let volyaSurface = Color(hex: 0x161B22)
    static let volyaOnSurface = Color(hex: 0xE6EDF3)
    static let volyaConnected = Color(hex: 0x2ECC71)
    static let volyaDisconnected = Color(hex: 0x95A5A6)
    static let volyaError = Color(hex: 0xE74C3C)

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum Theme {
    static func configureAppearance() {
        let background = UIColor(Color.volyaBackground)
        let foreground = UIColor(Color.volyaOnSurface)

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = background
        navigation.shadowColor = .clear
        navigation.titleTextAttributes = [.foregroundColor: foreground]
        navigation.largeTitleTextAttributes = [.foregroundColor: foreground]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
    }
}

struct ScreenBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.volyaBackground.ignoresSafeArea())
            .foregroundStyle(Color.volyaOnSurface)
    }
}

extension View {
    func screenBackground() -> some View {
        modifier(ScreenBackground())
    }
}
