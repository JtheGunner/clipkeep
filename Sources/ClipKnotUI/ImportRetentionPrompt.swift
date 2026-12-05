import ClipKnotCore
import SwiftUI

/// An import that waits for the user because it would write entries older than the retention
/// period, which the next maintenance pass deletes.
public struct ImportRetentionPrompt: Equatable, Sendable {
    public let period: RetentionPeriod
    public let affected: Int

    public static let countFailedMessage =
        "Es liess sich nicht prüfen, ob die Aufbewahrung Einträge löschen würde. Nichts wurde importiert."

    private var days: Int { Int(period.days ?? 0) }

    public var title: String { "Trotz Aufbewahrung von \(days) Tagen importieren?" }

    public var message: String {
        let (older, deleted, them) =
            affected == 1
            ? ("1 Eintrag ist", "wird", "ihn")
            : ("\(affected) Einträge sind", "werden", "sie")
        return
            "\(older) älter als \(days) Tage und \(deleted) beim nächsten Wartungslauf (innerhalb etwa einer Stunde) unwiderruflich gelöscht. Wer \(them) behalten will, stellt zuerst unter Einstellungen > Zwischenablage die Aufbewahrung auf «Für immer»."
    }
}

extension View {
    /// Asks before an import writes entries that the retention would delete.
    func importRetentionDialog(
        _ prompt: ImportRetentionPrompt?, confirm: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) -> some View {
        confirmationDialog(
            prompt?.title ?? "",
            isPresented: Binding(get: { prompt != nil }, set: { if !$0 { cancel() } }),
            presenting: prompt
        ) { _ in
            Button("Trotzdem importieren", role: .destructive, action: confirm)
            Button("Abbrechen", role: .cancel, action: cancel)
        } message: {
            Text($0.message)
        }
    }
}
