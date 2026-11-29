import SwiftUI

/// The sections under the entry text: copies, session and topic, recognised items, score.
/// The text can be selected and copied; the rows wrap with the width of the window.
struct EntryInfoView: View {
    let info: EntryInfo

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(info.facts, id: \.self) { fact in
                        Text(fact).font(AreaFont.note)
                    }
                }
                if !info.occurrences.isEmpty { occurrences }
                if info.hasSessionSection { session }
                if !info.entities.isEmpty { entities }
                if !info.scoreLines.isEmpty { score }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .textSelection(.enabled)
        }
        .areaCard(.quaternary.opacity(0.5))
        .padding(.horizontal, 12)
    }

    private var occurrences: some View {
        section("Vorkommen") {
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
        section("Sitzung und Thema") {
            if let change = info.sessionChange { labelled("Sitzung", change) }
            if let topic = info.topic {
                labelled("Thema", topic.label + (topic.isManual ? " (von Hand zugeordnet)" : ""))
                if !topic.reason.isEmpty { labelled("Grund", topic.reason) }
                if let similarity = topic.similarity { labelled("Ähnlichkeit", similarity) }
            }
        }
    }

    private var entities: some View {
        section("Erkanntes") {
            ForEach(Array(info.entities.enumerated()), id: \.offset) { _, entity in
                labelled(entity.kind, entity.value)
            }
        }
    }

    private var score: some View {
        section("Warum so wichtig") {
            ForEach(info.scoreLines, id: \.self) { line in
                Text(line).font(AreaFont.code)
            }
        }
    }

    private func section<Content: View>(
        _ title: String, @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AreaFont.heading)
            content()
        }
    }

    private func labelled(_ label: String, _ value: String) -> some View {
        Text("\(Text(label + ": ").foregroundStyle(.secondary))\(value)").font(AreaFont.note)
    }
}
