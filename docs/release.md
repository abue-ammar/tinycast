# Release

How a build reaches a user. The local development loop is in [development.md](development.md);
the signing identity itself is in [signing.md](signing.md).

## Packaging a DMG locally

```sh
./Scripts/build-dmg.sh            # -> build/Tinycast-<version>.dmg (version from the app bundle)
./Scripts/build-dmg.sh 0.5.7      # -> build/Tinycast-0.5.7.dmg
```

It builds a Release `Tinycast.app` signed with `Tinycast Self-Signed` and packs it with
`Scripts/make-dmg.sh`, which CI uses too. Official per-channel releases are built by CI, below.

The DMG opens with the app on the left and the Applications folder on the right. Finder draws
both icons and their labels. The light gradient keeps the labels legible. The install instruction
and chevrons are part of the background, with the app name taken from the bundle filename.

`make-dmg.sh` mounts a writable image, and `Scripts/dmg-layout.swift` draws the background and writes
the volume's `.DS_Store` directly. This works on a headless runner without scripting Finder. The
background bookmark refers to the image's own volume, so the layout must run on the mounted image.

## Signing & Gatekeeper

CI releases are signed with the team's Developer ID, notarized and stapled, so a downloaded DMG
opens without a Gatekeeper warning. Local builds, `build-dmg.sh` included, keep signing with
`Tinycast Self-Signed` and are never notarized. Full details in [signing.md](signing.md).

## How the in-app updater consumes a release

Both channels publish three assets from one Apple silicon build. People and Homebrew install
`Tinycast-<version>.dmg`. The updater downloads `Tinycast-<version>.zip` and checks its signature
in `Tinycast-<version>.zip.sig`. The workflow uses `ditto -c -k --keepParent --sequesterRsrc` to
preserve the app’s code signature.

The updater checks three things before offering a release.

- **The zip name matches the version.** For example, `v0.3.0-beta.2` needs `Tinycast-0.3.0-beta.2.zip`.
- **The tag parses as `vMAJOR.MINOR.PATCH` or `vMAJOR.MINOR.PATCH-beta.N`,** and agrees with the
  `prerelease` flag. A tag of any other shape is treated as mis-published and skipped.
- **It is not a draft.**

**Every cask declares `auto_updates true`.** That is Homebrew's flag for an app that manages its own
version, and it is what keeps `brew update && brew upgrade` from fighting an app that updated itself:
brew never reports Tinycast outdated, never re-downloads it, and never rolls a self-updated copy back.
Removing that line would reintroduce exactly those three problems. See
[features/updates.md](features/updates.md).

## Pull request review

