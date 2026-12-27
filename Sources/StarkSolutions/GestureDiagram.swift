import SwiftUI

/// Static, scalable pose diagrams. Changing a step redraws the canvas once.
/// None of these drawing coordinates enter the recognition pipeline.
struct GestureDiagram: View {
    let guide: Guide
    let step: Int
    var paired = false

    private var pose: Shape {
        if paired { return .pinch }
        switch (guide, step) {
        case (.zoom, 1): return .spread
        case (.zoom, _): return .okay
        case (.scroll, 0...1): return .two
        case (.swipe, 0...1): return .three
        case (.pointer, 2), (.scroll, _), (.swipe, _): return .spread
        case (.click, 1), (.drag, 1): return .pinch
        default: return .point
        }
    }

    private enum Shape { case point, pinch, two, three, spread, okay }

    var body: some View {
        Canvas { canvas, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            var dots = Path()
            for dx in stride(from: -24, through: 24, by: 1) {
                for dy in stride(from: -12, through: 12, by: 1) {
                    dots.addEllipse(in: CGRect(x: center.x + CGFloat(dx * 20),
                                               y: center.y + CGFloat(dy * 20), width: 1.4, height: 1.4))
                }
            }
            canvas.fill(dots, with: .color(Color.accentBlue.opacity(0.13)))
            let scale = paired ? min(size.height / 345, size.width / 770) : size.height / 352
            canvas.translateBy(x: center.x, y: center.y)
            canvas.scaleBy(x: scale, y: scale)
            if paired {
                let separation: CGFloat = step == 1 ? 218 : 159
                for direction: CGFloat in [-1, 1] {
                    var hand = canvas
                    hand.scaleBy(x: direction, y: 1)
                    hand.translateBy(x: separation - 191, y: -194)
                    drawHand(in: &hand)
                    drawMotion(in: &hand)
                }
                return
            }
            canvas.translateBy(x: -191, y: -170)
            for radius: CGFloat in [128, 158] {
                let ring = Path(ellipseIn: CGRect(x: 191 - radius, y: 170 - radius, width: radius * 2, height: radius * 2))
                canvas.stroke(ring, with: .color(.accentBlue.opacity(0.12)),
                              style: StrokeStyle(lineWidth: 1, dash: radius == 158 ? [2, 6] : []))
            }
            drawHand(in: &canvas)
            drawMotion(in: &canvas)
        }
        .background {
            RadialGradient(colors: [Color.adaptive(0xDCEAFF, 0x24406A), Color.adaptive(0xF4F8FF, 0x19263A)],
                           center: .center, startRadius: 0, endRadius: 300)
        }
        .accessibilityHidden(true)
    }

    private func drawHand(in canvas: inout GraphicsContext) {
        var outline = Drawing()
        outline.move(162, 319)
        outline.curve(160, 286, 157, 276, 143, 262)
        let pinching = pose == .okay || pose == .pinch
        if pinching {
            // The thumb and the curled index form a negative space.
            outline.curve(119, 238, 95, 204, 78, 164)
            outline.curve(71, 147, 85, 141, 97, 150)
            outline.curve(111, 161, 116, 179, 131, 181)
            outline.curve(145, 182, 159, 167, 156, 149)
            outline.curve(155, 141, 144, 129, 132, 127)
            outline.curve(119, 125, 116, 140, 100, 147)
            outline.curve(84, 154, 75, 142, 86, 128)
            outline.curve(99, 111, 115, 95, 132, 95)
            outline.curve(152, 95, 167, 113, 182, 132)
        } else {
            outline.curve(127, 246, 113, 222, 91, 206)
            outline.curve(79, 196, 59, 186, 53, 174)
            outline.curve(47, 160, 62, 155, 77, 160)
            outline.curve(111, 171, 132, 202, 142, 178)
            outline.curve(146, 166, 135, 127, 126, 92)
            outline.curve(120, 70, 115, 49, 129, 45)
            outline.curve(144, 40, 148, 60, 155, 79)
            outline.line(174, 133)
            outline.curve(177, 140, 183, 139, 183, 131)
        }

        let middle = pose != .point && pose != .pinch
        let ring = middle && pose != .two
        let little = ring && pose != .three
        if middle {
            outline.curve(178, 102, 169, 54, 168, 38)
            outline.curve(167, 18, 191, 16, 196, 34)
            outline.line(213, 123)
            outline.curve(214, 130, 220, 131, 221, 122)
        } else {
            outline.curve(183, 112, 214, 111, 220, 130)
        }
        if ring {
            outline.line(231, 54)
            outline.curve(234, 33, 260, 36, 258, 57)
            outline.line(248, 139)
            outline.curve(247, 146, 252, 148, 256, 141)
        } else {
            outline.curve(229, 119, 250, 121, 256, 142)
        }
        if little {
            outline.line(276, 97)
            outline.curve(285, 79, 306, 87, 300, 105)
            outline.curve(285, 154, 276, 169, 273, 199)
        } else {
            outline.curve(280, 134, 288, 155, 282, 177)
            outline.line(273, 205)
        }
        outline.curve(270, 250, 246, 261, 245, 289)
        outline.line(244, 319)
        var fill = outline.path
        fill.closeSubpath()
        canvas.fill(fill, with: .linearGradient(
            Gradient(stops: [.init(color: .white, location: 0),
                             .init(color: Color(hex: 0xF7FAFF), location: 0.65),
                             .init(color: Color(hex: 0xDCEBFF), location: 0.88),
                             .init(color: .white.opacity(0), location: 1)]),
            startPoint: CGPoint(x: 170, y: 25), endPoint: CGPoint(x: 170, y: 319)))
        canvas.stroke(outline.path, with: .linearGradient(
            Gradient(stops: [.init(color: .accentBlue, location: 0),
                             .init(color: .accentBlue, location: 0.87),
                             .init(color: .accentBlue.opacity(0), location: 1)]),
            startPoint: CGPoint(x: 180, y: 22), endPoint: CGPoint(x: 180, y: 319)),
                      style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))

