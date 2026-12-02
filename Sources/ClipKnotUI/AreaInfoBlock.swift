import SwiftUI

/// A headed, tinted card of an info column: a heading with an icon above its lines. The details of
/// a clipboard entry and of a snippet are built from it, so both columns look alike.
struct AreaInfoBlock<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.heading) {
            Label(title, systemImage: symbol)
                .font(AreaFont.heading)
                .foregroundStyle(tint)
            content
        }
        .padding(AreaSpacing.inset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .areaCard(AreaColor.tintedCard(tint))
    }
}
