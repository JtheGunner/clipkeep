import SwiftUI

/// The frame every list area shares: the list on top, its detail below over the full width, and a
/// horizontal divider the user can drag. The height of the list is remembered per area; the detail
/// takes the rest. An area without entries shows one empty state over the full area instead of
/// two parts that both say there is nothing.
struct AreaListDetail<Empty: View, ListPart: View, Detail: View>: View {
    let area: String
    /// The share of the area's height the list starts with when no height is stored; 0 keeps the
    /// fixed default.
    let listShare: CGFloat
    let isEmpty: Bool
    @ViewBuilder let empty: Empty
    @ViewBuilder let list: ListPart
    @ViewBuilder let detail: Detail

    init(
        area: String, listShare: CGFloat = 0, isEmpty: Bool,
        @ViewBuilder empty: () -> Empty, @ViewBuilder list: () -> ListPart,
        @ViewBuilder detail: () -> Detail
    ) {
        self.area = area
        self.listShare = listShare
        self.isEmpty = isEmpty
        self.empty = empty()
        self.list = list()
        self.detail = detail()
    }

    var body: some View {
        if isEmpty {
            empty
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ResizableSplit(area: area, layout: .listAboveDetail.startingAt(share: listShare)) {
                list
            } second: {
                detail
            }
        }
    }
}

extension AreaListDetail where Empty == EmptyView {
    /// An area that always has entries to show and so needs no empty state.
    init(
        area: String, listShare: CGFloat = 0, @ViewBuilder list: () -> ListPart,
        @ViewBuilder detail: () -> Detail
    ) {
        self.init(
            area: area, listShare: listShare, isEmpty: false, empty: { EmptyView() }, list: list,
            detail: detail)
    }
}
