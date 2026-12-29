# Castiron

[![Release APK](https://github.com/ngbcoder/castiron/actions/workflows/release.yml/badge.svg)](https://github.com/ngbcoder/castiron/actions/workflows/release.yml)

An offline-first Android kitchen app — recipe box, meal planning, multi-zone
pantry tracking, and shared grocery lists — inspired by Paprika Recipe
Manager 4, without subscriptions, ads, or tracking. Built with Flutter and
Material 3 Expressive, designed to stay fast on modest phones.

- Full product/technical spec: [design.md](design.md)
- Roadmap and live progress: [Todo.md](Todo.md)

## Status

Early development. In place so far:

- Android-first Flutter shell (Android 14+ / API 34 target)
- Drift (SQLite) schema, database class, and DAOs with soft-delete tombstones
  and stream queries (`lib/data/`)
- Material 3 Expressive design artifacts: [palette.html](palette.html)
  (color/typography/shape/motion spec sheet) and [mainscreen.html](mainscreen.html)
  (Recipe Box mockup), plus launcher icons generated from the supplied
  artwork in [logos/](logos/)
- A real Paprika export kept as a parser test fixture
  (`test/fixtures/paprika/`)
- CI verification and a signed-release workflow (below)

Next up is the M3 Expressive theme layer in Flutter, then the app shell and
Recipe Box. [Todo.md](Todo.md) is the source of truth for what is done,
in progress, and planned.

## Install via Obtainium

Releases are published as signed APKs on GitHub Releases, which is exactly
what [Obtainium](https://github.com/ImranR98/Obtainium) tracks:

1. Install Obtainium (from F-Droid or its GitHub releases).
2. In Obtainium, add a new app and choose the **GitHub** source.
3. Enter this repository URL: `https://github.com/ngbcoder/Castiron`
4. Save. Obtainium will offer updates from tagged releases (`v*`).

Notes:

- Manual workflow runs publish to a rolling `latest` **pre-release**;
  enable "include pre-releases" in Obtainium only if you want those builds.
- You can also download the APK directly from this repo's Releases page and
  sideload it. The upload keystore never changes once set, so updates install
  cleanly over previous versions.

## Build from source

Prerequisites: Flutter 3.50.2 (Dart 3.14.2) and the Android SDK.

```sh
flutter pub get
dart format .
flutter analyze
flutter test
flutter run          # debug build on a connected device/emulator
```

`flutter build apk --release` also works locally; without keystore
environment variables it falls back to debug signing, so the APK is for
testing only, not distribution. See "Releasing" for signed builds.

## Releasing (maintainers)

Pushing a `v*` tag (or running the workflow manually from the Actions tab)
builds signed per-ABI release APKs (`flutter build apk --split-per-abi`) and
attaches them to a GitHub Release
via [.github/workflows/release.yml](.github/workflows/release.yml).

### One-time setup

1. Create an upload keystore and keep it (plus its passwords) backed up
   somewhere safe offline — losing it means existing installs can never be
   updated with a new signing key:

   ```sh
keytool -genkey -v -keystore castiron-release.jks -storetype JKS \
      -keyalg RSA -keysize 2048 -validity 10000 -alias castiron
   base64 -w 0 castiron-release.jks > castiron-release.jks.b64   # Linux
   # macOS: base64 -i castiron-release.jks -o castiron-release.jks.b64
   ```

2. Add these repository secrets (Settings → Secrets and variables → Actions):

   | Secret | Value |
   |---|---|
   | `PLATED_KEYSTORE_BASE64` | Contents of `castiron-release.jks.b64` |
   | `PLATED_KEYSTORE_PASSWORD` | Keystore password |
   | `PLATED_KEY_ALIAS` | Key alias (e.g. `castiron`) |
   | `PLATED_KEY_PASSWORD` | Key password |

   Keystore files are git-ignored (`*.jks`, `*.keystore`); never commit one.

### Cutting a release

1. Bump `version:` in `pubspec.yaml` (e.g. `0.2.0+2`) and commit.
2. Tag and push: `git tag v0.2.0 && git push origin v0.2.0`
3. The workflow verifies, tests, builds the signed APK, and publishes the
   GitHub Release with per-ABI APKs attached (e.g. `castiron-v0.2.0-arm64-v8a.apk`,
   `castiron-v0.2.0-armeabi-v7a.apk`, `castiron-v0.2.0-x86_64.apk`).

For a local signed build, set `PLATED_KEYSTORE_FILE`,
`PLATED_KEYSTORE_PASSWORD`, `PLATED_KEY_ALIAS`, and `PLATED_KEY_PASSWORD`
in your shell environment, then run `flutter build apk --release`.
Setting only some of them fails fast with an explanatory error.

## Architecture

Offline-first by design (see [design.md](design.md) for the full blueprint):

- **Local first:** Drift/SQLite on-device; recipes, pantry, grocery, and
  meal plans work fully offline with instant, reactive reads.
- **Sync (planned):** delta sync via a Vercel serverless API backed by
  Upstash Redis, household-scoped keys, JWT auth, last-write-wins.
- **State:** Riverpod. Business logic lives in plain Dart classes under
  `lib/` so it can be unit tested without Flutter bindings.
- **Design:** Material 3 Expressive — culinary palette (Warm Tomato, Sage
  Herb, Saffron Gold, Warm Cream, Cast-Iron Charcoal), Fraunces display type
  with Plus Jakarta Sans body text, generous radii, spring motion, and
  large touch targets for wet-finger kitchen use.
- **Performance:** the app must run well on low-end phones; see Milestone 6
  in [Todo.md](Todo.md) (lazy lists, `const` widgets, lazy providers,
  bounded image caches, wake lock only during active Cook Mode).

## Project layout

```
lib/main.dart             App entrypoint (MaterialApp root + home page)
lib/data/                 Drift tables, DAOs, AppDatabase (+ generated code)
assets/fonts/             Bundled Fraunces / Plus Jakarta Sans variable fonts
logos/                    User-supplied brand artwork (source for icons)
store/                    Play Store assets (icon-512.png, feature-graphic.png)
test/widget_test.dart     Smoke test
test/fixtures/paprika/    Sample .paprikarecipes export for parser tests
palette.html              M3 Expressive spec sheet (static)
mainscreen.html           Recipe Box main-screen mockup (static)
design.md                 Product & technical design document
Todo.md                   Milestone tracker (kept up to date)
.github/workflows/        CI verification + signed release builds
```

## Toolchain notes

- Target Flutter 3.50.2 / Dart 3.14.2; SDK constraint stays
  `>=3.14.0 <4.0.0` unless deliberately raised.
- Android Gradle/Kotlin versions are owned by the Flutter toolchain —
  don't bump AGP, KGP, or the Gradle wrapper outside a Flutter upgrade.
- `pubspec.lock` is committed, so builds are reproducible.
- On Flutter master, `package:flutter/material.dart` is deprecated in
  favour of `material_ui`; a targeted ignore in `lib/main.dart` keeps
  `flutter analyze` clean on both master and the 3.50.2 target.

## License

MIT — see [LICENSE](LICENSE).
