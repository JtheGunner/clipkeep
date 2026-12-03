# Contributing to ClipKnot

Thanks for your interest! Issues and pull requests are welcome.

## Reporting issues

Open an issue and include:

- your macOS version and how ClipKnot was installed,
- what you did, what you expected and what happened,
- steps to reproduce, if you have them.

Never paste real clipboard contents, tokens or passwords into an issue.

## Proposing changes

1. Fork the repository and branch off `main` (`feat/…`, `fix/…`, `docs/…`).
2. Keep each pull request focused on one change and add or update a test for any behaviour change.
3. Write commit messages as `<type>: <description>` with a type of `feat`, `fix`, `refactor`, `docs`, `test`, `chore`, `perf`, `ci` or `build`.
4. Update `README.md` and `CHANGELOG.md` when you change user-visible behaviour.
5. Open a pull request against `main` and describe what you changed and how you tested it.

## Local development

Requirements: macOS 14 or newer and the Xcode Command Line Tools. Full Xcode is only needed for the actions of the Shortcuts app (a bundle built without it has none), and therefore for `./scripts/release.sh`.

```bash
swift build                 # debug build
./scripts/test.sh           # run the test suite
./scripts/lint.sh           # check formatting (--fix rewrites files)
./scripts/bundle-app.sh     # assemble build/ClipKnot.app (ad-hoc signed)
```

Run the tests and the linter before opening a pull request. Changes to search ranking should also be checked with `./scripts/eval.sh`; see [`eval/README.md`](eval/README.md).

## Header bar

Every area (Snippets, Clipboard, Notes, Templates, Pasteboards, filter editor) builds its header
bar with `AreaToolbar` in `Sources/ClipKnotUI/AreaToolbar.swift`: actions first, then filters, then
the search field. The help button is passed as `help:` and sits after the actions, as the last
button of the action group, so the primary action ("Add") is always the first button. Do not add
toolbar items outside `AreaToolbar`. Pickers take `.areaToolbarPicker()` for a common width.

The gap between the groups is a system spacer on macOS 26 when built with Swift 6.2 or newer. On
macOS 14 and 15, and in builds with an older toolchain (the release runner), it is replaced by
padding of the same size. The look is close to, but not identical with, macOS 26.

The toolbar cannot be covered by unit tests. Check it by hand after changing it, in a wide window
(about 1200 pt) and a narrow one (about 700 pt), with the toolbar set to "Icon Only" and to "Icon
and Text" (right-click the toolbar, "Customize Toolbar..."):

| Area | Wide window | Narrow window |
| --- | --- | --- |
| Snippets | "Add" is the first button and the help button follows it; language and topic pickers have the same width; gaps between buttons, pickers and search are equal | Groups that no longer fit move into the overflow menu (`>>`); every control stays reachable there |
| Clipboard | View switch, entity filter and (if enabled) pasteboard filter have equal gaps; the pickers share one width; search follows | Same: overflow menu holds the hidden groups, nothing is cut off |
| Notes | "New note" is the first button, the help button the last in the same Finder-style capsule | Same: overflow menu, nothing is cut off |

With "Icon Only" the buttons show only their symbol and a tooltip; with "Icon and Text" each shows
its title under or next to the symbol, like the buttons in a Finder window.

## CI runners

Jobs run on local self-hosted runners for pull requests from this repository (Linux jobs on the
Linux runner, macOS jobs on the macOS runners). Pull requests from forks and jobs that use secrets,
such as the release, run on GitHub-hosted runners. The macOS build and test job additionally runs on
`macos-15` for pull requests from this repository, with the compiler that `main` is built with. Add
new jobs the same way. See [`docs/ci-runner.md`](docs/ci-runner.md) for the runners and the
`runs-on` expressions.

## Code and language conventions

- Code, comments, identifiers, commit messages and documentation are written in English.
- Only user-facing text in the app (menus, dialogs, notifications) may be German or English.
- ClipKnot makes no network connections; changes must not add any.
