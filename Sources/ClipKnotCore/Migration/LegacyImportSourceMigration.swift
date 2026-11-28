import Foundation

/// Renames the import id Clipkeep stored on imported copies to the ClipKnot one, so files
/// imported before the rename stay in the "remove import" list and count as the same source as
/// new imports.
///
/// It runs as a schema migration, so only on ClipKnot's own database: the Clipkeep database is
/// copied, never migrated, and stays untouched. When no entry carries the old id it changes
/// nothing.
enum LegacyImportSourceMigration {
    static func run(_ connection: Connection) throws {
        let legacy = SQLValue.text(LegacyNames.importBundleID)
        let current = SQLValue.text(TextImporter.importBundleID)
        try connection.execute(
            "UPDATE copy_events SET app_bundle_id = ? WHERE app_bundle_id = ?", [current, legacy])
        try connection.execute(
            "UPDATE feedback_events SET app_bundle_id = ? WHERE app_bundle_id = ?",
            [current, legacy])
        // Session summaries keep the dominant apps as a JSON list of quoted bundle ids.
        try connection.execute(
            """
            UPDATE sessions SET dominant_apps = replace(dominant_apps, ?1, ?2)
            WHERE instr(dominant_apps, ?1) > 0
            """,
            [.text(quoted(LegacyNames.importBundleID)), .text(quoted(TextImporter.importBundleID))]
        )
    }

    private static func quoted(_ bundleID: String) -> String { "\"\(bundleID)\"" }
}
