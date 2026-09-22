# WordsFunny for HarmonyOS

English | [简体中文](README.md)

A native, offline-first HarmonyOS implementation of `remix-words-funny`. Built for
**HarmonyOS NEXT (API 26, Stage model, ArkTS)**: the corpus ships inside the app, so it works
with no network; **this release has no account or cloud sync**, and study data never leaves the device.

![platform](https://img.shields.io/badge/platform-HarmonyOS%20NEXT%20(API%2026)-blue)
![lang](https://img.shields.io/badge/ArkTS-Stage%20Model-orange)
![license](https://img.shields.io/badge/license-MIT-green)

> **Upstream licensing was verified and differs from the usual claim.** This project's code is MIT,
> but `RealKai42/qwerty-learner` is actually **GPL-3.0** (not MIT), the dictionary data actually comes
> from `kajweb/dict` (**no license**), and `SteveSuv/remix-words-funny` only declares MIT in its
> `package.json` with no LICENSE file in the repository. See
> [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) (Chinese).
> **This repository does not contain the dictionary data** — neither the database nor the crawl
> intermediates are committed.

## ⚠️ First run after cloning

The repository does **not** include `wordsfunny.db.zip` (it is large and generated), so a build
straight from a clone fails at launch because the corpus is missing. Run the corpus pipeline once:

```sh
node tools/dataset/dataset.mjs catalog       # book list (80 books)
node tools/dataset/dataset.mjs words         # per-book word lists
node tools/dataset/dataset.mjs details       # per-word details (slowest, resumable)
node tools/dataset/dataset.mjs covers        # covers
node tools/dataset/dataset.mjs sqlite && node tools/dataset/dataset.mjs pack
```

Use `--books <slug,...>` to fetch only some books. A full crawl takes hours at the measured
throughput; see [Corpus generation](#corpus-generation) and
[`tools/dataset/README.md`](tools/dataset/README.md).

## ✨ Features

- **Books**: 58 bundled books (80 minus 22 shuffled editions that duplicate an ordered one).
  The home tab is **「我的词书」(My books)** and shows only what you have starred (★) — unstarring
  removes it. A separate **词书库 (Book store)** page browses the whole corpus by type
  (primary / junior / senior / CET-4 / CET-6 / postgraduate / TEM-4 / TEM-8 / overseas / business)
  and stars books into the shelf, showing per-book mastery progress. A **fresh install** starts with
  CET-4 / CET-6 / postgraduate books pre-starred so the first screen is not empty; it seeds once only,
  never on upgrade, and never re-seeds after you curate your own shelf
- **Word lists**: All / Mastered / Not mastered views, 20 per page with load-on-scroll
- **Word detail**: US/UK phonetics, pronunciation, mnemonics, definitions, phrases, example
  sentences, synonyms, cognates, and a mastered toggle
- **Search**: across the whole corpus (same contains-match semantics as upstream, 300 ms debounce)
- **Pronunciation**: system **offline TTS** first, works with no network; optional online
  human-voice audio (off by default, locally cached)
- **Legal pages**: built-in privacy policy and terms of service (Settings → Legal)
- **Not in this release**: sign-in and cloud sync. The relevant code (`AccountService` /
  `SyncService` / `CredentialStore` / `app-schema.json`) is kept but **not wired up**, and the legal
  documents were rewritten to describe local-only data
- **Immersive materials**: `uiMaterial.ImmersiveMaterial` plus HDS (`@kit.UIDesignKit`)
  `HdsNavigation` / `HdsTabs` floating tabs, immersive full screen and avoid-area adaptation, with
  graceful degradation by system material policy and device capability

## 🏗 Architecture

```
Index (boot: import corpus -> ready)
 └ MainShell  HdsNavigation + HdsTabs (Books / Search / Profile / Settings)
    ├ BooksView My books ──push──▶ BookStorePage book store (browse by type + star)
    │                    └──────▶ WordsPage ──push──▶ WordDetailPage
    ├ SearchView ─push──▶ WordDetailPage
    ├ ProfileView   local study data (no account)
    └ SettingsView   appearance / online audio / corpus / about / legal ──push──▶ DocPage

repository (Book / Word / Progress)   service (Audio / Preferences / ·Account / ·Sync)
        └ DatabaseManager (bundled SQLite import + RdbStore)   └ ·CredentialStore (Asset Store)

`·` marks modules kept in the tree but not wired up in this release
```

### How the corpus reaches the device

1. `tools/dataset` builds `wordsfunny.db` from the public API, packages it as
   `rawfile/wordsfunny/db/wordsfunny.db.zip`, and writes `meta.json` (`dataVersion`, row counts,
   byte sizes, sha256). Shuffled editions are skipped via `SKIP_PATTERNS` (same words and cover as
   their ordered counterpart), so the catalog lists 80 books while 58 are built; `build-report.json`
   reports those as `duplicateBooks` rather than as missing.
2. On first launch (or when `dataVersion` changes), `DatabaseManager` checks free space, copies the
   zip out of the HAP in chunks, and `zlib.decompressFile` extracts it into
   `<databaseDir>/rdb/wordsfunny/`.
3. `StoreConfig.customDir = 'wordsfunny'` makes `relationalStore` **open that prepared database
   directly**, and `meta.words` verifies the row count to catch the "opened an empty database"
   silent failure.
   ⚠️ `customDir` actually resolves to `<databaseDir>/rdb/<customDir>/`, while the SDK only says
   "relative to the database directory". The extraction path must include that `rdb` level,
   otherwise the store **creates a fresh empty database next to it without any error** — reproduced
   and fixed on both the emulator (HarmonyOS 7.0.0.23) and a real device (PLR-AL00 / 7.0.0.107).
4. At runtime the app creates its local tables (`StarBook`, `WordProgress`, `PendingOp`) with
   idempotent DDL.
5. A re-import also deletes the store's `-wal`/`-shm`/`-dwr`/`-compare` sidecars; if opening still
   fails (for example a half-written database left by an older version), `init` **rebuilds once**
   and retries instead of parking the app on `14800011 database corrupted` until the user clears
   app data. Reproduced and fixed on a real device (PLR-AL00 / 7.0.0.107).

### Multi-account isolation (not enabled)

Every local row carries an `ownerKey`, hard-coded to `local` in this release. The column exists so a
later release can add accounts without a data migration: signed out means `local`, signed in means
the Huawei account `unionID`, and the two never see each other.

### Cloud sync (not enabled)

`service/SyncService.ets` is kept but called from nowhere; the `PendingOp` queue only accumulates
locally. The intended design, for a later release:

- every local write also enqueues a `PendingOp` (same entity + key merges)
- sync = push local rows + push delete tombstones → pull remote → merge by `updatedAt`, last write wins
- deletes use `deleted` tombstones so one device cannot resurrect what another removed
- with no network everything still works; the queue waits for the next sync

## 🔨 Build

```sh
DEVECO_JAVA=/Applications/DevEco-Studio.app/Contents/jbr/Contents/Home
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk \
JAVA_HOME="$DEVECO_JAVA" PATH="$DEVECO_JAVA/bin:$PATH" \
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  assembleHap --mode module -p product=default --no-daemon
# output: entry/build/default/outputs/default/*.hap
```

Install and launch (requires a connected device or emulator):

```sh
# emulators accept an unsigned HAP; a real device needs entry-default-signed.hap
hdc install -r entry/build/default/outputs/default/entry-default-signed.hap
hdc shell aa start -a EntryAbility -b com.learnenglish.wordsfunny
```

> **Signing and artifacts**: `build-profile.json5` is committed with empty `signingConfigs`, so the
> build produces `entry-default-unsigned.hap` (emulator-only; a real device rejects it with
> `9568320 no signature file`). For a device build, set up automatic signing in DevEco Studio
> (`File → Project Structure → Signing Configs`) and then move that machine-specific block out of
> the repository:
>
> ```sh
> node tools/sign/signing.mjs apply   # inject the local snapshot, then hvigorw produces entry-default-signed.hap
> node tools/sign/signing.mjs save    # before committing: snapshot to the untracked signing.local.json5 and blank the tracked file
> node tools/sign/signing.mjs status  # show whether the tree is APPLIED or CLEAN
> ```
>
> hvigor has no local-override mechanism for that block, so the real configuration can only live in
> the untracked `signing.local.json5` (absolute paths plus device-bound passwords).

## 📚 Corpus generation

See [`tools/dataset/README.md`](tools/dataset/README.md). Every stage is resumable:

```sh
node tools/dataset/dataset.mjs details --order size
node tools/dataset/dataset.mjs sqlite && node tools/dataset/dataset.mjs pack
```

**Packaging and acceptance is one command** (`sqlite` → `pack` → `schema-check` → `assembleHap` →
artifact checks):

```sh
node tools/dataset/accept.mjs                 # full chain; --no-build skips the HAP build
node tools/dataset/accept.mjs --require-all   # final gate: fails if any book is unfetched (exit 1)
node tools/dataset/accept.mjs --keep-going    # run every step even after a failure, then summarise
```

It does not just run the chain, it **verifies the artifacts**: book/word/detail-row counts in
`meta.json` vs `build-report.json`, whether the unfetched list equals "catalog books that are neither
built nor deliberately skipped shuffled editions", the database byte size and SHA-256, whether the
database inside the zip is byte-identical to the one on disk, and whether the HAP really embeds the
new corpus (`meta.json` byte-for-byte, database zip by SHA-256, `app-schema.json` present).
The DevEco path comes from `$DEVECO_HOME` (default `/Applications/DevEco-Studio.app/Contents`); use
`--no-build` without DevEco.

> **Measured throughput**: 152,542 words in the full catalog, 5 RPCs per word. In the 2026-09-22 run
> starting 12:15 the rate swung between **1.5 and 4.4 words/second** depending on server latency
> (almost no 429s in the log, so it was not client-side throttling). Same day: 1.54 w/s for
> 14:01–14:03, 3.04 average for 14:05–14:26, back to 4.33 for 14:26–14:29. So an ETA for the
> remainder can only be a range — about 8 hours at 4.3 w/s, about 11 at 3.0, longer in a slow window.
> Estimate the rate by counting lines directly: `cat tools/dataset/work/details/*.jsonl | wc -l`.
> `status`'s `details done` **only counts books whose `.jsonl.done` has been written** and excludes
> the book in progress, so it does not move until a book finishes and cannot be used as an ETA.

To fetch only some books use `--books`. Current progress: the catalog holds 80 books / 152,542 words
and **58 books / 52,187 words are built**. 15 books / 87,928 words remain unfetched, but only
**11 of them / 64,299 words are real content** — the other 4 are shuffled editions that
`SKIP_PATTERNS` would discard anyway. The remainder is dominated by GRE / TOEFL / SAT / Level8,
which together account for roughly 57k words; skipping them leaves under 10k:

```sh
# add just the small, commonly used ones
node tools/dataset/dataset.mjs details --books CET4_2,KaoYan_2,Level4_2,TOEFL_3
# see what is still missing
node tools/dataset/dataset.mjs status
```

## 🚀 Configuration required before release

### 1. Signing and bundle name
`com.learnenglish.wordsfunny` is a placeholder. Replace it with your own domain and register a
matching app in AppGallery Connect.

### 2. Huawei Account (Account Kit) — not enabled in this release
This release has no sign-in entry point, so no Client ID, scope or signing fingerprint is needed
(the `client_id` placeholder in `entry/src/main/module.json5` is never read; it is kept for a later
release). The checklist for re-enabling it:

- the AGC app needs the **signing certificate SHA-256 fingerprint**, otherwise it fails with `1001500001`
- `client_id` in `entry/src/main/module.json5` must be replaced with the real AGC Client ID
- request the Huawei account `profile` scope (for nickname and avatar)
- the sign-in entry already uses the official `LoginWithHuaweiIDButton`, and Account Kit owns the
  agreement dialog (`setAgreementStatus(NOT_ACCEPTED)`). That component only returns
  `unionID/openID/authorizationCode/idToken`, so nickname and avatar are fetched afterwards by
  `AccountService.enrichProfile()`; if the user declines or the call fails it falls back to
  "Huawei account user" without breaking sign-in or sync
- **needs device confirmation**: fetching the profile triggers one extra system authorization page,
  whose feel on a real device still has to be judged

### 3. Cloud sync (AGC Cloud Foundation) — not enabled in this release
This release uploads nothing, so no cloud database is needed. The checklist for enabling it:

- enable the AGC **cloud database** and create object types `WordProgressEntity` and
  `StarBookEntity` (fields in `service/SyncService.ets`)
- `entry/src/main/resources/rawfile/app-schema.json` is a **hand-written draft in AGC export
  format**, there to pin down fields, primary keys and permissions; before shipping it must be
  replaced with the file of the same name exported from the AGC console, or it will not match the
  cloud-side version
- **security TODO**: filtering sync queries by `unionId` happens on the client, and the AGC
  permission model cannot express "read and write only rows with my own unionId". The draft already
  withholds `World` read access, but `Authenticated` can still read other users' records. Before
  release this should be isolated per data creator, or mediated by a cloud function
- `AuthProvider.getAccessToken` must return a credential AGC accepts; the current implementation
  returns the Huawei ID `idToken` saved at sign-in. If AGC requires something else it has to go
  through a cloud function

### 4. Privacy policy and terms pages
Done: the text lives in `common/Documents.ets`, the page is `pages/DocPage.ets` (a NavDestination),
and the entry is Settings → Legal. The text was rewritten for "no account, no cloud sync, data only
on this device" and verified rendering on both emulator and device.

- **to fill in**: `DEVELOPER_CONTACT` at the top of `Documents.ets` is still placeholder text and
  must be replaced with a real contact before release, matching the privacy policy filed on AGC
- the text is a generic template and has not been reviewed by a lawyer

## ⚠️ Known limitations

- **No account or cloud sync in this release**, so the credential path in `AccountService` /
  `SyncService` / `AuthProvider` has not been exercised on a real device; the code is kept, and
  re-enabling it requires restoring the account sections of the privacy policy so the text matches
  the actual behaviour
- no comments or likes (upstream builds those on a server of its own)
- no study calendar
- **offline pronunciation does not work on a real device (PLR-AL00 / HarmonyOS 7.0.0.107)**:
  CoreSpeechKit reports `1002300005 HyVoiceSynthesizer: Invalid relative path`, likely missing
  device-side offline voice resources. The UI degrades gracefully (a toast suggesting online audio),
  and online audio did work on the device
- the legal pages are a generic template, unreviewed by a lawyer; the developer contact is still placeholder text
- the immersive one-take transition and foldable form-factor adaptation are not covered yet, and the
  material degradation strategy has not been objectively verified

## 🙏 Acknowledgements

- Product shape and dictionary data come from
  [`SteveSuv/remix-words-funny`](https://github.com/SteveSuv/remix-words-funny), whose
  `package.json` declares MIT (no LICENSE file in the repository)
- The dictionary data traces back to
  [`RealKai42/qwerty-learner`](https://github.com/RealKai42/qwerty-learner) (**code is GPL-3.0**)
  and [`kajweb/dict`](https://github.com/kajweb/dict) (**no license**); this project **does not copy
  any code from qwerty-learner**
- The full licensing chain is documented in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) (Chinese)

## 📄 License

The original code in this repository is [MIT](LICENSE).

**MIT does not cover the dictionary data or the cover images** — their licensing depends on upstream,
see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
