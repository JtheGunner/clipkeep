/// Short explanations shown in the areas that need one.
enum HelpTexts {
    static let templates =
        "Ein Template ist ein Textbaustein mit Feldern. In der Suchpalette (Tab bis „Templates“) wählst du es aus; ClipKnot fragt die Felder ab und fügt das fertige Ergebnis ein. Templates erscheinen nie in der Zwischenablage und werden nicht auf Secrets geprüft."

    static let templateFields =
        "Felder: {{name}} Freitext · {{name:date}} Datum · {{name:clipboard}} Inhalt der Zwischenablage · {{name:choice:a|b|c}} Auswahl"

    static let filters =
        "Ein Filter wandelt einen Eintrag beim Einfügen um. Er besteht aus Schritten, die von oben nach unten laufen: eingebaute Umwandlungen, Präfix, Suffix oder Ersetzen. Unten zeigt die Vorschau Before und After. Mit dem Kürzel wendest du den Filter in der Suchpalette an (⌥Return, dann „Kürzel eingeben …“); ⌃⌥F fügt den neuesten Eintrag mit dem zuletzt benutzten Filter ein. Auf Bilder wirken Filter nicht."
}

extension HelpTexts {
    static let pasteboards =
        "Ein Pasteboard ist eine benannte Gruppe von Einträgen aus der Zwischenablage-Historie. Kein automatisches Aufräumen entfernt Einträge, die in einem Pasteboard liegen; nur du nimmst sie wieder heraus.\n\nAnlegen: oben auf „Neues Pasteboard“ klicken und einen Namen vergeben. Einträge hinzufügen: in der Zwischenablage im Menü „Pasteboard“ eines Eintrags.\n\nNutzen: Tippe in der Suchpalette „@Name“, um nur dieses Pasteboard zu durchsuchen. Mit einem Kürzel (Rechtsklick auf einen Eintrag, „Kürzel festlegen …“) steht der Eintrag ganz oben, sobald du das Kürzel in der Palette tippst. Löschen entfernt nur die Gruppe, nicht die Einträge."

    static let templatesHelp =
        "Ein Template ist ein Textbaustein mit Feldern, den du oft wieder brauchst.\n\nAnlegen: oben auf „Neues Template“ klicken, einen Namen und den Text mit Feldern eingeben und mit ⌘S speichern.\n\nNutzen: In der Suchpalette wechselst du mit Tab bis „Templates“ und wählst eines aus. ClipKnot fragt die Felder in einem Formular ab und fügt das fertige Ergebnis ein; Abbrechen fügt nichts ein. Templates erscheinen nie in der Zwischenablage-Historie und werden nicht auf Secrets geprüft.\n\n"
        + templateFields

    static let snippets =
        "Snippets sind gesammelte Code- und Konfigurationstexte. Automatisch erfasst werden Shell, SQL und YAML; von Hand wählst du auch andere Sprachen oder Klartext. Secrets sind darin durch Platzhalter ersetzt; Texte, die sich nur in Werten wie Pfaden oder Zahlen unterscheiden, bilden ein Snippet mit mehreren Varianten. Mit ⌃⌥S öffnest du die Palette auf den Snippets. Über das Plus legst du ein Snippet von Hand an. Sprache und Thema änderst du im Detail oder per Rechtsklick auf eine Zeile; ohne eigenes Thema gilt das aus dem Text gelesene."

    static let notes =
        "Notizen sind Texte, die du in ClipKnot festhältst. Lege oben mit dem Plus oder mit ⌃⌥K eine an. Über das Fenster-Symbol rechts in der Zeile lässt sich eine Notiz als schwebende Notiz in einem eigenen Fenster lösen."

    static let importFile =
        "Der Import liest eine Textdatei mit gesammelten Einträgen und legt sie in der Zwischenablage-Historie ab. Wähle die Datei, stelle ein, woran die Einträge getrennt werden, prüfe die Vorschau und importiere. Unten stehen die bisherigen Importe; einen Import kannst du wieder löschen."

    static var all: [String] {
        [
            templates, templateFields, filters, scriptInterface, pasteboards, templatesHelp,
            snippets, notes, importFile,
        ]
    }

    static let scriptInterface =
        "Mit dem Befehl „clipknot“ im Terminal oder in Skripten durchsuchst und liest du deine Zwischenablage-Historie, kopierst Einträge in die Zwischenablage und legst neue an. ClipKnot muss dafür laufen. Derselbe Schalter gilt für die ClipKnot-Aktionen in der Kurzbefehle-App; für sie startet macOS ClipKnot bei Bedarf."
}
