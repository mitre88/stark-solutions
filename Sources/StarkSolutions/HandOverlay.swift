import SwiftUI
import StarkCore

/// Keep high-frequency image changes local to the preview. The gesture guide,
/// menu and energy settings do not subscribe to individual video images.
struct HandOverlay: View {
    @ObservedObject var viewfinder: Viewfinder
    var loading: Bool

    var body: some View {
        ZStack {
            Color(hex: 0x142034)
            if let frame = viewfinder.frame, let image = frame.image {
                Image(decorative: image, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .overlay {
                        ForEach(frame.hands.indices, id: \.self) { index in
                            Skeleton(points: frame.hands[index].points, secondary: index > 0)
                        }
                    }
            } else if loading {
                VStack(spacing: 12) {
                    ProgressView().controlSize(.small).tint(.white)
                    Text("Iniciando la cámara integrada…").foregroundStyle(.white)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct Skeleton: View {
    let points: [Joint: CGPoint]
    let secondary: Bool

    private static let chains: [[Joint]] = [
        [.wrist, .thumbCMC, .thumbMP, .thumbIP, .thumbTip],
        [.wrist, .indexMCP, .indexPIP, .indexDIP, .indexTip],
        [.indexMCP, .middleMCP, .middlePIP, .middleDIP, .middleTip],
        [.middleMCP, .ringMCP, .ringPIP, .ringDIP, .ringTip],
        [.ringMCP, .littleMCP, .littlePIP, .littleDIP, .littleTip],
        [.littleMCP, .wrist]
    ]

    var body: some View {
        Canvas { context, size in
            let signal = Color(hex: secondary ? 0xFFCD6C : 0x75C7FF)
            let positions = points.mapValues { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            var bones = Path()
            for chain in Self.chains {
                for (a, b) in zip(chain, chain.dropFirst()) {
                    if let from = positions[a], let to = positions[b] {
                        bones.move(to: from)
                        bones.addLine(to: to)
                    }
                }
            }
            context.stroke(bones, with: .color(.black.opacity(0.45)), lineWidth: 5)
            context.stroke(bones, with: .color(signal), lineWidth: 2.5)
            for (joint, point) in positions {
                let tip = joint == .indexTip || joint == .thumbTip
                let r: CGFloat = tip ? 6 : 4
                let rect = CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)
                if tip {
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -9, dy: -9)), with: .color(signal.opacity(0.23)))
                }
                context.fill(Path(ellipseIn: rect), with: .color(tip ? .white : .ink))
                context.stroke(Path(ellipseIn: rect), with: .color(signal), lineWidth: 1.6)
            }
        }
    }
}
