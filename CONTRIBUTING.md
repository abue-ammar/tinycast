# Contributing to Tinycast

Check existing [discussions](https://github.com/abue-ammar/tinycast/discussions),
[issues](https://github.com/abue-ammar/tinycast/issues) and
[pull requests](https://github.com/abue-ammar/tinycast/pulls) first. Only maintainers open issues:
start a discussion, and a maintainer turns it into an issue once it is clear and confirmed.

Read the [Code of Conduct](CODE_OF_CONDUCT.md) too. It covers notifications, spam and AI usage.

> **Don't hurry your code. Make sure it works well and is well designed. Don't worry about timing.**

## Non-negotiables

- **RAM.** Under 100 MB, always. No feature is worth going over.
- **No leaks.** Leak-test before you submit. Zero leaks, no retain cycles, memory back to baseline
  after the palette closes.
- **Design.** New UI must look like it shipped with the app: spacing, type, radii and motion from the
  existing tokens ([`docs/ui.md`](docs/ui.md)). If you genuinely need a new one, justify it in the PR.
- **No bloat.** Tinycast stays minimal on purpose: quality over quantity. A clean patch still gets
  declined if the feature isn't worth its weight, so start a discussion and settle that before you build.
- **Never break the Non-negotiables** in [`AGENTS.md`](AGENTS.md).

## Setup

- An Apple silicon Mac with macOS 26 or later and Xcode 27. Do the one-time signing setup
  ([`docs/signing.md`](docs/signing.md) §1).
- `open Tinycast.xcodeproj` → ⌘R. Xcode runs **Tinycast (Debug)** alongside the release app.
- Open the repository root in VS Code with the Swift extension for automatic indexing and the
  Testing view. Xcode and SwiftPM include files added to the target's folder automatically.
- Details: [`docs/development.md`](docs/development.md). Architecture:
  [`docs/architecture.md`](docs/architecture.md). Start at [`docs/`](docs/README.md).

## Before submitting

- **Ask before you start.** Open a
  [Vouch Request](https://github.com/abue-ammar/tinycast/discussions/new?category=vouch-request)
  discussion and wait for a maintainer to say yes.
- **A linked issue marked `approved`.** Put `Closes #<number>` in the PR description. Anyone may
  open the PR, not only the issue's author. Docs-only changes (`*.md`, `docs/`, `website/`) need no
  approved issue.
- Complete the [local checks](docs/testing.md#definition-of-done) for your change. The test action
  builds the Debug app. Engine changes come with new cases.
- Leak-tested and memory-measured when the change can hold memory. Numbers in the PR.
- You actually used the app, on your path and the ones next to it.
- Rebased on `main`, squashed into logical commits.
- Anything in [`docs/`](docs/) your change makes wrong is fixed.
- **Read your own diff top to bottom before you open the PR.** Most review comments are things the
  author would have caught on a second pass.
- **AI usage is disclosed in the PR, and you understand every line.** See
  [AI usage](CODE_OF_CONDUCT.md#ai-usage).
- You agree to the
  [Contributor License and Feedback Agreement](CONTRIBUTOR_LICENSE_AND_FEEDBACK_AGREEMENT.md).
  Opening a PR is your acceptance.

## Pull requests

- Run `git diff --check` against the PR base. Reuse passing checks whose inputs still match.
  Rerun the checks affected by any edits or rebase.
- Fill in the [PR template](.github/PULL_REQUEST_TEMPLATE.md): every section, or say why it doesn't
  apply.
- **Visual change → side-by-side before/after video. Mandatory.** Same window size, same actions.
  An "after"-only clip doesn't count; stills don't substitute.
- Non-visual → say what you tested.
- Include the memory numbers, idle and peak, or say why the change does not need them.
- Flag anything surprising, and any tradeoff you made on purpose.
- **One change per PR.** An unrelated change goes in its own PR. The one exception: files that
  `./Scripts/format.sh` changed with no change in behaviour. List them under "Formatting-only
  changes".

## Code style

Start with the [project rules](AGENTS.md#non-negotiables). They apply equally to contributors
and agents. The [engineering standards](docs/standards.md) cover API choices, naming, comments,
Swift style, concurrency and performance budgets. Read the [UI guide](docs/ui.md) before adding
or restyling a view. Check why existing code behaves as it does before changing it.

Two things that are only about contributing, and so are not in those docs:

- Commit messages imperative: `Add per-app hotkey toggle`.
- Behaviour you didn't mean to change, didn't change. Say so explicitly in the PR if it did.

## Spam

No pings, bumps or issue numbers in your fork's commits. The full list is in the
[Code of Conduct](CODE_OF_CONDUCT.md#notifications). **Constant spamming leads to a block.**

## Bugs

macOS version, Tinycast version + channel, steps, expected vs actual. A recording beats a paragraph.

## Security

Not in the issue tracker; see [`SECURITY.md`](SECURITY.md).

## License

[AGPL-3.0](LICENSE). Contributions are licensed under the same terms.
