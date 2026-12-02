# App Intents without an Xcode project: findings

Question: can the App Intents metadata, without which the Shortcuts app shows no actions of an
app, be generated for a bundle that SwiftPM and `scripts/bundle-app.sh` build?

Answer: yes, when full Xcode is installed. There is no Xcode project, and builds with only the
Command Line Tools keep working, without actions.

## Setup

| | |
|---|---|
| macOS | 27.2.1 (26B131) |
| Xcode | 27.2 (27B52) |
| Swift | 6.4.2 |
| Architecture | arm64 |

## Findings

1. **The compiler gathers the constant values.** The processor reads a `.swiftconstvalues` file
   of the module that holds the intents.
   - The default build system of this toolchain (`swiftbuild`) writes it for every release build
     by itself: `.build/out/Intermediates.noindex/…/ClipKnot-primary.swiftconstvalues`.
   - The native build system, the default of older toolchains, writes it when the frontend gets
     `-const-gather-protocols-file` together with `-emit-const-values`:
     `.build/<triple>/release/ClipKnot.build/ClipKnot.swiftconstvalues`. The protocols are listed
     in [`Resources/appintents-const-protocols.json`](../Resources/appintents-const-protocols.json).
2. **The processor runs on its own.** `xcrun appintentsmetadataprocessor` takes the source list,
   the constant values, the SDK, the toolchain, the Xcode build number and the target triple, and
   writes `Metadata.appintents`. It goes into `Contents/Resources` before signing.
3. **It ships with Xcode only.** The Command Line Tools have neither the processor nor
   `xcodebuild`.
4. **It succeeds when it finds nothing.** The script therefore checks that
   `extract.actionsdata` lists each action.
5. **The content is stable, the bytes are not.** Two runs on the same input list the same actions
   and parameters; the order of some JSON lists differs.

## What the build does

| Build | Without Xcode |
|---|---|
| `scripts/bundle-app.sh` | Prints a notice and builds a bundle without actions |
| `scripts/release.sh` | Fails |
| CI on a GitHub-hosted runner | Fails |
| CI on a self-hosted runner | Prints a notice and passes |

`scripts/sandbox.sh` leaves the metadata out unless `SANDBOX_APP_INTENTS=1` is set.

## Not verified

- A run on the `macos-15` runner of the release workflow, which has an older Xcode and Swift
  compiler. The native build system was only tried with the toolchain above.
- That the Shortcuts app lists and runs the actions of the installed bundle. The
  [manual checklist](manual-e2e-checklist.md#1g-actions-in-the-shortcuts-app) covers it.
