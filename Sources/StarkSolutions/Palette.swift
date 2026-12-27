import SwiftUI

/// The original white, gray and blue palette is the default. System-resolved
/// swatches make the same hierarchy usable in the optional dark appearance.
extension Color {
    static let surface = adaptive(0xFFFFFF, 0x141C2B)
    static let ink = adaptive(0x182335, 0xF4F7FF)
    static let secondaryInk = adaptive(0x526079, 0xBBC8E3)
    static let mutedInk = adaptive(0x62708A, 0xA5B7D5)
    static let accentBlue = Color(hex: 0x125CDA)
    static let strongBlue = adaptive(0x0B4AB9, 0x93C5FF)
    static let powder = adaptive(0xEAF2FF, 0x203B65)
    static let panel = adaptive(0xF5F7FA, 0x1B263A)
    static let dividerLine = adaptive(0xDCE2EB, 0x354764)
    static let alertInk = adaptive(0x94330E, 0xFFB793)

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255,
                           green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }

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
                    .fill(primary ? Color.accentBlue : .surface)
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
