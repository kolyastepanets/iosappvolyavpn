import SwiftUI

struct BrandWordmark: View {
    var size: CGFloat = 22

    var body: some View {
        (Text("Volya").foregroundColor(.volyaIndigo) + Text("VPN").foregroundColor(.white))
            .font(.system(size: size, weight: .bold))
            .kerning(-0.5)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("VolyaVPN")
    }
}

struct AppHeader<Trailing: View>: View {
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 4) {
            BrandWordmark()
            Spacer(minLength: 16)
            trailing
        }
        .frame(height: 52)
        .padding(.leading, 20)
        .padding(.trailing, 8)
    }
}

extension AppHeader where Trailing == EmptyView {
    init() {
        self.init { EmptyView() }
    }
}

struct HeaderIconButton: View {
    let systemName: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(Color.volyaOnSurface)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

struct FlagView: View {
    let country: String
    var width: CGFloat = 28

    var body: some View {
        Group {
            switch country.lowercased() {
            case "ukraine":
                VStack(spacing: 0) {
                    Color(hex: 0x0057B7)
                    Color(hex: 0xFFD700)
                }
            case "usa":
                UnitedStatesFlag()
            default:
                ZStack {
                    Color.volyaSurface
                    Image(systemName: "globe")
                        .font(.system(size: width * 0.45))
                        .foregroundStyle(Color.volyaOnSurface.opacity(0.7))
                }
            }
        }
        .frame(width: width, height: width * 2 / 3)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.15), lineWidth: 0.5))
        .accessibilityHidden(true)
    }
}

private struct UnitedStatesFlag: View {
    var body: some View {
        GeometryReader { proxy in
            let stripe = proxy.size.height / 13
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<13, id: \.self) { index in
                        (index.isMultiple(of: 2) ? Color(hex: 0xB22234) : Color.white)
                            .frame(height: stripe)
                    }
                }
                Color(hex: 0x3C3B6E)
                    .frame(width: proxy.size.width * 0.4, height: stripe * 7)
            }
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = 48
    var fontSize: CGFloat = 15

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .foregroundStyle(Color.white.opacity(isEnabled ? 1 : 0.5))
            .background(
                Capsule().fill(Color.volyaPrimary.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.35))
            )
    }
}

struct OutlinedButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .foregroundStyle(Color.volyaOnSurface.opacity(isEnabled ? 0.85 : 0.4))
            .background(Capsule().fill(Color.white.opacity(configuration.isPressed ? 0.06 : 0)))
            .overlay(Capsule().stroke(Color.volyaOnSurface.opacity(0.3), lineWidth: 1))
    }
}

struct OutlinedField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    var isSecure = false
    var contentType: UITextContentType?
    var keyboard: UIKeyboardType = .default

    var body: some View {
        Group {
            if isSecure {
                SecureField(title, text: $text)
            } else {
                TextField(title, text: $text)
                    .keyboardType(keyboard)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
        }
        .textContentType(contentType)
        .padding(.horizontal, 16)
        .frame(height: 54)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.volyaOnSurface.opacity(0.35), lineWidth: 1))
    }
}

struct OrDivider: View {
    var body: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Color.volyaOnSurface.opacity(0.2)).frame(height: 1)
            Text("or")
                .font(.footnote)
                .foregroundStyle(Color.volyaOnSurface.opacity(0.6))
            Rectangle().fill(Color.volyaOnSurface.opacity(0.2)).frame(height: 1)
        }
    }
}

struct Card<Content: View>: View {
    var borderColor: Color?
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.volyaSurface))
            .overlay {
                if let borderColor {
                    RoundedRectangle(cornerRadius: 16).stroke(borderColor, lineWidth: 2)
                }
            }
    }
}

struct ToastModifier: ViewModifier {
    @Binding var message: String?
    var duration: TimeInterval = 4

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Color.volyaOnSurface)
                    .multilineTextAlignment(.leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x2D333B)))
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onTapGesture { self.message = nil }
                    .task(id: message) {
                        try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                        if self.message == message { self.message = nil }
                    }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: message)
    }
}

extension View {
    func toast(_ message: Binding<String?>, duration: TimeInterval = 4) -> some View {
        modifier(ToastModifier(message: message, duration: duration))
    }
}

struct CenteredScrollView<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: proxy.size.height)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

enum Gigabytes {
    static let bytesPerGigabyte = 1_073_741_824.0

    static func format(_ bytes: Int64, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        formatter.usesGroupingSeparator = false
        return formatter.string(from: NSNumber(value: Double(bytes) / bytesPerGigabyte)) ?? "0"
    }
}
