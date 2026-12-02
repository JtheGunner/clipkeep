import AppKit
import ClipKnotCore
import SwiftUI

/// The settings section for the colours of notes: the user adds colours of their own, names,
/// recolours and deletes them. They show up in the colour menu of every note.
struct NoteColorsSettingsSection: View {
    @State private var palette = NoteColorPalette.shared

    var body: some View {
        Section {
            ForEach(palette.customColors) { color in
                row(for: color)
            }
            Button("Farbe hinzufügen", systemImage: "plus") {
                palette.addColor(
                    name: "", paper: NSColor(srgbRed: 1.0, green: 0.86, blue: 0.64, alpha: 1))
            }
            .disabled(!palette.canAddColor)
            .help(
                palette.canAddColor
                    ? "Eine eigene Notizfarbe anlegen"
                    : "Es sind höchstens \(NoteColorLibrary.limit) eigene Farben möglich")
        } header: {
            Text("Notizfarben")
        } footer: {
            Text(
                "Eigene Farben erscheinen im Farbmenü jeder Notiz, zusätzlich zu den fünf eingebauten. Der Text in Notizen bleibt dunkel. Wird eine Farbe gelöscht, erscheinen ihre Notizen gelb."
            )
        }
    }

    private func row(for color: CustomNoteColor) -> some View {
        VStack(alignment: .leading, spacing: AreaSpacing.heading / 2) {
            HStack {
                ColorPicker(
                    "Farbe von \(color.name)", selection: paper(of: color), supportsOpacity: false
                )
                .labelsHidden()
                TextField(
                    "Name",
                    text: Binding(
                        get: { color.name },
                        set: { palette.renameColor(id: color.id, to: $0) }),
                    prompt: Text("Eigene Farbe")
                )
                Button("Löschen", systemImage: "trash", role: .destructive) {
                    palette.removeColor(id: color.id)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Diese Farbe löschen; ihre Notizen erscheinen gelb")
            }
            if color.contrastWithNoteText < NoteColorLibrary.readableContrast {
                Text("Dunkle Farbe: der dunkle Text in Notizen ist darauf schlecht lesbar.")
                    .font(AreaFont.detail)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func paper(of color: CustomNoteColor) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: palette.paperColor(of: color.noteColor)) },
            set: { palette.recolor(id: color.id, to: NSColor($0)) })
    }
}
