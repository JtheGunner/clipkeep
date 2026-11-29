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
    static let scriptInterface =
        "Mit dem Befehl „clipknot“ im Terminal oder in Skripten durchsuchst und liest du deine Zwischenablage-Historie, kopierst Einträge in die Zwischenablage und legst neue an. ClipKnot muss dafür laufen."
}
