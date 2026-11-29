# CLIPK-84: Scriptable interface (CLI)

## Why

Terminal scripts and Shortcuts (via "Run Shell Script") should be able to drive ClipKnot: search the clipboard history, read an entry, add an entry, and copy an entry, optionally through a filter, to the clipboard. Today there is no interface of any kind. The history is SQLCipher-encrypted and secrets are parked in the Keychain, so the interface must not become a way around either.

The owner's use cases are a terminal script using a CLI and Shortcuts. Nothing more concrete is planned yet.

## Goals

- A `clipknot` command-line tool, shipped inside the app bundle, with the commands `search`, `get`, `add`, `copy` and `filters`.
- The running app answers the commands over a local socket; the CLI is a thin client.
- Secrets are never returned: not by `search`, not by `get`, not by `copy`.
- The interface is off by default, switched on in Settings, and switched off again at any time.
- Errors never contain entry content.
- Input is validated; the README documents every command with examples.
- Tests cover each command and the refusal while the interface is off.

## Non-goals

- A network API (explicitly out of scope in the ticket).
- App Intents for the Shortcuts app: separate follow-up ticket. Shortcuts uses "Run Shell Script" with the CLI meanwhile.
- A URL scheme and AppleScript dictionary. Both stay possible later on top of the same command layer.
- Pasting into another app (`--into`): the user decided `copy` is enough.
- Per-client approval prompts or authentication tokens. The boundary is "same macOS user, interface switched on".
- Running without the app: the CLI does not open the database itself.

## Approaches considered

| Approach | Trade-off | Decision |
|---|---|---|
| A. App as server on a Unix socket, `clipknot` as thin client | One enforcement point for secrets and approval; needs the app running | **Chosen** |
| B. CLI opens the database itself | Works without the app, but needs the Keychain key and re-implements the secret rules: a second way to the data | Rejected |
| C. URL scheme or AppleScript as main path | Easy to build, but no usable reply to a terminal script and awkward to test | Rejected as main path |
| D. App Intents for Shortcuts | Native actions, but the bundle is assembled by `scripts/bundle-app.sh` and metadata extraction without Xcode is unproven | Follow-up ticket |

## Design

### Components

```text
clipknot (CLI) --JSON line--> Unix socket --> ScriptServer (in the app)
                                                 |-- InterfaceGate (setting on/off)
                                                 |-- CommandHandler -> SearchService, ContentStore,
                                                                       CustomFilterLibrary, pasteboard writer
```

- **Command layer in `ClipKnotCore`**: pure request/response types and a `CommandHandler` that works against the existing services. This is where tests live; it needs no socket.
- **`ScriptServer` in the app target**: listens on a Unix domain socket, one JSON request per connection, one JSON reply, then closes. The socket sits in the Application Support folder of ClipKnot with mode `0600`, in a directory with mode `0700`.
- **`clipknot` CLI**: a new executable target. `bundle-app.sh` copies it into the bundle (`Contents/Helpers/clipknot`). It parses arguments, validates them, sends the request and prints the reply. Exit codes: `0` ok, `1` error, `2` usage, `3` interface off or app not running.
- **Settings switch** "Skript-Schnittstelle" in the Settings area, default off. While off, the server does not listen and the socket file is removed. Switching on creates the socket; quitting the app removes it.

### Commands

| Command | Effect | Notes |
|---|---|---|
| `search <query> [--kind K] [--limit N]` | Prints matching entries: id, kind, date, a text preview | Default limit 20, maximum 100. Secret entries are listed with their placeholder only |
| `get <id> [--filter NAME]` | Prints the full text of one entry, optionally run through a saved filter | Secret entries and images are refused |
| `add [--stdin \| <text>]` | Adds an entry as if it had been copied | Goes through the normal capture rules: secret detection, ignore rules, duplicate detection. A secret is parked and the reply says "not stored as text" without echoing it |
| `copy <id> [--filter NAME]` | Puts the entry, optionally filtered, on the system clipboard | The user pastes it with Command-V. No Accessibility permission needed. The clipboard watcher ignores this write so it creates no new entry. Secrets are refused |
| `filters` | Lists the names of saved filters | Lets scripts discover filter names |

Output is plain text by default and `--json` gives machine-readable output. Input text is limited to 1 MB; ids must be positive integers; filter names are matched exactly against saved filters.

### Secret handling

A parked secret is a row in the history whose text is only a placeholder label; the secret itself lives in the Keychain and the database never sees it (`SecretParker`). The command handler therefore needs no fingerprint lookup: it identifies secret rows by their kind, `search` returns them with the placeholder only, and `get` and `copy` refuse them with the error code `secret`. The handler has no access to the vault, so the secret cannot leave through this interface by construction. `add` runs the text through the same capture pipeline as the clipboard watcher, so a secret is parked instead of stored.

### Errors

Error replies carry a code and a fixed message ("interface off", "not found", "secret", "invalid argument", "too large"). They never include the query, the text or a filter body.

### Failure and edge cases

- App not running or interface off: the CLI exits `3` with a short message; no content.
- A stale socket file from a crash is replaced at start.
- A second connection while one is being served waits; each request has a 5 s timeout.

## Decided by the owner

- Approach A (app as server, CLI as thin client).
- App Intents become a follow-up ticket.

## Calls made without the owner

- Authorization is the Settings switch only; the socket is restricted to the macOS user by file mode. A same-user process that can reach the socket while the switch is on can read non-secret history. The README states this plainly.
- The command set above is the minimum from the ticket plus `filters`.
- The CLI lives in the app bundle at `Contents/Helpers/clipknot`, not in `Contents/MacOS`, where `clipknot` and `ClipKnot` would be the same file name on a case-insensitive volume; a shell alias or symlink instructions go into the README.
- The German setting label follows the existing Settings texts.
- `add` does not touch the system pasteboard. It returns the id of the new entry, or the id of the existing entry when duplicate detection matches (the reply says which), or "not stored as text" for a secret.
- `search --kind` accepts the kinds the store already knows; an unknown kind is an `invalid argument` error. Images appear in `search` with a short description and are refused by `get`.
- The CLI target depends only on Foundation, not on `ClipKnotCore`. `bundle-app.sh` builds and copies it like the app binary and signs it with the same identity.
- The app is not sandboxed, so the socket lives in the normal Application Support folder. The socket path must stay under the 104-byte limit of Unix sockets; the builder checks this and shortens it (for example by binding relative to the directory) if needed.
- Requests are served one at a time; which actor runs the handler follows the services it calls.

## Left to the builder

- Wire format details (field names), as long as it is one JSON request and one JSON reply.
- Socket path name and the exact test seams.
- Concrete German texts for the Settings switch and help.
