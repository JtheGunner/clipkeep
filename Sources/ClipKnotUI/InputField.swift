import AppKit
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
/// | Multi-line text (`NSTextView`)   | 6 pt radius, 1 pt border    | `textAreaCornerRadius` 6, `textAreaBorderWidth` 1, inset 4 |
/// | Multi-line focus                 | accent focus ring           | `textAreaFocusRingWidth` 3 |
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
    static let textAreaCornerRadius: CGFloat = 6
    static let textAreaBorderWidth: CGFloat = 1
    static let textAreaFocusRingWidth: CGFloat = 3
    static let defaultTextAreaMinHeight: CGFloat = 80
    /// A few lines for a snippet comment, not the full height of the pane.
    static let commentHeight: CGFloat = 56
}

/// The one single-line text input of the app, in the look of the toolbar search field: a capsule
/// with an optional leading icon and clear button. Pass `isSecure` for passwords and secrets.
struct InputField: View {
    @Binding var text: String
    let prompt: String
    /// What assistive technology calls the field; `nil` uses the prompt.
    var accessibilityTitle: String?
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
    /// Focus of a field whose caller does not pass a binding, so the capsule can still set it.
    @FocusState private var isOwnFocus: Bool

    var body: some View {
        HStack(spacing: InputMetrics.iconSpacing) {
            if let systemImage {
                Image(systemName: systemImage)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                    // A click on the icon falls through to the capsule behind it.
                    .allowsHitTesting(false)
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
        // The whole capsule is the field: a click on its margin or icon focuses the text too.
        .background(MouseDownArea(action: focusEntry))
        .background(AreaColor.field.color, in: Capsule())
    }

    private func focusEntry() {
        if let focus {
            focus.wrappedValue = true
        } else if let namedFocus, let focusName {
            namedFocus.wrappedValue = focusName
        } else {
            isOwnFocus = true
        }
    }

    @ViewBuilder private var entry: some View {
        let field = Group {
            // The prompt is a placeholder, not a title: a `Form` shows a title as a label in front
            // of the field and squeezes the field to the end of the row.
            if isSecure {
                SecureField("", text: $text, prompt: Text(prompt))
            } else {
                TextField("", text: $text, prompt: Text(prompt))
            }
        }
        .textFieldStyle(.plain)
        .labelsHidden()
        .font(font)
        .accessibilityLabel(accessibilityTitle ?? prompt)
        if let focus {
            field.focused(focus)
        } else if let namedFocus, let focusName {
            field.focused(namedFocus, equals: focusName)
        } else {
            field.focused($isOwnFocus)
        }
    }
}

/// Reports a mouse press on the area it covers. An AppKit view rather than `onTapGesture`: it
/// reacts on the press, as a system text field does.
private struct MouseDownArea: NSViewRepresentable {
    let action: () -> Void

    final class Area: NSView {
        var action: () -> Void = {}

        override func mouseDown(with event: NSEvent) { action() }

        // The click that brings the window to the front already places the cursor.
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    func makeNSView(context: Context) -> Area { Area() }

    func updateNSView(_ view: Area, context: Context) { view.action = action }
}

/// The one multi-line text input of the app: monospaced text in a rounded field with a thin border
/// and, while focused, the accent focus ring of the Apple system text fields.
struct InputTextArea: View {
    @Binding var text: String
    let accessibilityTitle: String
    var minHeight = InputMetrics.defaultTextAreaMinHeight
    var maxHeight: CGFloat?
    /// Grey hint shown while the text is empty (a `TextEditor` has no prompt of its own).
    var prompt: String?
    /// Called on Cmd+Return; Return alone inserts a newline. `nil` leaves the shortcut alone.
    var onSubmit: (() -> Void)?
    /// Called when the field gains or loses the keyboard focus.
    var onFocusChange: ((Bool) -> Void)?
    @FocusState private var isFocused: Bool

    /// Whether a Return key press with these modifiers sends the field instead of a newline.
    /// Pure logic, so it is `nonisolated`: older SDKs isolate `View` members to the main actor,
    /// which a plain test could not call.
    nonisolated static func submits(modifiers: EventModifiers) -> Bool {
        modifiers == .command
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: InputMetrics.textAreaCornerRadius)
    }

    var body: some View {
        TextEditor(text: $text)
            .font(AreaFont.code)
            .scrollContentBackground(.hidden)
            .focused($isFocused)
            .onChange(of: isFocused) { onFocusChange?(isFocused) }
            .onKeyPress(keys: [.return], phases: .down) { press in
                guard let onSubmit, Self.submits(modifiers: press.modifiers) else {
                    return .ignored
                }
                onSubmit()
                return .handled
            }
            .padding(InputMetrics.textAreaInset)
            .overlay(alignment: .topLeading) {
                if let prompt, text.isEmpty {
                    Text(prompt)
                        .font(AreaFont.code)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, InputMetrics.textAreaInset + 5)
                        .padding(.vertical, InputMetrics.textAreaInset + 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background(AreaColor.textInput.color, in: shape)
            .overlay(
                shape.strokeBorder(
                    AreaColor.separator.color, lineWidth: InputMetrics.textAreaBorderWidth)
            )
            .overlay(
                shape.strokeBorder(
                    AreaColor.focusRing.color, lineWidth: InputMetrics.textAreaFocusRingWidth
                )
                .opacity(isFocused ? 1 : 0)
            )
            .frame(minHeight: minHeight, maxHeight: maxHeight)
            .accessibilityLabel(accessibilityTitle)
    }
}
