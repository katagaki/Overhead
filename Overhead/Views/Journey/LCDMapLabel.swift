import SwiftUI

/// The panels condense a long name horizontally while retaining the cap height.
/// Measure and paint in one pass so a language change never uses the last name's width.
struct LCDMapLabel: View {
    let text: String
    let font: Font
    var color: Color = .black
    var tracking: CGFloat = 0
    var anchor: UnitPoint = .center

    var body: some View {
        Canvas { context, size in
            let label = context.resolve(Text(verbatim: text).font(font).kerning(tracking).foregroundColor(color))
            let natural = label.measure(in: CGSize(width: 4096, height: 128))
            context.translateBy(x: size.width * anchor.x, y: size.height * anchor.y)
            context.scaleBy(x: min(1, size.width / max(1, natural.width)), y: 1)
            context.draw(label, at: .zero, anchor: anchor)
        }
        .accessibilityLabel(Text(verbatim: text))
    }
}

extension String {
    /// Keep a hyphen on the first row, as in “Higashi- / Kanagawa”.
    /// Prefer the break nearest the middle and never split a single word.
    func lcdRows(after limit: Int) -> [String] {
        guard count > limit else { return [self] }
        let cuts = indices.filter { self[$0] == "-" || self[$0] == " " }
        func imbalance(_ i: Index) -> Int { abs(distance(from: startIndex, to: i) * 2 - count) }
        guard let cut = cuts.min(by: { imbalance($0) < imbalance($1) }) else { return [self] }
        let next = index(after: cut)
        return [String(self[..<(self[cut] == "-" ? next : cut)]), String(self[next...])]
    }
}

/// Route markers have a solid back at a stop and a notch while moving.
struct LCDPositionArrow: Shape {
    var left: Bool
    var moving: Bool
    var depth: CGFloat = 0.35

    func path(in rect: CGRect) -> Path {
        let tip = rect.width * depth
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tip, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - tip, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        if moving { path.addLine(to: CGPoint(x: rect.minX + tip, y: rect.midY)) }
        path.closeSubpath()
        return left ? path.mirroredHorizontally(in: rect) : path
    }
}
