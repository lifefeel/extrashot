# Extra Shot

macOS menu bar app (Swift/AppKit, no Xcode project). Build with `scripts/build.sh`, package with `scripts/create-dmg.sh`, regenerate the app icon with `scripts/make-icon.sh`.

## Language

Extra Shot is public, so everything in the repository is English first:

- README.md is the main page; README_ko.md is the Korean companion and must say the same thing.
- Commit messages, code comments and release notes are in English.
- **Issues and pull requests**: title and body in English, then the **full** Korean translation (not a summary) folded under a one-line summary at the end:

  ```markdown
  <English body>

  <details>
  <summary>한국어</summary>

  <full Korean translation of the body>
  </details>
  ```

  Comments follow the same pattern. When someone else writes in another language, reply in English and in their language.

## Workflow

Issue → branch `feat/<slug>-#N` (or `fix/`, `docs/`) → commits ending in `Refs #N` → PR with `Closes #N` → merge the PR. No direct commits to `main`.
