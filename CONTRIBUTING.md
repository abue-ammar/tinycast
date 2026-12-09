# Contributing to Tinycast

Check existing [discussions](https://github.com/abue-ammar/tinycast/discussions),
[issues](https://github.com/abue-ammar/tinycast/issues) and
[pull requests](https://github.com/abue-ammar/tinycast/pulls) first. Only maintainers open issues:
start a discussion, and a maintainer turns it into an issue once it is clear and confirmed.

Read the [Code of Conduct](CODE_OF_CONDUCT.md) too. It covers notifications, spam and AI usage.

> **Don't hurry your code. Make sure it works well and is well designed. Don't worry about timing.**

Aim for about 100 MB of RAM or less with Extensions off. With Extensions on, usage varies by
workload. For 30–40 installed extensions, the rough target is under 350 MB total. Keep memory as
low as possible after the palette closes, ideally back at baseline.

## Non-negotiables

- **No leaks.** Leak-test before you submit. Zero leaks, no retain cycles.
- **Design.** New UI must look like it shipped with the app: spacing, type, radii and motion from the
  existing tokens ([`docs/ui.md`](docs/ui.md)). If you genuinely need a new one, justify it in the PR.
- **No bloat.** Tinycast stays minimal on purpose: quality over quantity. A clean patch still gets
  declined if the feature isn't worth its weight, so start a discussion and settle that before you build.
- **Never break the Non-negotiables** in [`AGENTS.md`](AGENTS.md).

## Setup

- macOS 26+, Xcode 26. Do the one-time signing setup
  ([`docs/signing.md`](docs/signing.md) §1).
- `open Tinycast.xcodeproj` → ⌘R. Debug builds are their own channel (`Tinycast Dev.app`).
- After editing `project.yml`: `xcodegen generate`, commit the result. No SwiftPM.
- Details: [`docs/development.md`](docs/development.md). Architecture:
  [`docs/architecture.md`](docs/architecture.md). Start at [`docs/`](docs/README.md).

## Before submitting

- **Ask before you start.** Open a
  [Vouch Request](https://github.com/abue-ammar/tinycast/discussions/new?category=vouch-request)
  discussion and wait for a maintainer to say yes.
- **A linked issue marked `approved`.** Put `Closes #<number>` in the PR description. Anyone may
  open the PR, not only the issue's author. Docs-only changes (`*.md`, `docs/`, `website/`) need no
  approved issue.
- Complete the [definition of done](docs/testing.md#definition-of-done) for the change. Run the
  tests, lint, purity checks and a clean build locally. Add cases for engine changes.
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

- Run the applicable formatter and `git diff --check` on the final PR diff. Reuse passing validation
  when the code and test inputs match the tested revision. Rerun the checks affected by any changes
  since validation.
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

Read [`AGENTS.md`](AGENTS.md) first: the posture, the Non-negotiables and the naming and comment rules
are all there, and they apply to a human contributor exactly as they do to an agent.
[`docs/standards.md`](docs/standards.md) is the full version: architecture, naming, Swift style,
concurrency and the performance budgets. [`docs/ui.md`](docs/ui.md) before any new view or restyle. Look before "fixing" something that looks
wrong; it may be deliberate.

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
