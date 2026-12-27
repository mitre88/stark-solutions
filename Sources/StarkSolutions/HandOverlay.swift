import SwiftUI
import StarkCore

extension Color {
    static let signal = Color(red: 0.40, green: 0.95, blue: 0.80)
    static let ink = Color(red: 0.046, green: 0.088, blue: 0.12)
    static let quiet = Color(red: 0.66, green: 0.73, blue: 0.78)
}

struct HandOverlay: View {
    @ObservedObject var viewfinder: Viewfinder
    var loading: Bool
    var guide: Guide

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
            if let frame = viewfinder.frame {
                Image(decorative: frame.image, scale: 1)
                    .resizable().aspectRatio(contentMode: .fit)
                    .overlay {
                        if let pose = frame.pose {
                            Skeleton(points: pose.points)
                        }
                    }
            } else {
                blueprint
                if loading {
                    Color.ink.opacity(0.8)
                    VStack(spacing: 14) {
                        ProgressView()
                        Text("Esperando acceso a la cámara…")
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.10)) }
        .accessibilityHidden(true)
    }

    private var blueprint: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var grid = Path()
            for x in stride(from: 12.0, to: size.width, by: 24) {
                for y in stride(from: 12.0, to: size.height, by: 24) {
                    grid.addEllipse(in: CGRect(x: x, y: y, width: 1.4, height: 1.4))
                }
            }
            context.fill(grid, with: .color(.white.opacity(0.15)))
            for r in [0.33, 0.44] {
                let radius = r * size.height
                let circle = CGRect(x: center.x - radius, y: center.y - radius,
                                    width: 2 * radius, height: 2 * radius)
                context.stroke(Path(ellipseIn: circle), with: .color(.signal.opacity(0.17)),
                               style: StrokeStyle(lineWidth: 1, dash: r < 0.4 ? [3, 6] : []))
            }
            for x in [22.0, size.width - 22] {
                for y in [22.0, size.height - 22] {
                    var corner = Path()
                    corner.move(to: CGPoint(x: x + (x < center.x ? 16 : -16), y: y))
                    corner.addLine(to: CGPoint(x: x, y: y))
                    corner.addLine(to: CGPoint(x: x, y: y + (y < center.y ? 16 : -16)))
                    context.stroke(corner, with: .color(.signal.opacity(0.65)), lineWidth: 2)
                }
            }
        }
        .overlay {
            Skeleton(points: Skeleton.example(for: guide))
                .aspectRatio(16 / 9, contentMode: .fit)
        }
    }
}

private struct Skeleton: View {
    let points: [Joint: CGPoint]

    // Normalized illustration, never passed to the recognition or output pipeline.
    static func example(for guide: Guide) -> [Joint: CGPoint] {
        var points: [(Double, Double)] = [
            (0.51, 0.87),
            (0.44, 0.77), (0.39, 0.67), (0.36, 0.54), (0.35, 0.41),
            (0.46, 0.55), (0.445, 0.40), (0.40, 0.34), (0.36, 0.39),
            (0.51, 0.48), (0.50, 0.31), (0.49, 0.20), (0.48, 0.11),
            (0.56, 0.50), (0.57, 0.33), (0.58, 0.23), (0.59, 0.16),
            (0.61, 0.56), (0.64, 0.45), (0.66, 0.38), (0.68, 0.32)
        ]
        if guide == .pointer || guide == .scroll || guide == .swipe {
            points[2...4] = [(0.39, 0.66), (0.35, 0.60), (0.31, 0.55)]
            points[6...8] = [(0.44, 0.37), (0.43, 0.26), (0.42, 0.16)]
        }
        if guide != .zoom {
            points[18...20] = [(0.626, 0.47), (0.633, 0.55), (0.60, 0.65)]
            if guide != .swipe {
                points[14...16] = [(0.57, 0.39), (0.585, 0.50), (0.565, 0.61)]
                if guide != .scroll {
                    points[10...12] = [(0.515, 0.36), (0.535, 0.47), (0.52, 0.58)]
                }
            }
        }
        return Dictionary(uniqueKeysWithValues: zip(Joint.allCases, points.map { CGPoint(x: $0.0, y: $0.1) }))
    }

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
            context.stroke(bones, with: .color(.signal), lineWidth: 2.5)
            for (joint, point) in positions {
                let tip = joint == .indexTip || joint == .thumbTip
                let r: CGFloat = tip ? 6 : 4
                let rect = CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)
                if tip {
                    context.fill(Path(ellipseIn: rect.insetBy(dx: -9, dy: -9)), with: .color(.signal.opacity(0.23)))
                }
                context.fill(Path(ellipseIn: rect), with: .color(tip ? .white : .ink))
                context.stroke(Path(ellipseIn: rect), with: .color(.signal), lineWidth: 1.6)
            }
        }
    }
}
