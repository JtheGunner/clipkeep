import SwiftUI

/// Stands in for an area until it is migrated into the main window.
struct AreaPlaceholderView: View {
    let area: AppArea

    var body: some View {
        ContentUnavailableView(
            area.title,
            systemImage: area.symbolName,
            description: Text("Dieser Bereich folgt in einer späteren Version."))
    }
}

#Preview {
    AreaPlaceholderView(area: .clipboard)
}
