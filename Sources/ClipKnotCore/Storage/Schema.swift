public enum Schema {
    public static let latestVersion = 23
    public static let migrations = [
        version1, version2, version3, version4, version5, version6, version7, version8, version9,
        version10, version11, version12, version13, version14, version15, version16, version17,
        version18, version19, version20, version21, version22,
        version23,
    ]
    public static let migrator = Migrator(migrations: migrations)

    /// Copied images: the encoded bytes (PNG or TIFF) go into `contents.image_data`, so they are
    /// encrypted with the rest of the database. Text entries keep it NULL. Versions 14 and 15 are
    /// taken by other changes.
    private static let version16 = Migration(
        version: 16,
        statements: ["ALTER TABLE contents ADD COLUMN image_data BLOB"])

    private static let version1 = Migration(
        version: 1,
        statements: [
            """
            CREATE TABLE contents (
                id INTEGER PRIMARY KEY,
                hash TEXT NOT NULL UNIQUE,
                normalized_hash TEXT NOT NULL,
                text TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'text',
                first_seen_at REAL NOT NULL
            )
            """,
            "CREATE INDEX contents_normalized_hash ON contents(normalized_hash)",
            """
            CREATE TABLE topics (
                id INTEGER PRIMARY KEY,
                label TEXT NOT NULL,
                created_at REAL NOT NULL
            )
            """,
            """
            CREATE TABLE sessions (
                id INTEGER PRIMARY KEY,
                started_at REAL NOT NULL,
                ended_at REAL NOT NULL,
                topic_id INTEGER REFERENCES topics(id) ON DELETE SET NULL
            )
            """,
            """
            CREATE TABLE copy_events (
                id INTEGER PRIMARY KEY,
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                copied_at REAL NOT NULL,
                app_bundle_id TEXT,
                app_name TEXT,
                window_title TEXT,
                url TEXT,
                session_id INTEGER REFERENCES sessions(id) ON DELETE SET NULL
            )
            """,
            "CREATE INDEX copy_events_content_id ON copy_events(content_id)",
            "CREATE INDEX copy_events_copied_at ON copy_events(copied_at)",
            """
            CREATE TABLE entities (
                id INTEGER PRIMARY KEY,
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                kind TEXT NOT NULL,
                value TEXT NOT NULL,
                UNIQUE (content_id, kind, value)
            )
            """,
            "CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL)",
        ])

    /// Search support: a folded copy of the text, the time of the latest copy (so listing and
    /// ranking never scan `copy_events`), and a trigram full-text index over the folded text.
    /// The trigram tokenizer matches substrings and ignores case; queries need three characters.
    /// `search_text` is filled by `SearchText.fold`; the backfill below is ASCII-only and exists
    /// for databases created before this version.
    private static let version2 = Migration(
        version: 2,
        statements: [
            "ALTER TABLE contents ADD COLUMN search_text TEXT NOT NULL DEFAULT ''",
            "ALTER TABLE contents ADD COLUMN last_copied_at REAL NOT NULL DEFAULT 0",
            """
            UPDATE contents SET
                search_text = lower(text),
                last_copied_at = COALESCE(
                    (SELECT max(copied_at) FROM copy_events WHERE content_id = contents.id),
                    first_seen_at)
            """,
            "CREATE INDEX contents_last_copied_at ON contents(last_copied_at DESC, id DESC)",
            """
            CREATE TRIGGER copy_events_touch_content AFTER INSERT ON copy_events BEGIN
                UPDATE contents SET last_copied_at = max(last_copied_at, new.copied_at)
                WHERE id = new.content_id;
            END
            """,
            """
            CREATE VIRTUAL TABLE contents_fts USING fts5(
                search_text, content='contents', content_rowid='id', tokenize='trigram'
            )
            """,
            """
            CREATE TRIGGER contents_fts_insert AFTER INSERT ON contents BEGIN
                INSERT INTO contents_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
            """
            CREATE TRIGGER contents_fts_delete AFTER DELETE ON contents BEGIN
                INSERT INTO contents_fts(contents_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
            END
            """,
            """
            CREATE TRIGGER contents_fts_update AFTER UPDATE OF id, search_text ON contents BEGIN
                INSERT INTO contents_fts(contents_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
                INSERT INTO contents_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
            "INSERT INTO contents_fts(contents_fts) VALUES ('rebuild')",
        ])

    /// Duplicate detection: a SimHash fingerprint per content, a band index that finds candidates
    /// without scanning every row, and links between related contents. Nothing is merged or
    /// overwritten; a link only records that two stored texts belong together.
    private static let version3 = Migration(
        version: 3,
        statements: [
            "ALTER TABLE contents ADD COLUMN simhash INTEGER",
            """
            CREATE TABLE content_bands (
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                band INTEGER NOT NULL,
                value INTEGER NOT NULL,
                simhash INTEGER NOT NULL,
                PRIMARY KEY (content_id, band)
            )
            """,
            "CREATE INDEX content_bands_lookup ON content_bands(band, value, content_id, simhash)",
            """
            CREATE TABLE content_links (
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                related_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                kind TEXT NOT NULL,
                distance INTEGER NOT NULL,
                PRIMARY KEY (content_id, related_id)
            )
            """,
            "CREATE INDEX content_links_related ON content_links(related_id)",
        ])

    /// Ranking: a pin flag, the tier and a 0...1 importance boost per content. Importance is
    /// recomputed from the copy history by `RankingService`; the index serves unfiltered
    /// listings.
    private static let version4 = Migration(
        version: 4,
        statements: [
            "ALTER TABLE contents ADD COLUMN pinned INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE contents ADD COLUMN tier TEXT NOT NULL DEFAULT 'hot'",
            "ALTER TABLE contents ADD COLUMN importance REAL NOT NULL DEFAULT 0",
            "CREATE INDEX contents_importance ON contents(importance DESC, last_copied_at DESC, id DESC)",
            "CREATE INDEX copy_events_content_recent ON copy_events(content_id, copied_at DESC, id DESC)",
        ])

    /// User actions: star, soft delete (undoable; hidden from search and views until purged),
    /// a net more/less-like-this counter, and an append-only log of every action with a snapshot
    /// of the item's features. The log outlives its content (`ON DELETE SET NULL`) so the
    /// signals stay usable for a later learning model.
    private static let version5 = Migration(
        version: 5,
        statements: [
            "ALTER TABLE contents ADD COLUMN starred INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE contents ADD COLUMN deleted_at REAL",
            "ALTER TABLE contents ADD COLUMN feedback INTEGER NOT NULL DEFAULT 0",
            "CREATE INDEX contents_deleted_at ON contents(deleted_at) WHERE deleted_at IS NOT NULL",
            """
            CREATE TABLE feedback_events (
                id INTEGER PRIMARY KEY,
                content_id INTEGER REFERENCES contents(id) ON DELETE SET NULL,
                action TEXT NOT NULL CHECK (action IN
                    ('pin', 'unpin', 'star', 'unstar', 'delete', 'restore', 'recopy', 'more', 'less')),
                created_at REAL NOT NULL,
                kind TEXT NOT NULL,
                app_bundle_id TEXT,
                importance REAL NOT NULL,
                copy_count INTEGER NOT NULL
            )
            """,
            "CREATE INDEX feedback_events_content_id ON feedback_events(content_id)",
        ])

    /// Sessions: stable identity by first event (so recomputing keeps ids and topic links), how the
    /// session started, and summary metadata. Existing copy events get their session from
    /// `SessionService.rebuild`.
    private static let version6 = Migration(
        version: 6,
        statements: [
            "ALTER TABLE sessions ADD COLUMN first_event_id INTEGER",
            "ALTER TABLE sessions ADD COLUMN event_count INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE sessions ADD COLUMN start_reason TEXT NOT NULL DEFAULT 'first'",
            "ALTER TABLE sessions ADD COLUMN start_detail TEXT NOT NULL DEFAULT ''",
            "ALTER TABLE sessions ADD COLUMN dominant_apps TEXT NOT NULL DEFAULT '[]'",
            "ALTER TABLE sessions ADD COLUMN top_entities TEXT NOT NULL DEFAULT '[]'",
            "CREATE UNIQUE INDEX sessions_first_event_id ON sessions(first_event_id)",
            "CREATE INDEX sessions_started_at ON sessions(started_at DESC)",
            "CREATE INDEX copy_events_session_id ON copy_events(session_id)",
        ])

    /// Topics: per-session clustering input (word counts and structural features, refreshed when
    /// the session's event count changed), the explanation and score of the assignment, a lock for
    /// manual placements, and per-topic keywords. A topic is identified by its oldest session
    /// (`anchor_session_id`) so recomputing keeps topic ids.
    private static let version7 = Migration(
        version: 7,
        statements: [
            "ALTER TABLE sessions ADD COLUMN term_counts TEXT NOT NULL DEFAULT '{}'",
            "ALTER TABLE sessions ADD COLUMN features TEXT NOT NULL DEFAULT '[]'",
            "ALTER TABLE sessions ADD COLUMN indexed_events INTEGER NOT NULL DEFAULT -1",
            "ALTER TABLE sessions ADD COLUMN topic_locked INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE sessions ADD COLUMN topic_reason TEXT NOT NULL DEFAULT ''",
            "ALTER TABLE sessions ADD COLUMN topic_score REAL NOT NULL DEFAULT 0",
            "ALTER TABLE topics ADD COLUMN keywords TEXT NOT NULL DEFAULT '[]'",
            "ALTER TABLE topics ADD COLUMN label_is_manual INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE topics ADD COLUMN anchor_session_id INTEGER",
            "CREATE UNIQUE INDEX topics_anchor_session_id ON topics(anchor_session_id)",
            "CREATE INDEX sessions_topic_id ON sessions(topic_id)",
            // Session ids can be handed out again after a delete, so a topic must not keep the anchor.
            """
            CREATE TRIGGER sessions_release_topic_anchor AFTER DELETE ON sessions
            BEGIN
                UPDATE topics SET anchor_session_id = NULL WHERE anchor_session_id = OLD.id;
            END
            """,
        ])

    /// Secrets parked in the Keychain. The table never holds the secret itself: `vault_key` names
    /// the Keychain item and `content_id` points to a placeholder text such as
    /// "OpenAI API-Key · github.com · 26.10.2026 19:05 → gesichert".
    /// States: parked, transferred (confirmed in Bitwarden), deleted (removed from the Keychain),
    /// lost (the Keychain item disappeared).
    private static let version8 = Migration(
        version: 8,
        statements: [
            """
            CREATE TABLE parked_secrets (
                id INTEGER PRIMARY KEY,
                vault_key TEXT NOT NULL UNIQUE,
                -- Keyed hash (key lives in the Keychain), only for spotting repeated copies.
                fingerprint TEXT NOT NULL DEFAULT '',
                content_id INTEGER REFERENCES contents(id) ON DELETE SET NULL,
                kind TEXT NOT NULL,
                label TEXT NOT NULL,
                state TEXT NOT NULL DEFAULT 'parked'
                    CHECK (state IN ('parked', 'transferred', 'deleted', 'lost')),
                parked_at REAL NOT NULL,
                transferred_at REAL,
                deleted_at REAL
            )
            """,
            "CREATE INDEX parked_secrets_state ON parked_secrets(state)",
            "CREATE INDEX parked_secrets_fingerprint ON parked_secrets(fingerprint)",
        ])

    /// Texts the user declared "not a secret". Only the keyed fingerprint is kept (see
    /// `parked_secrets`), so the list shows a placeholder label, never the text.
    private static let version9 = Migration(
        version: 9,
        statements: [
            """
            CREATE TABLE secret_exceptions (
                id INTEGER PRIMARY KEY,
                fingerprint TEXT NOT NULL UNIQUE,
                label TEXT NOT NULL,
                created_at REAL NOT NULL
            )
            """
        ])

    /// Lookups of sessions and topics by entity (repository, domain, ticket).
    private static let version10 = Migration(
        version: 10,
        statements: ["CREATE INDEX entities_kind_value ON entities(kind, value, content_id)"])

    /// The id Bitwarden gave the secure note, so a secret can be fetched back directly. It is
    /// not secret: without an unlocked vault it opens nothing.
    private static let version11 = Migration(
        version: 11,
        statements: ["ALTER TABLE parked_secrets ADD COLUMN vault_item_id TEXT"])

    /// Snippets: a collection of code kept apart from the clipboard history. It has no link to
    /// `contents`, so clipboard history maintenance never touches it. `snippet_rejections` remembers the
    /// hash of every deleted snippet so the same text is not captured again.
    private static let version12 = Migration(
        version: 12,
        statements: [
            """
            CREATE TABLE snippets (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL,
                hash TEXT NOT NULL UNIQUE,
                language TEXT NOT NULL,
                origin TEXT NOT NULL,
                app_name TEXT,
                search_text TEXT NOT NULL,
                created_at REAL NOT NULL,
                last_copied_at REAL NOT NULL,
                copy_count INTEGER NOT NULL DEFAULT 1
            )
            """,
            "CREATE INDEX snippets_last_copied_at ON snippets(last_copied_at DESC, id DESC)",
            "CREATE TABLE snippet_rejections (hash TEXT PRIMARY KEY)",
            """
            CREATE VIRTUAL TABLE snippets_fts USING fts5(
                search_text, content='snippets', content_rowid='id', tokenize='trigram'
            )
            """,
            """
            CREATE TRIGGER snippets_fts_insert AFTER INSERT ON snippets BEGIN
                INSERT INTO snippets_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
            """
            CREATE TRIGGER snippets_fts_delete AFTER DELETE ON snippets BEGIN
                INSERT INTO snippets_fts(snippets_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
            END
            """,
            """
            CREATE TRIGGER snippets_fts_update AFTER UPDATE OF id, search_text ON snippets BEGIN
                INSERT INTO snippets_fts(snippets_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
                INSERT INTO snippets_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
        ])

    /// Global templates with variables. A table of their own: they are never clipboard content.
    private static let version14 = Migration(
        version: 14,
        statements: [
            """
            CREATE TABLE templates (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                body TEXT NOT NULL,
                search_text TEXT NOT NULL,
                created_at REAL NOT NULL,
                updated_at REAL NOT NULL
            )
            """
        ])

    /// Snippets that differ only in values merge into one snippet with several variants. The
    /// exact text and hash move to `snippet_variants`; `snippets` keeps the representative
    /// variant's text and app, the summed count and the latest copy time, and is looked up by
    /// `(language, shape_hash)`. `snippets.hash` is `NOT NULL UNIQUE`, so the table is rebuilt
    /// without it; the old hashes are kept in `snippet_variant_seed` for the Swift step, which
    /// computes the shapes and merges (see `SnippetShapeMigration`) and drops it again. It is a
    /// main-schema table, not a TEMP one, so the copied texts stay in the database file with
    /// every other table, never in a separate temp store, and roll back with the transaction.
    private static let version13 = Migration(
        version: 13,
        statements: [
            """
            CREATE TABLE snippet_variant_seed AS
            SELECT id AS snippet_id, text, hash, origin, app_name, created_at, last_copied_at,
                copy_count
            FROM snippets
            """,
            """
            CREATE TABLE snippets_new (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                text TEXT NOT NULL,
                language TEXT NOT NULL,
                origin TEXT NOT NULL,
                app_name TEXT,
                search_text TEXT NOT NULL,
                created_at REAL NOT NULL,
                last_copied_at REAL NOT NULL,
                copy_count INTEGER NOT NULL DEFAULT 1,
                shape_hash TEXT NOT NULL DEFAULT '',
                shape_version INTEGER NOT NULL DEFAULT 0,
                comment TEXT,
                representative_variant_id INTEGER
            )
            """,
            """
            INSERT INTO snippets_new
                (id, text, language, origin, app_name, search_text, created_at, last_copied_at,
                 copy_count)
            SELECT id, text, language, origin, app_name, search_text, created_at, last_copied_at,
                copy_count
            FROM snippets
            """,
            // Keep the id sequence, so ids of deleted snippets are not handed out again.
            "DELETE FROM sqlite_sequence WHERE name = 'snippets_new'",
            """
            INSERT INTO sqlite_sequence(name, seq)
            SELECT 'snippets_new', seq FROM sqlite_sequence WHERE name = 'snippets'
            """,
            "DROP TRIGGER snippets_fts_insert",
            "DROP TRIGGER snippets_fts_delete",
            "DROP TRIGGER snippets_fts_update",
            "DROP TABLE snippets_fts",
            "DROP TABLE snippets",
            "ALTER TABLE snippets_new RENAME TO snippets",
            "CREATE INDEX snippets_last_copied_at ON snippets(last_copied_at DESC, id DESC)",
            "CREATE INDEX snippets_language_shape ON snippets(language, shape_hash)",
            """
            CREATE TABLE snippet_variants (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                snippet_id INTEGER NOT NULL REFERENCES snippets(id) ON DELETE CASCADE,
                text TEXT NOT NULL,
                hash TEXT NOT NULL UNIQUE,
                -- How this variant came in, with the values of snippets.origin. Only recorded.
                origin TEXT NOT NULL DEFAULT 'auto',
                -- The source app of this variant; the snippet shows the representative's.
                app_name TEXT,
                created_at REAL NOT NULL,
                last_copied_at REAL NOT NULL,
                copy_count INTEGER NOT NULL DEFAULT 1
            )
            """,
            """
            CREATE INDEX snippet_variants_snippet_id
            ON snippet_variants(snippet_id, last_copied_at DESC, id DESC)
            """,
            """
            CREATE VIRTUAL TABLE snippets_fts USING fts5(
                search_text, content='snippets', content_rowid='id', tokenize='trigram'
            )
            """,
            """
            CREATE TRIGGER snippets_fts_insert AFTER INSERT ON snippets BEGIN
                INSERT INTO snippets_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
            """
            CREATE TRIGGER snippets_fts_delete AFTER DELETE ON snippets BEGIN
                INSERT INTO snippets_fts(snippets_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
            END
            """,
            """
            CREATE TRIGGER snippets_fts_update AFTER UPDATE OF id, search_text ON snippets BEGIN
                INSERT INTO snippets_fts(snippets_fts, rowid, search_text)
                VALUES ('delete', old.id, old.search_text);
                INSERT INTO snippets_fts(rowid, search_text) VALUES (new.id, new.search_text);
            END
            """,
            "INSERT INTO snippets_fts(snippets_fts) VALUES ('rebuild')",
        ],
        step: SnippetShapeMigration.run)

    /// Pasteboards: named groups of clipboard history entries that no automatic cleanup removes. `name_key`
    /// is the folded name, so names are unique regardless of case. A shortcut belongs to one entry
    /// in one pasteboard and is unique across all pasteboards, so typing it names exactly one entry.
    /// Deleting a pasteboard only removes its memberships, never the entries.
    private static let version15 = Migration(
        version: 15,
        statements: [
            """
            CREATE TABLE pasteboards (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL,
                name_key TEXT NOT NULL UNIQUE,
                created_at REAL NOT NULL
            )
            """,
            """
            CREATE TABLE pasteboard_items (
                pasteboard_id INTEGER NOT NULL REFERENCES pasteboards(id) ON DELETE CASCADE,
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                shortcut TEXT,
                added_at REAL NOT NULL,
                PRIMARY KEY (pasteboard_id, content_id)
            )
            """,
            "CREATE INDEX pasteboard_items_content_id ON pasteboard_items(content_id)",
            """
            CREATE UNIQUE INDEX pasteboard_items_shortcut ON pasteboard_items(shortcut)
            WHERE shortcut IS NOT NULL
            """,
        ])

    /// Entries imported by Clipkeep carry its import id; they move to the ClipKnot one (see
    /// `LegacyImportSourceMigration`). Versions 14 to 17 were already taken when the rename landed,
    /// so it runs last.
    private static let version18 = Migration(
        version: 18, statements: [], step: LegacyImportSourceMigration.run)

    /// A log of what the palette pasted and into which app, for the next-paste suggestions. It
    /// holds ids and bundle identifiers only, never text, and goes away with its content.
    private static let version19 = Migration(
        version: 19,
        statements: [
            """
            CREATE TABLE paste_events (
                id INTEGER PRIMARY KEY,
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                pasted_at REAL NOT NULL,
                app_bundle_id TEXT
            )
            """,
            "CREATE INDEX paste_events_pasted_at ON paste_events(pasted_at)",
            "CREATE INDEX paste_events_content_id ON paste_events(content_id)",
        ])

    /// Text recognised in images. `image_text_state` is 0 (not recognised yet), 1 (done), 2 (kept
    /// out because it held a secret or matched an ignore rule) or 3 (failed, retried up to
    /// `ImageTextIndexer.maximumAttempts` times); it only means something for rows of the kind
    /// `image`. The recognised text is searchable through `search_text`. Invariant: no code may
    /// rebuild `search_text` from `text` alone for an image, or it drops that text, and the
    /// text and `search_text` are always written in one UPDATE.
    private static let version20 = Migration(
        version: 20,
        statements: [
            "ALTER TABLE contents ADD COLUMN image_text TEXT",
            "ALTER TABLE contents ADD COLUMN image_text_state INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE contents ADD COLUMN image_text_attempts INTEGER NOT NULL DEFAULT 0",
            """
            CREATE INDEX contents_image_text_pending ON contents(id)
            WHERE kind = 'image' AND image_text_state IN (0, 3)
            """,
        ])

    /// The rich flavours (RTF, HTML) of a copied text, kept next to the plain text. Dedup and
    /// search stay on the plain text; the flavours only come back when the entry is pasted. A row
    /// goes with its entry. `WITHOUT ROWID` is avoided on purpose: it handles large blobs badly.
    private static let version21 = Migration(
        version: 21,
        statements: [
            """
            CREATE TABLE content_flavors (
                content_id INTEGER NOT NULL REFERENCES contents(id) ON DELETE CASCADE,
                type TEXT NOT NULL CHECK (type IN ('public.rtf', 'public.html')),
                data BLOB NOT NULL,
                PRIMARY KEY (content_id, type)
            )
            """
        ])

    /// Entries and snippet variants are identified by `ContentHashing.canonicalHash` (line endings
    /// and Unicode composition unified) instead of the exact bytes. Existing rows are rehashed and
    /// the ones that now collide are merged (see `CanonicalHashMigration`).
    private static let version22 = Migration(
        version: 22, statements: [], step: CanonicalHashMigration.run)

    /// A topic the user chose for a snippet. Without one the topic is derived from the text (see
    /// `SnippetTopic`). No backfill: existing rows stay unset and keep their derived topic.
    private static let version23 = Migration(
        version: 23,
        statements: ["ALTER TABLE snippets ADD COLUMN topic_override TEXT"])
}
