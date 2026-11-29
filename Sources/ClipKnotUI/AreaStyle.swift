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

/// The gaps between the blocks of an area.
enum AreaSpacing {
    /// The inset of a block from the edge of its pane.
    static let inset: CGFloat = 12
    /// The gap between two blocks stacked or set side by side.
    static let section: CGFloat = 12
    /// The gap between the top of a pane and its first block.
    static let paneTop: CGFloat = 8
    /// The gap between a block's heading and its lines.
    static let heading: CGFloat = 6
}

extension View {
    /// A card on the area background: the text editors, code views and notes of every area.
    func areaCard(_ fill: some ShapeStyle = .background.secondary) -> some View {
        background(fill, in: RoundedRectangle(cornerRadius: AreaShape.cornerRadius))
    }
}

/// The semantic colours and icons of the areas. Colour is only an accent: every state also carries
/// an icon and a text, so it stays readable without telling the colours apart.
///
/// Review of the modules for states and categories that need a marker:
/// - Clipboard: entry type icons by color(for:); pinned, secret and stack trace markers in the
///   list and the preview.
/// - Snippets: the syntax verdict (valid, invalid) of the open snippet as SyntaxStatusView. The
///   list rows are checked and have no state of their own: the verdict is only computed live for
///   the open snippet, and snippets are neither pinned nor secret. The variants count is neutral.
/// - Templates: checked, no states of their own in the list; the save error uses .failure.
/// - Pasteboards: entry type icons by color(for:); the entries carry no pin or secret state.
/// - Notes: checked, the note colour is the category and the window marker is neutral; no states.
/// - Filters: the preview and save errors use .failure, the truncated preview .info.
/// - Settings: status and result messages use the tones; the remaining texts are neutral.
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
    static func color(for kind: ContentKind) -> Color {
        switch kind {
        case .secret: AreaTone.secret.color
        case .stacktrace: AreaTone.warning.color
        case .url, .email: .blue
        case .path: .teal
        case .command, .code, .json: .indigo
        case .color: .pink
        case .image: .mint
        case .phone, .number: .green
        case .text: .secondary
        }
    }
}

/// An icon and a text in the colour of a tone.
struct ToneLabel: View {
    let tone: AreaTone
    let text: String
    var font: Font = AreaFont.detail

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: tone.symbolName)
        }
        .font(font)
        .foregroundStyle(tone.color)
    }
}

/// The result of the syntax check of a snippet; nothing while the checker has no verdict.
struct SyntaxStatusView: View {
    let check: SnippetCheck

    var body: some View {
        if let message = check.message {
            ToneLabel(tone: check == .valid ? .success : .failure, text: message)
        }
    }
}