There is no CI workflow and no automated reviewer, so the whole bar in
[testing.md](testing.md#definition-of-done) is run locally before a PR is opened.

## Releasing

Open **Actions** → [**Release Tinycast**](../.github/workflows/release.yml) → **Run workflow**
on `main`.

1. Enter a version such as `0.24.0`. Leave off the `v` and any beta suffix.
2. Choose `beta` (default) for Tinycast Beta or `stable` for Tinycast. A new beta run adds
   `-beta.N` using the Actions run number. A retry keeps that number. Stable uses the version
   as entered and also updates [tinycast.dev](https://tinycast.dev/).
3. Choose a [runner](#choosing-a-runner) and select **Run workflow**.

Each channel has its own bundle ID, so both apps can run alongside `Tinycast (Debug).app`.

The workflow selects a released Xcode 27 on the chosen Mac. It checks
the remote for an existing tag or release before signing and rechecks the tag before publication.
It publishes the DMG, ZIP and signature under `v<full-version>` at the original commit and
announces the release on Discord. Beta is marked as a prerelease. If packaging succeeds but
publication fails, download the signed files from the run's **Artifacts** section.

The workflow verifies that the app, `ClipboardTextHelper`, `FileIndexHelper` and `Tinycast Dictation`
each contain only arm64 code and target macOS 26.0. The app’s `LSMinimumSystemVersion` must
also be `26.0`.

The job runs in the `release` environment, which holds the signing and notary secrets and deploys
from `main` only ([signing.md](signing.md#2-the-release-secrets)). After `verify-signature.sh`,
`Scripts/package-release.sh` packs and signs the DMG, submits it once with `notarytool --wait`, and
staples the ticket to the DMG and to the app before zipping it, so the updater's zip is stapled too.
Any status but `Accepted` prints Apple's log and stops the run before anything is published.
`Scripts/sign-update.swift` then signs the zip, and fails the run if the built app trusts a different
update key. `Scripts/check-update-path.sh` runs just before notarizing, and fails the run unless the
last release on the channel would install this build ([signing.md](signing.md#update-trust)).

Before building, the job installs the channel's profile from `Config/Profiles/` and runs
`Scripts/check-cloudkit-schema.sh`, which stops the run unless the channel's container has every
field of `Config/CloudKit/schema.ckdb` in Production. A Developer ID build reaches only Production,
where a missing field fails every save. `cktool` can't write Production, so a schema change ships in
two steps before the release: `./Scripts/deploy-cloudkit-schema.sh iCloud.<bundle id>` imports it
into Development, then **Deploy Schema Changes** in the CloudKit Console takes it to Production
([icloud-sync.md](features/icloud-sync.md#cloudkit)).

Channel builds set `TINYCAST_PRODUCT_NAME` and `TINYCAST_BUNDLE_IDENTIFIER`. Only the app target uses
the channel name. A global `PRODUCT_NAME` override makes both Swift packages emit the same object file.
The Dictation helper derives its own identifier with a `.dictation` suffix. Signature verification
checks that its bundle and signing identifiers agree and remain distinct from the main app.

### Choosing a runner

**GitHub** (default) uses `xcode-27`. **Groundbox** uses its [6-vCPU Mac](https://groundbox.dev/docs/ci/macos)
on macOS 27. Connect the repository to Groundbox before selecting it. The chosen provider runs
the [signing and notarization steps](signing.md#2-the-release-secrets) and uses Linux for the website.

For **Self-hosted**, run `./runner.sh start` in `~/Dev/tinycast-runner`, then dispatch
**Release Tinycast** or **Publish tinycast.dev** on reviewed `main`. Your Mac runs the signing or
deployment steps with their credentials. Keep Terminal open through any stable website rebuild.
Press **Ctrl+C** when idle to stop.

To switch providers, start a new run. Re-running an existing job keeps its original choice.
Check for a published release or tag before starting another release.

### Website and GitLab

- [**Publish tinycast.dev**](../.github/workflows/website.yml) builds the site and deploys it to
  Cloudflare. A stable release starts this workflow with the same runner choice. To publish only
  the website or retry a deployment, run it directly on `main`.
- [**Sync main to GitLab**](../.github/workflows/gitlab-mirror.yml) copies each push to `main`
  to the GitLab mirror. Run it manually on `main` to retry a failed sync.

### Release notes

`Scripts/release-notes.sh` composes the release body, and CI runs it just before `gh release create`.
It is safe to run by hand against any tag; it only reads:

```sh
CHANNEL=beta TAG=v0.9.13-beta.61 ./Scripts/release-notes.sh /tmp/body.md /tmp/discord.md
```

The changelog itself comes from GitHub's own release-notes API, which lists every merged PR with its
author and number, so contributors are credited without anyone maintaining a `CHANGELOG.md`, and
without Conventional Commits. **Nothing is ever committed to this repo**: the tag is created
server-side by `gh release create`, and no release, bot or version-bump commit exists.

Two details the script exists for:

- **The previous tag is picked per channel.** Beta and stable tags interleave on `main` (the same
  commit can carry both), so "the previous release" is only ever right within one channel. A stable
  release therefore spans every beta since the last stable.
- **The body is split by `<!-- tinycast:install -->`.** Everything above it is the changelog;
  everything below is the install text, which only a download page needs. The website's changelog
  cuts at that marker in `website/src/lib/changelog.ts`. Full PR URLs are shortened to `#304`, which
  still autolinks on the web.

The Discord announcement carries the same changelog, truncated to fit Discord's component limit, and
pings `@everyone`.

### Homebrew casks

`tinycast` and `tinycast@beta` are in [homebrew/cask](https://github.com/Homebrew/homebrew-cask),
where Homebrew's autobump bot bumps each one after a release.
