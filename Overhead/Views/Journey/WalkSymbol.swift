import SwiftUI

/// An SF Symbol whose drawn shape, not its layout box, sits in the middle of the frame around it.
struct WalkSymbol: View {
    let name: String
    let size: CGFloat
    var weight: Font.Weight = .bold

    // Small symbols snap to whole pixels, so draw large and shrink.
    private static let oversize: CGFloat = 8

    // Measured from the rendered glyphs, as a share of the font size; the walker is balanced by weight, as its front arm is thin.
    private var nudge: CGSize {
        switch name {
        case "figure.walk": CGSize(width: 0.046, height: 0.0175)
        case "flag.checkered": CGSize(width: -0.024, height: 0)
        default: .zero
        }
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size, weight: weight))
            .hidden()
            .overlay {
                Image(systemName: name)
                    .font(.system(size: size * Self.oversize, weight: weight))
                    .fixedSize()
                    .offset(x: nudge.width * size * Self.oversize, y: nudge.height * size * Self.oversize)
                    .scaleEffect(1 / Self.oversize)
            }
    }
}
