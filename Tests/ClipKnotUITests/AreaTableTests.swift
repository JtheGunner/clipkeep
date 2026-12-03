import AppKit
import ClipKnotCore
import Foundation
import SwiftUI
import Testing

@testable import ClipKnotUI

@Suite("Area table")
struct AreaTableTests {
    private typealias Sort = AreaTableSort<Snippet, SnippetSortKey>

    private func freshDefaults() -> UserDefaults {
        let suite = "AreaTableTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func sortOrderSurvivesAStoreRoundTrip() {
        let store = AreaTableStore(area: "snippets", defaults: freshDefaults())
        store.save(Sort(key: .count, order: .reverse), as: .sort)
        #expect(store.load(.sort, as: Sort.self) == Sort(key: .count, order: .reverse))
    }

    @Test func eachAreaKeepsItsOwnSettings() {
        let defaults = freshDefaults()
        AreaTableStore(area: "snippets", defaults: defaults)
            .save(Sort(key: .title), as: .sort)
        #expect(AreaTableStore(area: "notes", defaults: defaults).load(.sort, as: Sort.self) == nil)
    }

    @Test func aStoredValueThatNoLongerDecodesIsDropped() {
        let defaults = freshDefaults()
        defaults.set(Data("{\"key\":\"removedColumn\"}".utf8), forKey: "areaTable.snippets.sort")
        let store = AreaTableStore(area: "snippets", defaults: defaults)
        #expect(store.load(.sort, as: Sort.self) == nil)
    }

    @Test func aTableWithoutSortableColumnsKeepsAStableComparator() {
        typealias NoSort = AreaTableSort<Snippet, AreaNoSortKey>
        let store = AreaTableStore(area: "notes", defaults: freshDefaults())
        store.save(NoSort(key: .none), as: .sort)
        #expect(store.load(.sort, as: NoSort.self) == NoSort(key: .none))
    }

    @Test func aColumnLayoutStoredBeforeTheWidthsChangedIsIgnored() throws {
        let defaults = freshDefaults()
        let old = try JSONEncoder().encode(TableColumnCustomization<Snippet>())
        defaults.set(old, forKey: "areaTable.snippets.columns")
        let store = AreaTableStore(area: "snippets", defaults: defaults)
        #expect(store.load(.columns, as: TableColumnCustomization<Snippet>.self) == nil)
    }

    @Test func comparatorsOfDifferentColumnsDiffer() {
        #expect(Sort(key: .title) != Sort(key: .language))
        #expect(Sort(key: .title, order: .forward) != Sort(key: .title, order: .reverse))
    }

    @Test func everyWidthPresetKeepsItsIdealWidthWhenTheWindowShrinks() {
        for preset in AreaColumnWidth.allCases {
            let bounds = preset.bounds
            #expect(bounds.min == bounds.ideal)
        }
    }

    @Test func everyWidthPresetHasAMaximumSoTheContentColumnIsToldApart() {
        for preset in AreaColumnWidth.allCases {
            let bounds = preset.bounds
            #expect(bounds.max != nil)
            if let max = bounds.max { #expect(bounds.ideal <= max) }
        }
    }

    @Test(arguments: [AreaColumnWidth.actions, .rowAction])
    func theActionsColumnsHaveAFixedWidth(preset: AreaColumnWidth) {
        #expect(preset.bounds.min == preset.bounds.max)
    }
}

/// The widths must hold what the columns always show: their titles and the values of a fixed
/// format. Free text (names and topics) is cut and read from the tooltip instead.
@MainActor
@Suite("Area column fit")
struct AreaColumnFitTests {
    /// The gap between a column title and its sort arrow.
    private let sortArrowGap: CGFloat = 4

    private func headerWidth(_ title: String, sortable: Bool) -> CGFloat {
        let cell = NSTableHeaderCell(textCell: title)
        guard sortable else { return cell.cellSize.width }
        let arrow = cell.sortIndicatorRect(forBounds: NSRect(x: 0, y: 0, width: 200, height: 28))
        return cell.cellSize.width + sortArrowGap + arrow.width
    }

    private func width(_ view: some View) -> CGFloat {
        NSHostingView(rootView: view.fixedSize()).fittingSize.width
    }

    @Test func everyColumnTitleFitsWithItsSortArrow() {
        let columns: [(title: String, sortable: Bool, preset: AreaColumnWidth)] = [
            ("Varianten", false, .symbolCount), ("Sprache", true, .shortLabel),
            ("Fenster", true, .state), ("Entität", false, .name), ("Thema", true, .name),
            ("Kürzel", false, .name), ("Zuletzt genutzt", true, .relativeDate),
            ("Geändert", true, .relativeDate), ("Kopiert", false, .absoluteDate),
            ("Angelegt", true, .absoluteDate), ("Hinzugefügt", false, .absoluteDate),
            ("Einträge", true, .total), ("Häufigkeit", true, .total),
            ("Entität", false, .compactName), ("Kürzel", false, .compactName),
            ("Hinzugefügt", false, .stackedDate),
        ]
        for column in columns {
            #expect(
                headerWidth(column.title, sortable: column.sortable) <= column.preset.bounds.min,
                "\(column.title)")
        }
    }

    @Test func theLongestValuesOfAFixedFormatFit() {
        for language in SnippetLanguage.allCases {
            let name = SnippetsModel.languageName(language)
            #expect(width(Text(name)) <= AreaColumnWidth.shortLabel.bounds.min)
        }
        #expect(
            width(Label("Offen", systemImage: "macwindow")) <= AreaColumnWidth.state.bounds.min)
        #expect(
            width(AreaCountCell(count: 999, style: .symbol("square.on.square")))
                <= AreaColumnWidth.symbolCount.bounds.min)
        #expect(width(AreaCountCell(count: 999_999)) <= AreaColumnWidth.total.bounds.min)
        let now = Date()
        for days in [0.0007, 0.04, 0.9, 6, 28, 305, 3_660] {
            let date = now.addingTimeInterval(-days * 86_400)
            #expect(
                width(AreaDateCell(date: date)) <= AreaColumnWidth.relativeDate.bounds.min,
                "\(AreaDateFormat.relative(date))")
        }
    }

    @Test func theLongestDayAndTimeOfAStackedDateFit() {
        for part in [
            "May 28, 2028", "Sep 28, 2028", "30 sept. 2028", "28.02.2028", "12:48 AM", "22:48",
        ] {
            #expect(width(Text(part)) <= AreaColumnWidth.stackedDate.bounds.min, "\(part)")
        }
    }

    @Test func theColumnForOneRowActionHoldsItsButton() {
        let button = EntryRowButton(title: "Entfernen", systemImage: "trash") {}
        #expect(width(button) <= AreaColumnWidth.rowAction.bounds.min)
    }

    /// The date follows the region settings, so the widest common one is checked: English (US)
    /// with a 12-hour clock.
    @Test func theLongestWrittenOutDateFits() {
        for date in [
            "May 28, 2028 10:48 PM", "Sep 28, 2028 12:48 AM", "28 mars 2028 22:48",
            "28.02.2028 22:48",
        ] {
            #expect(width(Text(date)) <= AreaColumnWidth.absoluteDate.bounds.min, "\(date)")
        }
    }
}
