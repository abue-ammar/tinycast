# Signing

Tinycast has two signing identities:

- **Local builds** sign with a **stable self-signed identity** called `Tinycast Self-Signed`.
  Keeping the _same_ identity on every build is what makes macOS remember the Accessibility
  permission across rebuilds; ad-hoc signing changes every build and macOS forgets the grant. Each
  contributor creates their own, once (§1).
- **Releases** sign with the team's **Developer ID** and are notarized. That identity exists only in
  the release workflow's secrets (§2), so a contributor never needs it.

## 1. Create the `Tinycast Self-Signed` identity (once)

Run these in a terminal. They generate a self-signed code-signing certificate and import it into your
login keychain. Choose a temporary export password when OpenSSL asks, then enter it again in the
macOS import dialog.

```sh
(
  umask 077
  dir=$(mktemp -d) || exit 1
  trap 'rm -f "$dir/key.pem" "$dir/cert.pem" "$dir/tc.p12"; rmdir "$dir"' EXIT
  cd "$dir" || exit 1

  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout key.pem -out cert.pem \
    -subj "/CN=Tinycast Self-Signed" \
    -addext "basicConstraints=critical,CA:false" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" || exit 1

  openssl pkcs12 -export -inkey key.pem -in cert.pem \
    -name "Tinycast Self-Signed" -out tc.p12 || exit 1

  security import tc.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign || exit 1
)
```

Verify it's there:

```sh
security find-identity -p codesigning | grep "Tinycast Self-Signed"
```

Now local builds (Xcode, VS Code F5, `xcodebuild`) sign with it, and you grant Accessibility once.

## 2. The release secrets

The release environment holds the Developer ID certificate and private key, notarization
credentials, the update signing key and the CloudKit management token. Local builds use
the identity from §1.

## iCloud Sync

CloudKit and push are restricted entitlements: macOS refuses to launch a build claiming them unless an
embedded provisioning profile authorizes them. So a build claims them only when it names a profile:

- **By default**, `TINYCAST_ENTITLEMENTS` is `Tinycast/Tinycast.entitlements` and no profile is named.
  A contributor's self-signed build is unchanged, and its iCloud Sync pane says it needs a signed
  build.
- **Releases** pass `Tinycast/TinycastCloud.entitlements` and the channel's Developer ID profile,
  committed in `Config/Profiles/` (a profile holds no secret). `verify-signature.sh` asserts the
  profile, the `iCloud.<bundle id>` container, Production and production push.
- **The Debug build** uses Apple Development and a development profile specified in a gitignored
  `Config/Local.xcconfig`, which every target's Debug configuration includes:

  ```
  CODE_SIGN_IDENTITY = Apple Development
  DEVELOPMENT_TEAM = J656U8XZ93
  TINYCAST_ENTITLEMENTS = Tinycast/TinycastCloud.entitlements
  TINYCAST_PROVISIONING_PROFILE = Tinycast Dev Development
  ```

  Install the profile once with `./Scripts/install-provisioning-profile.sh <file>`. It names this
  Mac's UDID, so another Mac needs registering and the profile remaking. The new identity asks for
  Accessibility again once.

`TinycastCloud.entitlements` repeats the base keys: keep the two files in step. A capability change on
an App ID invalidates its profiles; remake them and replace the files.

## Hardened runtime

**Release only**, on both targets: `ENABLE_HARDENED_RUNTIME: YES`, which notarization requires. Debug
must stay without it: hardened runtime turns on library validation, and Xcode's
`Tinycast (Debug).debug.dylib` is refused at launch because a self-signed identity carries no Team ID for
the loader to match. The flag is not part of the designated requirement, so turning it on costs no
Accessibility grant. Each entitlement in `Tinycast/Tinycast.entitlements` earns its place:

| Entitlement                                         | Without it                                                                                                                                 |
| --------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `com.apple.security.automation.apple-events`        | Every Apple event is refused with `-1743` and no prompt; Get Info and the System Events–driven system actions all die silently             |
| `com.apple.security.device.camera`                  | The camera prompt never appears and access resolves as denied                                                                              |
| `com.apple.security.personal-information.calendars` | `requestFullAccessToEvents()` returns `false` in milliseconds with no dialog, and Tinycast never appears under System Settings › Calendars |

**A usage string is not enough under the hardened runtime.** `tccd` checks the matching entitlement
_before_ it prompts, and without it logs "requires entitlement … but it is missing" and denies on the
spot: no dialog, no error, status still `.notDetermined`. A grant saved before the hardened runtime
arrived keeps working, since `tccd` does not re-check it, which is why this surfaces only on fresh
installs. Adding a protected resource therefore means adding its usage string _and_ its entitlement.

`RESOURCE_ENTITLEMENTS` in `Scripts/verify-signature.sh` maps every protected resource's usage string
to its entitlement, including resources Tinycast does not use. That grants nothing; only
`Tinycast.entitlements` does, and a row whose usage string `Info.plist` doesn't declare is skipped. It
is there so a future feature that adds the usage string but forgets the entitlement fails the release
instead of shipping a prompt that can never appear.

Nothing else is needed: the only `dlopen` is Apple's own IOBluetooth, so library validation is left
on, and shell commands are separate processes it never reaches. Bluetooth has no
hardened-runtime entitlement.

`./Scripts/verify-signature.sh <path-to-.app>` asserts all of this: the runtime flag and a
timestamped Developer ID signature on the app _and_ every helper, an intact nested seal, no
`get-task-allow`, and an entitlement for every usage string `Info.plist` declares. The release job
runs it before submission. A nested binary missing the runtime flag is the most common notarization
rejection, and a usage string missing its entitlement ships a permission that can never be granted.

## Update trust

The updater trusts a downloaded bundle through either of two roots
([features/updates.md](features/updates.md)):

- **The release key.** `Scripts/sign-update.swift` signs every updater zip with
  `UPDATE_SIGNING_KEY`, and refuses unless the built app's `TinycastUpdatePublicKey` is its public
  half, so a release can never ship trusting a key the next one is not signed with. The bundle must
  still carry a Developer ID signature, from any team, so a leaked key alone cannot ship an ad-hoc
  build.
- **The running copy's designated requirement**, read at runtime rather than pinned. For a Developer
  ID build that is the team, so a certificate renewal still matches.

**Never change both in one release.** A new Apple team ships signed by the old key, a new key under
the old team, and the release after that may change the other. `Scripts/check-update-path.sh`
enforces it: before notarizing, it downloads the last release on the channel and fails the run
unless that release trusts the new build's key or the new build satisfies its designated
requirement.

## Developer ID stays in CI

**The Developer ID identity stays a CI-only fact.** It is named in the release workflow's
`SIGNING_IDENTITY` and nowhere else: `Tinycast.xcodeproj` keeps signing with `Tinycast Self-Signed`, so a
contributor builds with the one they created in §1: same name, their own key, never shared.

macOS keys a TCC grant to the app's designated requirement, so a certificate renewal keeps
Accessibility and every other grant, while a new team asks for each one again.

## Quarantine

A release is notarized and its DMG stapled, so Gatekeeper opens a downloaded copy without a warning.
A local `build-dmg.sh` DMG is self-signed and never notarized, so it is for testing on the Mac that
built it, not for sharing.
