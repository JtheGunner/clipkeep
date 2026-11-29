import ClipKnotCore

/// What the main window's areas work with once the database is open. An area that needs a shared,
/// stateful instance (one that must not exist twice) adds it here when it is migrated.
public final class AppServices: Sendable {
    public let database: Database

    public init(database: Database) {
        self.database = database
    }
}
