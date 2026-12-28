# Contributing to Eko

Thank you for your interest in Eko.

## Reporting a problem

Open an [issue](../../issues) with:

- your macOS version and Mac model,
- what you did, what you expected, what happened,
- the log: in Eko, menu bar › Log › Copy.

## Proposing code

Pull requests are welcome. Before you start on a large change, open an issue so we can agree on the approach.

By submitting a pull request, you agree that your contribution is licensed under the GNU General Public License v3.0, like the rest of Eko, and you grant emmgr, the author of Eko, the right to also distribute your contribution under other license terms. This keeps the project able to offer other editions in the future. If you do not agree, please say so in the pull request before it is merged.

## Code style

- Swift and SwiftUI, Swift 5 language mode with the main actor as default isolation.
- Comments are written in French, with the measurement that justifies each constant.
- Every user-facing text exists in English and French (`L("English", "Français")`).
- Run the app from Xcode in Debug: the bench (`BANC` lines in the log) must stay all green.
