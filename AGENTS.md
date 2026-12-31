# Tinycast

Tinycast is a native macOS menu-bar launcher built with SwiftUI and AppKit. It runs as an accessory
with no Dock icon and has no third-party dependencies. It supports macOS 26 and later and requires
Swift 6 with complete strict concurrency checking.

## Working in this checkout

Start with the affected code, its tests and the [feature invariants](docs/README.md#features).
Check the current project, manifests and scripts before using commands from an earlier checkout.
Keep the change focused on the requested behavior.

| When working on                                                        | Read the relevant sections of                 |
| ---------------------------------------------------------------------- | --------------------------------------------- |
| Ownership, processes or [source layout](docs/architecture.md#the-tree) | [Architecture](docs/architecture.md)          |
| Swift APIs, concurrency, naming or comments                            | [Engineering standards](docs/standards.md)    |
| Views, appearance or icons                                             | [UI](docs/ui.md)                              |
| Building, running or generating data                                   | [Development](docs/development.md)            |
| Tests and verification                                                 | [Testing](docs/testing.md#definition-of-done) |
| Packaging or shipping                                                  | [Release](docs/release.md)                    |

Strongly prefer modern Apple APIs, including macOS 27 APIs where they improve the implementation.
Preserve macOS 26 support and check availability against the SDKs used locally and in CI.
Treat deprecated APIs as defects unless a supported system still needs them. Delete obsolete
wrappers and avoid speculative compatibility layers. See [platform choices](docs/standards.md#posture).

## Non-negotiables

- **Ownership.** `AppCore` wires shared services in the main app and Settings. Keep feature state
  with the coordinator, store or session that owns its lifetime. Route feature actions through
  the coordinator. Do not create competing singletons.
- **Processes.** Only Tinycast code runs in a `ProcessRole` with the app's privacy grants, Keychain
  items and preferences. Other processes link only to the main app. A store that Settings writes
  outside `UserDefaults` needs a `SharedDomain` to prevent stale writes from the main app.
  See [Processes](docs/architecture.md#processes).
- **Models.** Keep AppKit, SwiftUI and Cocoa out of feature models, including nested `Model/`
  folders, and pure packages. Inject environment inputs such as the clock and rates. Keep the
  purity check in `.swiftlint.yml` covering these files when moving them.
- **Concurrency.** Prefer existing isolation. Keep short UI work synchronous on `@MainActor` and
  preserve callback ordering. Introduce a dedicated actor only when concurrent access to mutable
  state requires independent isolation. Move expensive or blocking work off the main actor.
  Give tasks an owner and handle cancellation and teardown. After suspension, recheck cancellation,
  operation identity and destination where they can change.
  See [Concurrency and lifetime](docs/standards.md#concurrency-and-lifetime).
- **Settings.** Decide separately whether each preference belongs in
  [backups](docs/features/backup.md#invariants) and [settings.json](docs/features/settings-file.md#adding-a-setting).
  Neither may grant a capability. Only mirrored preferences get a `SettingsFileKey` and a binding
  in `SettingsFileSchema`. Keep content and machine-specific state out of the settings file.
- **Networking.** Use a private `.ephemeral` session with `urlCache = nil`. Never use
  `URLSession.shared`. Add storage, retries or refresh logic only when the feature needs them.
- **Launcher.** Use `AppEntry.Kind` for sections and visibility categories. Never infer them from
  an entry ID. `SettingsTab.ownedCommands` determines which pane lists a command.
- **Appearance.** Use `Theme.swift` for design tokens. Preserve existing dark values unless the task
  changes Dark. Do not edit `DesignSystem/Scrolling/EdgeDissolve.swift` or `ThinScrollbar.swift`.
- **Dialogs.** Use `DialogController` for questions and `HUDPresenter` for reports. Settings panes
  use SwiftUI's `confirmationDialog` or `alert` as sheets. Never use `NSAlert` or system popovers.
- **Data.** Key persisted state by `Bundle.main.bundleIdentifier` to keep the Debug build separate
  from the release build. Preserve user data across upgrades. Add migrations when necessary.
  Follow each feature's compatibility and recovery requirements. Track temporary migrations
  and their removal in [migrations.md](docs/migrations.md).
- **Generated files.** Regenerate `*.generated.swift` and `Resources/EmojiKeywords/` with the
  [owning scripts](docs/development.md#generated-data). Never edit them by hand.

## Conventions

- Choose [names](docs/standards.md#naming) that describe each responsibility.
- Prefer [one-line comments](docs/standards.md#comments) under 100 characters. Explain non-obvious
  constraints or invariants. Use multiple lines only when a public contract or safety requirement
  needs more explanation.
- Use the owning target's `Localizable.xcstrings` and one literal per sentence. Use `bundle: .module`
  in packages. After batching user-facing string changes, run `./Scripts/sync-strings.sh` once and
  translate all eight languages. See [Localization](docs/development.md#localization).
- Use `IconTile` in Settings, the main launcher list and widgets. Dedicated feature lists use
  `ResultRowSymbol`. Follow the [icon pack](docs/ui.md#icon-pack) for symbols and tints.
- Xcode owns signing and packaging. Keep `Tinycast.xcodeproj` and `Package.swift` in sync for
  targets, resources and dependencies. Both discover Swift files in their target folders.
- Use Swift Testing with isolated fixtures. Keep unit tests away from shared defaults, the general
  pasteboard and real app paths. [UI automation](docs/testing.md#end-to-end-ui-tests) runs separately.

## Before you finish

Follow the [definition of done](docs/testing.md#definition-of-done) for the changed files. App,
package, test and build input changes require the full suite and `./Scripts/lint.sh` on the final
inputs. The test action builds Debug. Check for new warnings. Keep `build/DerivedData` for normal
builds and reuse results only when the relevant inputs match.

Check documentation and tooling changes directly. Update any docs made inaccurate by the change.
