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

    @Test func everyWidthPresetIsOrderedFromMinimumToMaximum() {
        let presets: [AreaColumnWidth] = [
            .symbolCount, .shortLabel, .name, .relativeDate, .absoluteDate, .size, .status, .total,
            .actions,
        ]
        for preset in presets {
            let bounds = preset.bounds
            #expect(bounds.min <= bounds.ideal)
            if let max = bounds.max { #expect(bounds.ideal <= max) }
        }
    }

    @Test func theActionsColumnHasAFixedWidth() {
        let bounds = AreaColumnWidth.actions.bounds
        #expect(bounds.min == bounds.ideal)
        #expect(bounds.max == bounds.ideal)
    }

    @Test func everyWidthPresetHasAMaximumSoOnlyTheFirstColumnGrows() {
        let presets: [AreaColumnWidth] = [
            .symbolCount, .shortLabel, .name, .relativeDate, .absoluteDate, .size, .status, .total,
            .actions,
        ]
        for preset in presets { #expect(preset.bounds.max != nil) }
    }
}