        var detail = Drawing()
        detail.move(136, 185)
        detail.curve(161, 192, 183, 215, 183, 244)
        if !pinching {
            detail.move(132, 90); detail.curve(138, 92, 143, 88, 149, 86)
            detail.move(144, 132); detail.curve(151, 132, 155, 129, 161, 127)
        }
        if middle {
            detail.move(180, 79); detail.curve(186, 81, 194, 79, 200, 76)
            detail.move(190, 123); detail.curve(195, 124, 199, 123, 205, 121)
        }
        if ring {
            detail.move(231, 96); detail.curve(237, 98, 243, 99, 249, 98)
        }
        if little {
            detail.move(269, 129); detail.curve(272, 132, 278, 135, 283, 135)
        }
        canvas.stroke(detail.path, with: .color(.accentBlue.opacity(0.42)),
                      style: StrokeStyle(lineWidth: 2, lineCap: .round))
        if !middle { foldedFinger(in: &canvas, x: 181, y: 123, length: 61, width: 37) }
        if !ring { foldedFinger(in: &canvas, x: 217, y: 128, length: 63, width: 35) }
        if !little { foldedFinger(in: &canvas, x: 251, y: 146, length: 50, width: 29) }
    }

    private func foldedFinger(in canvas: inout GraphicsContext, x: CGFloat, y: CGFloat, length: CGFloat, width: CGFloat) {
        var line = Drawing()
        line.move(x, y + 10)
        line.line(x - 3, y + length - 13)
        line.curve(x - 4, y + length + 6, x + width - 8, y + length + 8, x + width - 5, y + length - 12)
        line.line(x + width, y + 10)
        canvas.stroke(line.path, with: .color(.accentBlue), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        var crease = Drawing()
        crease.move(x + 6, y + length - 26)
        crease.line(x + width - 11, y + length - 24)
        canvas.stroke(crease.path, with: .color(.accentBlue.opacity(0.45)),
                      style: StrokeStyle(lineWidth: 2, lineCap: .round))
    }

    private func drawMotion(in canvas: inout GraphicsContext) {
        func target(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat = 10) {
            for (scale, color) in [(2.5, Color.accentBlue.opacity(0.12)), (1.65, .accentBlue.opacity(0.20)),
                                   (1.13, .white), (0.86, .accentBlue)] {
                let a = r * scale
                c.fill(Path(ellipseIn: CGRect(x: x - a, y: y - a, width: 2 * a, height: 2 * a)), with: .color(color))
            }
        }
        func arrow(_ c: inout GraphicsContext, _ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) {
            let size = hypot(dx, dy)
            let u = dx / size, v = dy / size
            var mark = Drawing()
            mark.move(x, y); mark.line(x + dx, y + dy)
            for s: CGFloat in [-1, 1] {
                mark.move(x + dx - u * 10 - s * v * 9, y + dy - v * 10 + s * u * 9)
                mark.line(x + dx, y + dy)
            }
            c.stroke(mark.path, with: .color(.accentBlue),
                     style: StrokeStyle(lineWidth: 3.6, lineCap: .round, lineJoin: .round))
        }
        switch pose {
        case .okay, .pinch:
            target(&canvas, 90, 148)
            if paired {
                if step == 1 { arrow(&canvas, 132, 58, 106, 0) }
                if step == 2 { arrow(&canvas, 238, 58, -106, 0) }
            } else if guide == .zoom && step == 0 {
                arrow(&canvas, 66, 130, -39, -32)
                arrow(&canvas, 65, 165, -42, 30)
            } else if guide == .zoom {
                arrow(&canvas, 26, 93, 39, 35)
                arrow(&canvas, 23, 196, 41, -30)
            } else if guide == .drag {
                arrow(&canvas, 306, 163, 68, 0)
            }
        case .spread:
            if guide == .zoom {
                target(&canvas, 132, 57)
                target(&canvas, 64, 171)
                arrow(&canvas, 68, 114, 28, -45)
                arrow(&canvas, 47, 130, -24, 43)
            }
        case .point:
            target(&canvas, 132, 57)
            if guide == .pointer && step == 1 {
                arrow(&canvas, 88, 58, -60, 0)
                arrow(&canvas, 53, 72, 0, 52)
            }
        case .two:
            target(&canvas, 132, 57, 8); target(&canvas, 182, 37, 8)
            arrow(&canvas, 52, 120, 0, -57); arrow(&canvas, 52, 146, 0, 57)
        case .three:
            target(&canvas, 132, 57, 8); target(&canvas, 182, 37, 8); target(&canvas, 245, 54, 8)
            arrow(&canvas, 86, 116, -68, 0); arrow(&canvas, 299, 116, 68, 0)
        }
    }
}

private struct Drawing {
    var path = Path()
    mutating func move(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
    mutating func line(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
    mutating func curve(_ x: CGFloat, _ y: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ endX: CGFloat, _ endY: CGFloat) {
        path.addCurve(to: CGPoint(x: endX, y: endY), control1: CGPoint(x: x, y: y), control2: CGPoint(x: x2, y: y2))
    }
}
