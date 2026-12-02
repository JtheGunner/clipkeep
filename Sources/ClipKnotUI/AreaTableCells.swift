import SwiftUI

/// The column widths the areas share, so the same kind of attribute is as wide in every table.
/// Every preset has a maximum: only the first column of a table grows with the window, the others
/// stay as wide as their content needs.
enum AreaColumnWidth {
    /// A number with a symbol, such as the variants count.
    case symbolCount
    /// A short label such as a language.
    case shortLabel
    /// A name or topic.
    case name
    /// A date written relatively ("vor 9 Sek.").
    case relativeDate
    /// A date written out, day and time.
    case absoluteDate
    /// A size such as "12345 Zeichen" or "1280 × 720 px".
    case size
    /// The pin, star and lock marks of an entry.
    case status
    /// A count written with a times sign ("3×").
    case total
    /// The icon buttons at the end of a row; fixed, so they do not move between rows.
    case actions

    var bounds: (min: CGFloat, ideal: CGFloat, max: CGFloat?) {
        switch self {
        case .symbolCount: (56, 64, 64)
        case .shortLabel: (56, 70, 80)
        case .name: (70, 110, 160)
        case .relativeDate: (112, 120, 130)
        case .absoluteDate: (110, 136, 150)
        case .size: (96, 104, 116)
        case .status: (48, 52, 56)
        case .total: (80, 84, 92)
        case .actions: (64, 64, 64)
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

/// The text of a table column, in the primary, secondary or code style of the areas.
struct AreaTextCell: View {
    enum Style {
        case primary, secondary, code
    }

    let text: String
    var style: Style = .secondary

    var body: some View {
        switch style {
        case .primary: Text(text).lineLimit(1)
        case .secondary: Text(text).foregroundStyle(.secondary).lineLimit(1)
        case .code: Text(text).font(AreaFont.code).lineLimit(1)
        }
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
