import SwiftUI

/// Shared metrics of every text input, compared with the AppKit system fields (macOS 15):
///
/// | Element                          | Apple                       | Here                  |
/// |----------------------------------|-----------------------------|-----------------------|
/// | Single-line field, regular size  | 22 pt high (`NSTextField`)  | `fieldHeight` 22 pt   |
/// | Search field, regular size       | 22 pt high, capsule shape   | same height, capsule  |
/// | Text inside the field            | 13 pt system font           | system body font      |
/// | Horizontal inset                 | about 8 pt                  | `horizontalInset` 8   |
/// | Icon to text                     | about 6 pt                  | `iconSpacing` 6       |
/// | Label to field, form rows        | 8 pt (HIG, Layout)          | 8 pt, by the stacks   |
/// | Multi-line text (`NSTextView`)   | rounded 6 pt inset border   | `areaCard`, inset 4   |
///
/// The Apple values are taken from the Human Interface Guidelines and the AppKit standard fields;
/// they were not measured on a device.
///
/// Every single-line field is a capsule, not only the search ones: the ticket asks explicitly for
/// the look of the search bars.
///
/// Exception: the shortcut prompt in the `NSAlert` of `PaletteController` keeps a plain
/// `NSTextField`. An alert accessory view is AppKit, and that field is the Apple system field
/// these metrics are compared with.
///
/// Colors are out of scope here and stay as they were: a quaternary fill like the toolbar search.
enum InputMetrics {
    static let fieldHeight: CGFloat = 22
    static let horizontalInset: CGFloat = 8
    static let iconSpacing: CGFloat = 6
    static let textAreaInset: CGFloat = 4
    static let defaultTextAreaMinHeight: CGFloat = 80
}

/// The one single-line text input of the app, in the look of the toolbar search field: a capsule
/// with an optional leading icon and clear button. Pass `isSecure` for passwords and secrets.
struct InputField: View {
    @Binding var text: String
    let prompt: String
    var systemImage: String?
    var isSecure = false
    var showsClearButton = false
    var clearTitle = "Eingabe löschen"
    /// A fixed width; `nil` lets the field fill the space it is offered.
    var width: CGFloat?
    /// Text font; `nil` keeps the system body font.
    var font: Font?
    var focus: FocusState<Bool>.Binding?
    /// Focus by name, for forms with several fields: the field is focused while the binding
    /// holds `focusName`. The focus sits on the inner field, not on the capsule container.
    var namedFocus: FocusState<String?>.Binding?
    var focusName: String?

    var body: some View {
        HStack(spacing: InputMetrics.iconSpacing) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            entry
            if showsClearButton && !text.isEmpty {
                Button(clearTitle, systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, InputMetrics.horizontalInset)
        .frame(minHeight: InputMetrics.fieldHeight)
        .frame(width: width)
        .background(.quaternary.opacity(0.5), in: Capsule())
    }

    @ViewBuilder private var entry: some View {
        let field = Group {
            if isSecure {
                SecureField(prompt, text: $text)
            } else {
                TextField(prompt, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(font)
        .accessibilityLabel(prompt)
        if let focus {
            field.focused(focus)
        } else if let namedFocus, let focusName {
            field.focused(namedFocus, equals: focusName)
        } else {
            field
        }
    }
}

/// The one multi-line text input of the app: monospaced text on an area card.
struct InputTextArea: View {
    @Binding var text: String
    let accessibilityTitle: String
    var minHeight = InputMetrics.defaultTextAreaMinHeight
    var maxHeight: CGFloat?

    var body: some View {
        TextEditor(text: $text)
            .font(AreaFont.code)
            .scrollContentBackground(.hidden)
            .padding(InputMetrics.textAreaInset)
            .areaCard()
            .frame(minHeight: minHeight, maxHeight: maxHeight)
            .accessibilityLabel(accessibilityTitle)
    }
}
