import ClipKnotCore
import SwiftUI

/// The fields of a template, asked for before it is pasted.
public struct TemplateFillView: View {
    @Bindable private var model: TemplateFillModel
    @FocusState private var focusedField: String?

    public init(model: TemplateFillModel) {
        self.model = model
    }

    public var body: some View {
        Form {
            ForEach($model.entries) { $entry in
                control(for: $entry)
            }
        }
        .formStyle(.columns)
        .frame(width: 340)
        .onAppear { focusedField = model.entries.first?.field.name }
    }

    @ViewBuilder private func control(for entry: Binding<TemplateFillModel.Entry>) -> some View {
        let field = entry.wrappedValue.field
        switch field.kind {
        case .text, .clipboard:
            LabeledContent(field.name) {
                InputField(
                    text: entry.text, prompt: field.name,
                    namedFocus: $focusedField, focusName: field.name)
            }
        case .choice(let options):
            Picker(field.name, selection: entry.text) {
                ForEach(options, id: \.self) { Text($0).tag($0) }
            }
        case .date:
            DatePicker(field.name, selection: entry.date, displayedComponents: .date)
        }
    }
}
