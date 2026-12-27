import SwiftUI

/// The studio deliberately uses a light surface, including in a dark desktop.
extension Color {
    static let ink = Color(hex: 0x182335)
    static let secondaryInk = Color(hex: 0x526079)
    static let mutedInk = Color(hex: 0x62708A)
    static let accentBlue = Color(hex: 0x125CDA)
    static let strongBlue = Color(hex: 0x0B4AB9)
    static let powder = Color(hex: 0xEAF2FF)
    static let panel = Color(hex: 0xF5F7FA)
    static let dividerLine = Color(hex: 0xDCE2EB)
    static let alertInk = Color(hex: 0x94330E)

    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Color.dividerLine).frame(height: 1)
    }
}

struct StudioButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(primary ? Color.white : .ink)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background {
                RoundedRectangle(cornerRadius: 11)
                    .fill(primary ? Color.accentBlue : .white)
                    .shadow(color: (primary ? Color.strongBlue : .ink).opacity(0.10), radius: 3, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .stroke(primary ? Color.strongBlue.opacity(0.35) : .dividerLine)
            }
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.48)
    }
}
