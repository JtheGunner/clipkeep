import ClipKnotCore
import SwiftUI

/// The fonts of the main window's areas, by role. Every area takes its text styles from here, so
/// a list row, a hint or a heading looks the same wherever it appears.
enum AreaFont {
    /// A hint, a count, a secondary line under a row title.
    static let detail = Font.caption
    /// A note or message that explains the controls next to it.
    static let note = Font.callout
    /// The title of a block or sheet.
    static let heading = Font.headline
    /// Code, patterns and other text where the exact characters matter.
    static let code = Font.system(.body, design: .monospaced)
    /// A short code label such as a shortcut.
    static let codeLabel = Font.caption.monospaced()
}

/// The shape of the cards and editors in the areas.
enum AreaShape {
    static let cornerRadius: CGFloat = 8
}

extension View {
    /// A card on the area background: the text editors, code views and notes of every area.
    func areaCard(_ fill: some ShapeStyle = .background.secondary) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: AreaShape.cornerRadius))
    }
}

/// The semantic colours and icons of the areas. Colour is only an accent: every state also carries
/// an icon and a text, so it stays readable without telling the colours apart.
enum AreaTone {
    case success, failure, warning, info, pinned, secret

    var color: Color {
        switch self {
        case .success: .green
        case .failure: .red
        case .warning: .orange
        case .info: .blue
        case .pinned: .yellow
        case .secret: .purple
        }
    }

    var symbolName: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .failure: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        case .pinned: "pin.fill"
        case .secret: "lock.fill"
        }
    }

    /// The accent of an entry type icon: secrets and stack traces stand out, the rest by category.
    static func color(forKind kind: String) -> Color {
        switch ContentKind(rawValue: kind) {
        case .secret: AreaTone.secret.color
        case .stacktrace: AreaTone.warning.color
        case .url, .email: .blue
        case .path: .teal
        case .command, .code, .json: .indigo
        case .color: .pink
        case .image: .mint
        case .phone, .number: .green
        case .text, nil: .secondary
        }
    }
}

/// An icon and a text in the colour of a tone.
struct ToneLabel: View {
    let tone: AreaTone
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: tone.symbolName)
        }
        .font(AreaFont.detail)
        .foregroundStyle(tone.color)
    }
}

/// The result of the syntax check of a snippet; nothing while the checker has no verdict.
struct SyntaxStatusView: View {
    let check: SnippetCheck

    var body: some View {
        switch check {
        case .valid: ToneLabel(tone: .success, text: "Syntax gültig")
        case .invalid(let hint): ToneLabel(tone: .failure, text: "Syntax ungültig: \(hint)")
        case .notChecked: EmptyView()
        }
    }
}
