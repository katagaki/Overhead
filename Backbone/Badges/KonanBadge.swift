import SwiftUI

/// Shared by Backbone and the standalone Live Activity extension.
enum KonanPlate: String, Shape {
    case konan, konanOwani

    func path(in rect: CGRect) -> Path {
        var path = Path()
        switch self {
        case .konan:
            path.move(to: CGPoint(x: 4, y: 78))
            path.addCurve(to: CGPoint(x: 50, y: 8), control1: CGPoint(x: 4, y: 47), control2: CGPoint(x: 23, y: 8))
            path.addCurve(to: CGPoint(x: 96, y: 78), control1: CGPoint(x: 77, y: 8), control2: CGPoint(x: 96, y: 47))
            path.addQuadCurve(to: CGPoint(x: 81, y: 94), control: CGPoint(x: 96, y: 94))
            path.addLine(to: CGPoint(x: 19, y: 94))
            path.addQuadCurve(to: CGPoint(x: 4, y: 78), control: CGPoint(x: 4, y: 94))
        case .konanOwani:
            path.move(to: CGPoint(x: 44, y: 1))
            path.addLine(to: CGPoint(x: 56, y: 1))
            path.addLine(to: CGPoint(x: 53, y: 18))
            path.addCurve(to: CGPoint(x: 89, y: 83), control1: CGPoint(x: 92, y: 4), control2: CGPoint(x: 111, y: 47))
            path.addCurve(to: CGPoint(x: 50, y: 97), control1: CGPoint(x: 76, y: 106), control2: CGPoint(x: 60, y: 96))
            path.addCurve(to: CGPoint(x: 11, y: 83), control1: CGPoint(x: 40, y: 96), control2: CGPoint(x: 24, y: 106))
            path.addCurve(to: CGPoint(x: 47, y: 18), control1: CGPoint(x: -11, y: 47), control2: CGPoint(x: 8, y: 4))
        }
        path.closeSubpath()
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 100, y: rect.height / 100))
    }
}

struct KonanBadge: View {
    let plate: KonanPlate
    let symbol: String
    var number: String = ""
    let side: CGFloat
    var symbolScale = CGSize(width: 1, height: 1)

    var body: some View {
        let black = plate == .konan
        let ink = Color(hex: "#211916")
        ZStack {
            if black {
                plate.fill(.white)
                plate.stroke(ink, lineWidth: side * 0.034)
            } else {
                plate.fill(Color(hex: "#DF0614"))
            }
            if number.isEmpty {
                Text(verbatim: symbol)
                    .font(.system(size: side * 0.41, weight: .bold))
                    .frame(width: side * 0.65)
                    .scaleEffect(symbolScale)
                    .offset(y: side * 0.08)
            } else {
                if black {
                    Rectangle().fill(ink)
                        .frame(width: side * 0.60, height: side * 0.53)
                        .offset(y: side * 0.175)
                }
                Text(verbatim: symbol)
                    .font(.system(size: side * (black ? 0.25 : 0.19), weight: .bold))
                    .frame(width: side * 0.40)
                    .offset(y: side * (black ? -0.22 : -0.18))
                Text(verbatim: number)
                    .font(.system(size: side * 0.50, weight: .bold).width(black ? .condensed : .standard))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .frame(width: side * (black ? 0.53 : 0.60))
                    .offset(y: side * (black ? 0.17 : 0.135))
            }
        }
        .foregroundStyle(black ? ink : .white)
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .frame(width: side, height: side)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: symbol + number))
    }
}
