import SwiftUI

/// The details under the entry text: the short facts, then headed sections for copies, session and
/// topic, recognised items and score. The sections sit side by side when the pane is wide and are
/// stacked when it is narrow; the text can be selected and copied.
struct EntryInfoView: View {
    let info: EntryInfo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AreaSpacing.section) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(info.facts, id: \.self) { fact in
                        Text(fact).font(AreaFont.note)
                    }
                }
                SectionColumns {
                    ForEach(info.sections, id: \.self) { section in
                        block(section)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AreaSpacing.inset)
            .textSelection(.enabled)
        }
    }

    private func appearance(of section: EntryInfo.Section) -> (
        title: String, symbol: String, tint: Color
    ) {
        switch section {
        case .occurrences: ("Vorkommen", "doc.on.doc", .blue)
        case .session: ("Sitzung und Thema", "tag", .teal)
        case .entities: ("Erkanntes", "text.viewfinder", .purple)
        case .score: ("Warum so wichtig", "star.leadinghalf.filled", .orange)
        }
    }

    private func block(_ section: EntryInfo.Section) -> some View {
        let look = appearance(of: section)
        return VStack(alignment: .leading, spacing: AreaSpacing.heading) {
            Label(look.title, systemImage: look.symbol)
                .font(AreaFont.heading)
                .foregroundStyle(look.tint)
            content(of: section)
        }
        .padding(AreaSpacing.inset)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .areaCard(AreaColor.tintedCard(look.tint))
    }

    @ViewBuilder
    private func content(of section: EntryInfo.Section) -> some View {
        switch section {
        case .occurrences: occurrences
        case .session: session
        case .entities: entities
        case .score: score
        }
    }

    private var occurrences: some View {
        VStack(alignment: .leading, spacing: AreaSpacing.heading) {
            ForEach(Array(info.occurrences.enumerated()), id: \.offset) { _, occurrence in
                VStack(alignment: .leading, spacing: 1) {
                    labelled("Datum", occurrence.date)
                    if let app = occurrence.app { labelled("App", app) }
                    if let place = occurrence.place { labelled("Ort", place) }
                }
            }
            if info.olderOccurrences > 0 {
                Text("… und \(info.olderOccurrences) ältere")
                    .font(AreaFont.detail).foregroundStyle(.secondary)
            }
        }
    }

    private var session: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let change = info.sessionChange { labelled("Sitzung", change) }
            if let topic = info.topic {
                labelled("Thema", topic.label + (topic.isManual ? " (von Hand zugeordnet)" : ""))
                if !topic.reason.isEmpty { labelled("Grund", topic.reason) }
                if let similarity = topic.similarity { labelled("Ähnlichkeit", similarity) }
            }
        }
    }

    private var entities: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(info.entities.enumerated()), id: \.offset) { _, entity in
                labelled(entity.kind, entity.value)
            }
        }
    }

    private var score: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(info.scoreLines, id: \.self) { line in
                Text(line).font(AreaFont.code)
            }
        }
    }

    private func labelled(_ label: String, _ value: String) -> some View {
        Text("\(Text(label + ": ").foregroundStyle(.secondary))\(value)").font(AreaFont.note)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
