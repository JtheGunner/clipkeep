import SwiftUI

/// The column widths the areas share, so the same kind of attribute is as wide in every table.
///
/// The minimum of a preset is its ideal width, so a shrinking window never narrows a column below
/// what it needs: the first column of a table gives way, and once that reaches its own minimum,
/// the table scrolls sideways. The width holds the column title with its sort arrow and the
/// longest value of a fixed format. Free text, such as a name or topic, may be cut and is read
/// from the tooltip.
///
/// Every preset has a maximum, which also tells the content column apart: it is the one without,
/// and it takes every change of the table's width.
enum AreaColumnWidth: CaseIterable {
    /// A number with a symbol, such as the variants count.
    case symbolCount
    /// A short label such as a language, "HCL (Terraform)" being the longest.
    case shortLabel
    /// A state with a symbol and a word, such as "Offen".
    case state
    /// A name or topic.
    case name
    /// A date written relatively ("vor 9 Sek.").
    case relativeDate
    /// A date written out, day and time.
    case absoluteDate
    /// A count written with a times sign ("3×").
    case total
    /// The icon buttons at the end of a row; fixed, so they do not move between rows.
    case actions
    /// A name or topic in a table with many columns, cut earlier than `name`.
    case compactName
    /// A date written out with the time below the day, for a table with many columns.
    case stackedDate
    /// A single icon button at the end of a row; fixed like `actions`.
    case rowAction

    var bounds: (min: CGFloat, ideal: CGFloat, max: CGFloat?) {
        switch self {
        case .symbolCount: (64, 64, 64)
        case .shortLabel: (104, 104, 110)
        case .state: (96, 96, 110)
        case .name: (110, 110, 160)
        case .relativeDate: (120, 120, 130)
        case .absoluteDate: (146, 146, 150)
        case .total: (84, 84, 92)
        case .actions: (64, 64, 64)
        case .compactName: (84, 84, 160)
        case .stackedDate: (90, 90, 100)
        case .rowAction: (36, 36, 36)
        }
    }
}

extension TableColumn {
    /// Sets the width from the shared presets.
    func width(_ preset: AreaColumnWidth) -> TableColumn<RowValue, Sort, Content, Label> {
        let bounds = preset.bounds
        return width(min: bounds.min, ideal: bounds.ideal, max: bounds.max)
    }
}

/// How a date is shown in a column; see `AreaDateFormat` for what each one reads like.
enum AreaDateStyle {
    case relative, absolute, dayAndTime
}

/// A date in a table column, in the secondary style.
struct AreaDateCell: View {
    let date: Date
    var style: AreaDateStyle = .relative

    var body: some View {
        switch style {
        case .relative:
            Text(AreaDateFormat.relative(date)).foregroundStyle(.secondary)
        case .absolute:
            Text(AreaDateFormat.absolute(date)).foregroundStyle(.secondary)
        case .dayAndTime:
            let parts = AreaDateFormat.dayAndTime(date)
            VStack(alignment: .leading, spacing: 0) {
                Text(parts.day).foregroundStyle(.secondary).lineLimit(1)
                Text(parts.time).font(AreaFont.detail).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
    }
}

/// A count in a table column: digits of equal width in the secondary style, either as "3×" or
/// after a symbol.
struct AreaCountCell: View {
    enum Style {
        case times
        case symbol(String)
    }

    let count: Int
    var style: Style = .times

    var body: some View {
        switch style {
        case .times:
            Text("\(count)×").foregroundStyle(.secondary).monospacedDigit()
        case .symbol(let name):
            Label("\(count)", systemImage: name).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

/// The text of a table column, in the primary, secondary or code style of the areas. Give a
/// column of free text a `tooltip`, as its text may be cut; a value of a fixed format needs none.
struct AreaTextCell: View {
    enum Style {
        case primary, secondary, code
    }

    let text: String
    var style: Style = .secondary
    var tooltip: String?

    var body: some View {
        styledText.areaTooltip(tooltip)
    }

    @ViewBuilder private var styledText: some View {
        switch style {
        case .primary: Text(text).lineLimit(1)
        case .secondary: Text(text).foregroundStyle(.secondary).lineLimit(1)
        case .code: Text(text).font(AreaFont.code).lineLimit(1)
        }
    }
}

/// The shortcut of an entry in a table column, drawn as a chip.
struct AreaShortcutCell: View {
    let shortcut: String

    var body: some View {
        Text(shortcut)
            .font(AreaFont.codeLabel)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(AreaColor.chip.color, in: Capsule())
            .areaTooltip(shortcut)
    }
}

/// A status in a table column: the tone's icon and a text, so it reads without the colour.
struct AreaStatusCell: View {
    let tone: AreaTone
    let text: String

    var body: some View { ToneLabel(tone: tone, text: text) }
}

/// A symbol in a table column, such as the type of an entry.
struct AreaSymbolCell: View {
    let systemImage: String
    var tone: AreaTone?

    var body: some View {
        Image(systemName: systemImage).foregroundStyle(tone?.color ?? Color.secondary)
    }
}

/// The icon buttons of a row, at the end of the table: the same `EntryRowButton`s the lists
/// showed, in a column of fixed width.
struct AreaRowActionsCell<Actions: View>: View {
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 4) { actions }
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
