# Development

The local loop: set up, build, run, regenerate. Shipping a build is [release.md](release.md);
verifying a change is [testing.md](testing.md).

## Requirements

- An Apple silicon Mac running macOS 26 or later.
- Xcode 27 with Swift 6.4 or later. All three package manifests require Swift tools 6.4.
- SwiftLint for linting (`brew install swiftlint`).
- Node, for the generators and the local stub servers some test suites start. It is the only
  scripting runtime here; building the app still needs none of it.

## First-time setup

Create the `Tinycast Self-Signed` code-signing identity once. Builds sign with it, which is what keeps
macOS from forgetting the Accessibility grant on every rebuild. Follow **[signing.md](signing.md) §1**,
a few `openssl`/`security` commands.

Working on iCloud Sync needs the team's Apple Development signing instead; see
[signing.md](signing.md#icloud-sync). Without it everything else builds and runs as before.

That is the whole required setup. Editor configuration is personal and the repo does not prescribe it;
the section below is a note for anyone who wants it, not a step.

## Build & run

```sh
open Tinycast.xcodeproj    # then ⌘R
```

Or from the command line:

```sh
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData build
```

`xcodebuild` uses whatever `xcode-select` points at; if that's the Command Line Tools rather than
Xcode, prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (the SwiftUI
`@State`/`@FocusState` macros need Xcode's macOS platform).

The native Xcode project owns the app bundle, entitlements, signing and helper embedding.
[Package.swift](../Package.swift) gives SwiftPM the app sources as a library for indexing and tests.
Launch the app through Xcode or VS Code's F5 so it has a bundle identity. Xcode uses the package's
`FileIndexing`, `DictationCore` and `ProcessIO` libraries and the two packages under `Packages/`.
Both Xcode and SwiftPM discover files in their target folders automatically. Add new app sources in
`Tinycast/`, helper code in `Helpers/<target>/` and shared library code in `Sources/<module>/`.

The app target builds and embeds `ClipboardTextHelper` under `Contents/Helpers`, signing it on copy.
Build the app scheme to include it; copying only the main executable omits OCR support. The helper's
executable name stays fixed even when release builds override the app's product name for a channel.

Dictation embeds its Swift/Core ML helper, named `Tinycast Dictation (Debug)` in Debug and
`Tinycast Dictation` in Release, in an accessory `.app` bundle without a bundled icon. Model weights
download on demand; none are app resources.

### The Debug build

Xcode's **Debug** configuration builds `Tinycast (Debug).app`. You can run it alongside
`Tinycast.app`. Each build has its own settings, login item and macOS permissions.

| Setting                | Debug build                            | Release build                      |
| ---------------------- | -------------------------------------- | ---------------------------------- |
| Bundle ID              | `com.abueammar.tinycast.dev`           | `com.abueammar.tinycast`           |
| Deeplink prefix        | `tinycast-dev://`                      | `tinycast://`                      |
| Optional settings file | `~/.config/tinycast-dev/settings.json` | `~/.config/tinycast/settings.json` |

The bundle ID determines where each build stores its data.

- `~/Library/Preferences/<id>.plist` holds settings and hotkey bindings.
- `~/Library/Application Support/<id>/` holds the onboarding marker, quicklinks, clipboard and
  calculator history, launch ranking and frequent emoji. Notes and snippets live here unless
  you choose a different folder.
- `~/Library/Caches/<id>/` holds exchange rates, the update check and staged downloads.

**What earns a place in Caches is refetchable, and nothing else.** Anything the user would notice the
loss of goes in Application Support: `~/Library/Caches` is excluded from Time Machine and the system
reclaims it under disk pressure without saying so.

Consequences worth knowing:

- The Debug build starts with its own onboarding and no hotkeys. Grant Accessibility to
  **Tinycast (Debug)** in System Settings. Input Monitoring permissions are separate too.
  Keep the build path and signing identity consistent across rebuilds.
- Don't bind the same global hotkey in both; whichever registered first wins.
- The Hyper Key's Caps Lock remap lives on the keyboards, which are **shared, not per-bundle**:
  enable Hyper in one build at a time so their keyboard owners do not compete. An identical mapping
  already installed by another build is left unowned.

### Developer mode for extensions

In the Debug build of Tinycast, open **Settings › Extension Store**, select the **Settings** tab
and turn on **Enable Extensions**.
Select **Developer Mode** in the sidebar and turn on **Run bundles from the developer folder**.
Developer Mode skips signature checks, so only link bundles you trust.

The Hello example comes with the full `tinycast-extensions` repository. Run these commands
once from the root of the clone.

```sh
folder="$HOME/Library/Application Support/com.abueammar.tinycast.dev/DeveloperExtensions"
swift run tinycast build hello && swift run tinycast pack hello &&
  mkdir -p "$folder" &&
  ln -s "$PWD/extensions/hello/.build/hello.tcext" "$folder/"
```

After linking or repacking Hello, reopen the launcher in **Tinycast (Debug)** to refresh the
command list. Search for **Greet**. Once it appears, you can also run it from Terminal.

```sh
open -g "tinycast-dev://extension-command/hello/greet"
```

The URL scheme belongs to the [app build](#the-debug-build). Developer Mode controls local
bundle loading.

Select a command and press **⌘E** to configure it. You can also select **Hello** under
**Extension Store › Installed** in Settings to see all its commands and preferences.
After editing the extension, rerun the build and pack commands.
Repacking replaces the bundle at the same path, so the link keeps working.

With Developer Mode on, pick a local extension under **Live Logs**. The pane shows the active
command's most recent 16 KiB of standard error, including `print` output from TinycastKit.
The log clears when the run ends or you turn Developer Mode off.

### Debugging Settings

Settings runs as a second instance of the app, started with `--role=settings` and linked to the main app
over its stdin and stdout, so it cannot be launched on its own. Open Settings, then attach Xcode's
debugger to that process (Debug › Attach to Process, the `Tinycast (Debug)` entry whose arguments name the
role). See [architecture.md](architecture.md#the-settings-process).

## Editor

Open the repository root in VS Code with the [Swift extension](https://marketplace.visualstudio.com/items?itemName=swiftlang.swift-vscode).
Choose Xcode under **Swift: Select Toolchain** if the extension is using Command Line Tools.
SourceKit-LSP reads the root manifest and indexes the workspace in the background. The first
index takes a few minutes. Saving a new Swift file in a target folder is enough to include it.

**F5** builds the signed Debug app with Xcode and starts the debugger. **⌘⇧B** builds and
relaunches the same app. Indexing and test discovery work before either command.

If you used the old setup, move the generated `buildServer.json` and `.compile` out of the root
and run **Developer: Reload Window** once. An old build server can take precedence over SwiftPM.

### Tests in the editor

Open **Testing** in the activity bar. **Run All Tests** runs the app and both packages together.
Expand **TinycastTests → Clipboard → Search** to run just the clipboard search tests.

To run a [desktop test](testing.md#end-to-end-ui-tests), expand **TinycastEndToEndTests →
DesktopTests** and choose a feature or a single test. Xcode’s `TinycastEndToEnd` scheme runs the
selection. Each palette flow runs in compact and expanded mode. Run All skips UI automation so
it won’t take focus.

## Linting

```sh
./Scripts/lint.sh          # lint the whole project
./Scripts/lint.sh --fix    # auto-correct the mechanical subset first
```

[SwiftLint](https://github.com/realm/SwiftLint) checks the Swift sources. `.swiftlint.yml` at
the repo root excludes the generated files and the two off-limits files in `DesignSystem/Scrolling/`.
The comment policy in [standards.md](standards.md#comments) is deliberately not among its rules.

`lint.sh` also runs `check-localizations.js`, which fails on a string missing from any language, a
missing plural form, a stale entry, or a translation whose format specifiers differ from the source.

## Localization

After batching UI source text changes, run `./Scripts/sync-strings.sh` once. It shares the signed
Debug build directory with tests. Without a signing identity, use `./Scripts/sync-strings.sh --unsigned`
to build in `build/strings`.

The script builds, updates the app and calculator catalogs separately and checks translations. If the check
reports missing or stale entries, translate or remove them and run `./Scripts/lint.sh`. It checks
the catalogs without rebuilding. Run the [test suite](testing.md#the-test-suite) with `xcodebuild test`
after catalog changes so the host picks up the updated resources.
See [standards.md](standards.md#localization) for the localization rules.

To see a language without changing the setting, launch the Debug build with
`-AppleLanguages '(de)'`; add `-NSDoubleLocalizedStrings YES` to find labels that truncate.

## Formatting

```sh
./Scripts/format.sh            # format Swift sources, tests and package manifests in place
./Scripts/format.sh --check    # report what would change, write nothing (exit 1 if any)
```

The script uses the Xcode toolchain's `swift-format` and the repo's `.swift-format`. It skips
generated Swift files, SwiftPM build directories and the two protected scrolling primitives,
`EdgeDissolve.swift` and `ThinScrollbar.swift`. Review the diff after formatting because the tool
can also rewrite code.

Two SwiftLint settings matter when reviewing a formatting change.

- `empty_count` is **disabled**. `LauncherRankingRecord.count` tracks hits, so replacing
  `count > 0` with `!isEmpty` would fail to compile.
- `force_try` is an error. `force_cast` warns by default. Accessibility bridges use
  `swiftlint:disable:next` only where a Core Foundation type ID check guards the cast.

Errors block, warnings do not. No CI runs this script, so run it locally before you open a
PR.

## Generated data

Use the checked-in files for normal builds. To update generated data, run the relevant script
and commit the result. Never edit generated files by hand.

### Emoji, currencies and countries

These scripts download their source data, so run them online.

```sh
node Scripts/gen-emoji.js            # -> Tinycast/Features/Emoji/Model/EmojiData.generated.swift
                                     #    + Tinycast/Resources/EmojiKeywords/<language>.txt
node Scripts/gen-currencies.js       # -> Packages/CalculatorEngine/Sources/CalculatorEngine/Currency/CurrencyData.generated.swift
node Scripts/gen-countries.js        # -> Packages/CalculatorEngine/Sources/CalculatorEngine/Dates/CountryZoneData.generated.swift
```

`gen-emoji.js` also writes one CLDR keyword pack per language in its `KEYWORD_LOCALES`; adding a
language is one line there. Pass a directory to keep the downloads between runs:
`node Scripts/gen-emoji.js /tmp/emoji-sources`.

`gen-countries.js` joins IANA's `zone.tab` with CLDR's `en` territory names on the ISO 3166 code. Re-run
it when IANA adds or moves a country's zone; see [calculator.md](features/calculator.md#time-zones).

`gen-currencies.js` joins three sources on the ISO code: the **fiat rate feed**'s own quote list (the
same feed `CurrencyRateStore` fetches rates from, so the table and the rate source cannot drift apart),
**Unicode CLDR**'s `en` currency data, which supplies display names, signs and the singular/plural
noun, and **CLDR's supplemental currency data**, which says which codes are still spent anywhere. That
last one is not optional: the feed carries no retirement metadata and quotes codes their countries
abandoned years ago. Both CLDR files are read from the pinned `cldr-json` checkout rather than the
host's `Intl`, whose output shifts with the local ICU version and would make the file unreproducible.

Only unambiguous data is emitted. Anything two currencies claim (`dollars`, `pounds`, `krona`) is
left out and decided by hand in `CalcCurrency.contested`. The crypto tickers aren't generated at all:
they have no external source of truth, so `CalcCurrency.crypto` is hand-written, and that same list is
the set of symbols the fetch asks for. Re-run the script when a currency is added or retired; nothing
breaks in the meantime, since an unquoted code just reports "no exchange rate".

### Extension protocol and icon renderer

Only sync when updating the protocol or the shared icon renderer. The script copies two
parts of `tinycast-extensions` into the app.

- `Sources/TinycastProtocol/` → `Tinycast/Features/Extensions/Model/Protocol/*.generated.swift`
- `Sources/TinycastCLI/IconTileFace.swift` → `Tinycast/DesignSystem/IconTileFace.generated.swift`

For a published SDK, run `./Scripts/sync-extension-protocol.sh <tag>` with a release tag that
includes every change the app uses. The script clones that tag over SSH. An older tag can
remove fields the app needs, even when the Extension API version is the same.

If the app needs changes that haven't shipped yet, check out the matching SDK revision in
`../tinycast-extensions`. Pass the proposed SDK tag and that folder, as in this example for
`v1.1.0`.

```sh
./Scripts/sync-extension-protocol.sh v1.1.0 ../tinycast-extensions
```

With a local checkout, the tag only labels the generated files. Once the SDK is published,
run the command again with just the tag and verify that the generated files match.
Use a new tag for each SDK release. Published tags are immutable.
