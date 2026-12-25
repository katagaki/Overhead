import SwiftUI

struct InlineStatusBadge<Content: View>: View {
    let icon: String
    let tint: Color
    let trailingIcon: String?
    let content: Content

    init(
        icon: String,
        tint: Color,
        trailingIcon: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.icon = icon
        self.tint = tint
        self.trailingIcon = trailingIcon
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            content
            if let trailingIcon {
                Image(systemName: trailingIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .opacity(0.75)
            }
        }
        .foregroundStyle(.white)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
