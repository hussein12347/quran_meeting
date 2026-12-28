# iOS deployment

Two ways to ship this app to Apple:

- **From a Mac** — `bundle exec fastlane ship_ios`, the fastest loop while iterating.
- **From GitHub Actions** — the *06 - Deploy iOS (signed)* workflow, so someone on Windows
  (or anyone without a Mac) can release without touching one. GitHub's macOS
  runners are free for public repositories.

Both paths run the same fastlane lanes, so they cannot drift apart.

> **Shipping from Windows?** Read
> **[RELEASING_WITHOUT_A_MAC.md](RELEASING_WITHOUT_A_MAC.md)** instead — it is
> the short version, and everything in it needs only git. This page is the
> reference for whoever maintains the signing setup on the Mac.

---

## App identity

| | |
|---|---|
| Bundle ID | `com.recitequran.app` |
| Apple team | `ZKQ5264RUS` — Abdeljawad Almiladi |
| App Store name | Quran Meeting - اجتماع القرآن |
| Display name | `Quran Meeting` (English), `اجتماع القرآن` (Arabic) |
| Minimum iOS | 15.0 |
| App Store Connect API key | `ZJUS9VF3D6` (shared with the team's other apps) |

> **The bundle ID is the one of Recite Quran (Natlu), which is already on the App
> Store.** As long as it stays, an upload from this repository is not a new app: it
> is the next version of that one, and its listing texts replace that listing. To
> publish Quran Meeting beside it, give it a bundle ID, a listing and a Quran Lab key
> of its own first. The ID is in `Runner.xcodeproj`, `ExportOptionsCI.plist`,
> `fastlane/Fastfile` and the website's `apple-app-site-association`.

The speech model is **not** in the app. The Quran Lab SDK downloads it (about 50 MB)
on the phone, the first time somebody opens the Mushaf and agrees. It only does so
with a key, `QURANLAB_KEY`, which every build needs: in the environment on a Mac, as a
repository secret on GitHub.

---

## One-time setup

Do this once, on a Mac, before the first release.

### 1. Install the toolchain

```bash
brew install ruby cocoapods gh
cd ios
PATH="/opt/homebrew/opt/ruby/bin:$PATH" bundle install
```

fastlane 2.236 needs Ruby 3+, so it must run under the Homebrew Ruby rather than
macOS's built-in 2.6. Every command below assumes that `PATH` prefix.

### 2. Put the API key in place

```bash
mkdir -p ios/secrets
cp /path/to/AuthKey_ZJUS9VF3D6.p8 ios/secrets/
chmod 600 ios/secrets/AuthKey_ZJUS9VF3D6.p8
```

`ios/secrets/` is gitignored. Nothing in it may ever be committed.

### 3. The App Store Connect record

`com.recitequran.app` is registered on the developer portal and has a listing, so
there is nothing to create while the app keeps this ID.

A bundle ID of its own needs a new listing, and that one step cannot be scripted.
fastlane's `produce` action only supports Apple ID + password authentication — it
predates App Store Connect API keys — and Apple's API has no endpoint for creating an
app record at all. So:

1. Sign in to [App Store Connect](https://appstoreconnect.apple.com/apps).
2. **Apps → +  → New App**.
3. Platform **iOS**, the new bundle ID, name **Quran Meeting - اجتماع القرآن**,
   primary language **Arabic**, and the bundle ID as SKU.

`bundle exec fastlane make_app` says the same, and whether the listing exists.

### 4. Signing identity for CI

```bash
bundle exec fastlane make_ci_cert
```

This is the part that is easy to get wrong, so it is worth knowing what it does.

Xcode manages certificates for you, but only in one direction. Apple never holds
your private key — it only ever signs the public half — so there is no way to
fetch the key back down. The key behind the team's original certificate lives in
the login keychain guarded by a per-item ACL, and exporting it always raises a
GUI prompt. Fine once by hand; useless in a script, and impossible for a
collaborator with no Mac.

So this lane does not try to extract that key. It mints a **second**, CI-only
Apple Distribution certificate, generating the private key locally as a file and
sending Apple only the signing request. No keychain prompt, and it can be re-run
whenever the certificate expires.

It then reissues the `ReciteQuran AppStore` profile with **both** certificates
attached — the one on your Mac and the CI one — writing it to `secrets/`.

Two things it is careful about:

- **Apple caps distribution certificates per team.** The lane refuses to run once
  there are two, and reuses whatever is already in `secrets/ci/` instead of
  minting another. Delete that directory to deliberately start over.
- **Your original certificate is never touched.** Adding a certificate does not
  affect an existing one; only revoking does. Every other app on this Apple
  team keeps signing exactly as before. If the CI certificate is ever
  compromised, revoke just that one — nothing else is affected.

The profile is built through the App Store Connect API rather than `sigh`,
because `sigh` only attaches certificates whose private key it can find in the
local keychain — which would silently leave the CI certificate out and make the
runner's signature invalid.

### 5. Give GitHub Actions the secrets

```bash
bundle exec fastlane ci_bundle upload:true
```

Installs all four secrets with `gh`, reading each value on stdin so it never
reaches a command line or a log. No browser needed.

**This needs `admin` on the repository — write access is not enough.** If you get
a 403, ask the repo owner either to grant you Admin (Settings → Collaborators →
change role) or to run the command himself.

Without `upload:true` the lane writes `secrets/ci_secrets.txt` instead, to add by
hand under **Settings → Secrets and variables → Actions**. Delete it afterwards:

```bash
rm secrets/ci_secrets.txt
```

| Secret | What it is |
|---|---|
| `IOS_DIST_CERT_P12` | the CI certificate and its private key |
| `IOS_DIST_CERT_PASSWORD` | randomly generated by `make_ci_cert` |
| `IOS_PROVISIONING_PROFILE` | the App Store profile, both certificates attached |
| `ASC_KEY_P8` | the App Store Connect API key |

A fifth one, `QURANLAB_KEY`, does not come from this lane: add the Quran Lab apps key
by hand.

Worth being aware of: these live in the repository's settings, so anyone with
admin there can sign builds as this Apple team. That is inherent to running
releases from someone else's repository, and it is exactly why the CI
certificate is a separate one — it can be revoked on its own without disturbing
any other project.

---

## Releasing from a Mac

```bash
export PATH="/opt/homebrew/opt/ruby/bin:$PATH"

bundle exec fastlane ios_status    # what is on TestFlight right now
bundle exec fastlane ship_ios      # bump build number, build, upload to TestFlight
bundle exec fastlane internal      # confirm the internal group has it
bundle exec fastlane external      # send it to the external testers
bundle exec fastlane release_ios   # submit to App Store review
```

`ship_ios` refuses to start if the marketing version in `pubspec.yaml` is already
on App Store Connect, because Apple only rejects a duplicate version at the very
end of a submission — after a full archive has been built and uploaded. Bump
`version:` in `pubspec.yaml` for each release; the build number after the `+`
is managed automatically.

---

## Releasing from GitHub (no Mac)

Everything runs on GitHub's macOS runners, which are free for public
repositories. Nothing here needs a Mac, and the tag route needs nothing but git.

### By tag — the CLI route

```bash
git tag ios-testflight-1.0.3
git push origin ios-testflight-1.0.3
```

The tag is `ios-<action>-<version>`:

| Tag | What it does | Needs signing secrets |
|---|---|---|
| `ios-unsigned-1` | Compiles only. A smoke test that the app still builds. | no |
| `ios-testflight-1.0.3` | Builds a signed IPA and uploads it to TestFlight. | yes |
| `ios-internal-1.0.3` | Confirms the last build is with the `internal` group. | API key only |
| `ios-external-1.0.3` | Sends the last build to the `external` group. | API key only |
| `ios-appstore-1.0.3` | Submits the last TestFlight build to App Store review. | API key only |

`ios-beta-*` still works as an alias for `ios-external-*`.

### internal vs external

The two TestFlight groups behave quite differently:

**`internal`** — team members on the App Store Connect account, up to 100. It is
configured to receive every build automatically, so a build is with them the
moment Apple finishes processing it, with no review of any kind. There is
nothing to assign: Apple's API actually rejects a manual assignment to such a
group with *"Cannot add internal group to a build"*. The `internal` action
recognises this and reports which build they already have rather than failing.

**`external`** — anyone you invite, up to 10,000. The first build a group sees
has to clear Apple's beta review, usually about a day. This one is a real
assignment, and testers are emailed when it lands.

When the last part looks like a version number it becomes the marketing version,
overriding `pubspec.yaml` for that run. When it does not — `ios-unsigned-1` —
it is just there to keep the tag unique, and the version comes from `pubspec.yaml`.

Watch it with `gh run watch`, or:

```bash
gh run list --repo hussein12347/quran_meeting --workflow 06_deploy_ios.yml
```

### By button

**Actions → 06 - Deploy iOS (signed) → Run workflow**, then pick the action from
the dropdown and optionally set a marketing version. Same job either way.

A signed build takes roughly 25–40 minutes; most of it is the Xcode archive. The
finished IPA is attached to the run as an artefact for 14 days. On failure, the
gym and fastlane logs are attached instead — that is the first place to look.

### The normal release sequence

```
ios-testflight-X.Y.Z   build and upload; the internal group has it as soon
                       as Apple finishes processing (5-30 min)
        ↓
ios-external-X.Y.Z     hand it to the external testers (Apple beta review,
                       about a day for a group's first build)
        ↓
ios-appstore-X.Y.Z     submit to App Store review
```

Only the first step builds anything. `internal`, `external` and `appstore` act
on the binary already sitting on TestFlight, so they finish in a couple of
minutes.

Before `ios-appstore-*` will do anything, the listing has to be complete — see
**App Store metadata** below. It refuses to submit while placeholders remain.

### Notes

- Runs are serialised by a concurrency group. Two builds at once would race for
  the same TestFlight build number.
- The build number bump happens on the runner and is deliberately **not**
  committed back. The next build number is derived from what TestFlight already
  has, so nothing drifts even though the repo is never written to.
- Signing is switched from automatic to manual on the runner only, because a CI
  machine has no Xcode account to resolve a profile with. Your checkout is
  untouched.

---

## App Store metadata

The listing text lives in `fastlane/metadata/` and is uploaded by the `appstore`
action, in Arabic (the primary language) and English.

```
fastlane/metadata/
├── primary_category.txt, secondary_category.txt, copyright.txt
├── ar-SA/ and en-US/
│   ├── name.txt                  max 30 characters
│   ├── subtitle.txt              max 30
│   ├── description.txt           max 4000
│   ├── keywords.txt              max 100 in total, comma separated
│   ├── promotional_text.txt      max 170, editable without a new build
│   ├── release_notes.txt         max 4000, new for every release
│   └── support_url.txt, marketing_url.txt, privacy_url.txt
└── review_information/
    ├── notes.txt                 what the app does and how to test it
    ├── demo_user.txt, demo_password.txt    empty, the app has no accounts
    └── first_name / last_name / phone_number / email_address
```

Keep `description.txt` and `notes.txt` true to the app: a reviewer who finds a camera
or a chat that the notes do not mention rejects the build. The three URLs still point
to the pages of Recite Quran (Natlu).

**`release_ios` refuses to run while a file starts with `TODO`**, and lists the files
still to fill. Placeholder text on a public listing is a worse outcome than a failed
lane, so this is deliberate.

**Screenshots are not managed from here.** Apple requires them, but they are far
easier to curate in App Store Connect than to keep in the repo, so
`release_ios` passes `skip_screenshots`. Add them in App Store Connect before
submitting or the submission is rejected.

---

## Notes on the build

**All plugins are Swift packages.** `quranlab_tajweedformer` has no CocoaPods
integration, so Flutter's Swift Package Manager support must be on (it is by default
since Flutter 3.44; `flutter config --enable-swift-package-manager` turns it on).
CocoaPods still runs, but installs nothing except Flutter itself.

**The Simulator needs Apple silicon.** The speech engine has no x86_64 build, hence
`EXCLUDED_ARCHS` in `ios/Flutter/*.xcconfig`.

**`permission_handler` compiles in only the microphone and the camera.** It takes them
from the usage descriptions in `Info.plist`, or from `PERMISSION_MICROPHONE` and
`PERMISSION_CAMERA` in the environment, which the workflow sets. After a change there,
clear DerivedData once.

**Meetings go on in the background** through the `audio` background mode. A camera
pauses there.

**Export compliance has to be decided by the account holder.**
`ITSAppUsesNonExemptEncryption` is `false` in `Info.plist`, from the time when the app
did no encryption of its own. Now it does: meetings are WebRTC (DTLS-SRTP), and their
signaling is sealed with secp256k1 and AES-GCM. All of it is standard, published
encryption, but whether that is exempt is a legal answer to
[Apple's questions](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations),
also given in `release_ios` (`export_compliance_uses_encryption`).

**A privacy manifest ships in the app.** `ios/Runner/PrivacyInfo.xcprivacy` declares no
tracking and no data collection, and gives Apple's required reasons for the two API
categories the app touches (`UserDefaults` for settings, file timestamps for the Mushaf
pages it unpacks from its own bundle).

---

## Troubleshooting

**A newly added workflow does not appear on the Actions tab.** This happened
to `06_deploy_ios.yml` when it was first pushed, and it is a chicken-and-egg
problem rather than a bug in the file: GitHub would not index it, and
`workflow_dispatch` needs an index entry to be dispatchable — so it could not be
started manually, which is what would have indexed it. A deliberately trivial
probe workflow pushed alongside it was not indexed either, which ruled out the
file's contents. Workflows the repository owner adds are indexed immediately, so
it appears to affect files pushed by a collaborator.

Triggering it once by tag broke the deadlock, and it registered straight away.
If you ever add another workflow and it does not show up, give it a trigger you
can fire without the index — a tag push — and run it once.

**`No IPA in build/ios/ipa/`** — the archive succeeded but the export failed,
almost always signing. Locally, open `ios/Runner.xcworkspace` in Xcode and check
the Signing & Capabilities tab. On CI, check that all four secrets are present
and that the provisioning profile has not expired (they last a year).

**`CocoaPods is installed but broken`** during a fastlane build. `flutter build`
shells out to `pod install`, and that subprocess needs opposite handling in the
two places this runs, which `flutter_sh` in the Fastfile takes care of:

- *On a Mac*, fastlane runs under the Homebrew Ruby, whose gem variables leak
  into the subprocess and confuse the system `pod`. Stripping the bundler and
  gem variables is the fix. If you are calling `flutter build` by hand and hit
  this, run it from a plain shell rather than under `bundle exec`.
- *On CI*, `bundle exec` points `GEM_HOME` at the vendored bundle and puts its
  binstubs on `PATH`, so `pod` resolves to the CocoaPods gem in the `Gemfile` —
  which is why it is a dependency there. Scrubbing the environment on a runner
  breaks the thing that makes it work, so `flutter_sh` leaves CI alone.

**Apple rejects the build number** — something else uploaded the same number.
`bundle exec fastlane ios_status` shows what TestFlight has; the next `ship_ios`
picks up from there automatically.

**`The version number has been previously used`** — bump `version:` in
`pubspec.yaml`. `ship_ios` checks this up front, but the `appstore` CI action
submits an already-uploaded binary and cannot.
