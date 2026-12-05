import AppKit
import SwiftUI
import Testing

@testable import ClipKnotUI

/// SwiftUI focus moves only in a key window, which a test process never has.
private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

/// An input field in a window off every screen, laid out as the app lays it out.
@MainActor private struct HostedInput {
    static let windowWidth: CGFloat = 500

    let window: NSWindow
    let host: NSHostingView<AnyView>

    init(_ root: some View) async throws {
        window = KeyWindow(
            contentRect: NSRect(x: 0, y: 0, width: Self.windowWidth, height: 200),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host = NSHostingView(rootView: AnyView(root))
        host.sizingOptions = []
        window.contentView = host
        // Shown far off every screen: SwiftUI focus only moves in an ordered window.
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        try await settle()
    }

    func settle() async throws {
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        window.layoutIfNeeded()
    }

    /// The editable AppKit field behind the SwiftUI text field.
    func field() throws -> NSTextField {
        try #require(Self.field(in: host))
    }

    /// The frame of the AppKit field in window coordinates.
    func fieldFrame() throws -> NSRect {
        let field = try field()
        return field.convert(field.bounds, to: nil)
    }

    var isEditing: Bool { window.firstResponder is NSText }

    func click(at point: NSPoint) async throws {
        let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
            try #require(
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                    clickCount: 1, pressure: 1))
        }
        window.sendEvent(events[0])
        window.sendEvent(events[1])
        try await settle()
    }

    private static func field(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable { return field }
        return view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}

private struct FocusableInput: View {
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @FocusState private var focusedName: String?
    let binding: Binding

    enum Binding: CaseIterable { case none, plain, named }

    var body: some View {
        Group {
            switch binding {
            case .none: InputField(text: $text, prompt: "Text", systemImage: "tag")
            case .plain:
                InputField(text: $text, prompt: "Text", systemImage: "tag", focus: $isFocused)
            case .named:
                InputField(
                    text: $text, prompt: "Text", systemImage: "tag", namedFocus: $focusedName,
                    focusName: "text")
            }
        }
        .padding(40)
    }
}

@MainActor
@Suite("Input field layout", .serialized)
struct InputFieldLayoutTests {
    /// A grouped form insets its rows; a field that fills the row starts well before this.
    private let leadingLimit: CGFloat = 60

    @Test(arguments: [false, true])
    func aGroupedFormKeepsThePromptInTheFieldAndTheFieldAtTheLeadingEdge(isSecure: Bool)
        async throws
    {
        let input = try await HostedInput(
            Form {
                InputField(text: .constant(""), prompt: "Hinweis", isSecure: isSecure)
            }
            .formStyle(.grouped))

        #expect(try input.field().placeholderString == "Hinweis")
        #expect(try input.fieldFrame().minX < leadingLimit)
        #expect(try input.fieldFrame().width > HostedInput.windowWidth * 0.8)
    }

    /// A grouped form sets the text of its fields at the trailing edge unless told otherwise.
    @Test(arguments: [false, true])
    func typingInAGroupedFormStartsAtTheLeadingEdge(isSecure: Bool) async throws {
        let input = try await HostedInput(
            Form {
                InputField(text: .constant("abc"), prompt: "Hinweis", isSecure: isSecure)
            }
            .formStyle(.grouped))
        let field = try input.field()
        input.window.makeFirstResponder(field)
        try await input.settle()
        let editor = try #require(field.currentEditor() as? NSTextView)

        let start = editor.firstRect(
            forCharacterRange: NSRange(location: 0, length: 1), actualRange: nil)
        let startInWindow = input.window.convertFromScreen(start).minX

        #expect(try startInWindow - input.fieldFrame().minX < InputMetrics.horizontalInset)
    }

    @Test func aColumnFormDoesNotRepeatTheNameInFrontOfTheText() async throws {
        let input = try await HostedInput(
            Form {
                LabeledContent("Name") { InputField(text: .constant(""), prompt: "Name") }
            }
            .formStyle(.columns))

        #expect(try input.field().placeholderString == "Name")
    }

    /// A label above the field names it better than the example shown inside it.
    @Test func aSeparatelyNamedFieldStillShowsThePrompt() async throws {
        let input = try await HostedInput(
            InputField(text: .constant(""), prompt: "z. B. abc", accessibilityTitle: "Regel"))

        #expect(try input.field().placeholderString == "z. B. abc")
    }

    /// The margin of the capsule, around the text field itself, belongs to the field too.
    @Test(arguments: FocusableInput.Binding.allCases)
    private func aClickNextToTheTextFocusesTheField(binding: FocusableInput.Binding) async throws {
        let input = try await HostedInput(FocusableInput(binding: binding))
        let frame = try input.fieldFrame()
        input.window.makeFirstResponder(nil)
        #expect(!input.isEditing)

        try await input.click(
            at: NSPoint(x: frame.maxX + InputMetrics.horizontalInset / 2, y: frame.midY))

        #expect(input.isEditing)
    }
}
