# Offline corpus pipeline

Builds the offline word corpus that ships inside the app as `rawfile` assets.
It reads the public wordsfunny.com oRPC API and writes a pre-built SQLite
database plus book covers.

Everything runs on plain Node (no npm dependencies): global `fetch`,
`node:sqlite`, `node:zlib`, `node:crypto`. Packaging uses the system `zip` CLI.

## Why a pre-built SQLite file

The corpus is ~150k words and ~3M detail rows. Shipping a pre-built database and
opening it in place is far cheaper than importing rows on the device, and it
keeps first launch to a single decompress step.

## Commands

```sh
node tools/dataset/dataset.mjs catalog                 # 80 books / 152,542 words
node tools/dataset/dataset.mjs words   --order size    # per-book word lists
node tools/dataset/dataset.mjs details --order size    # per-word detail tables
node tools/dataset/dataset.mjs covers                  # 80 .webp covers
node tools/dataset/dataset.mjs sqlite                  # build work/wordsfunny.db
node tools/dataset/dataset.mjs pack                    # zip into rawfile + meta.json
node tools/dataset/dataset.mjs verify                  # compare DB against the live API
node tools/dataset/dataset.mjs status                  # progress summary

node tools/dataset/schema-check.mjs                    # exercise the app's exact SQL

node tools/dataset/accept.mjs                          # ONE COMMAND: sqlite -> pack -> schema-check -> HAP -> verify
```

`accept.mjs` is the phase-B gate: it runs the whole chain and then checks the
artifacts instead of trusting them — `meta.json` against `build-report.json`, the
database hash on disk, the database inside `wordsfunny.db.zip`, and the corpus
actually embedded in the built HAP (`meta.json` byte-for-byte, the DB zip by
SHA-256, plus `app-schema.json`). It verifies **the signed package**
(`entry-default-signed.hap`) whenever a `signingConfigs` block exists and runs
`hap-sign-tool verify-app` on it — that tool still exits 0 when it rejects a
package, so the check matches its output text. Without signing it reports the
unsigned package as emulator-only, since real devices reject it with error
`9568320`. Exit code is 1 when any step or check fails.

```sh
node tools/dataset/accept.mjs --no-build      # corpus + packaging + schema only
node tools/dataset/accept.mjs --keep-going    # finish every step, then report all failures
node tools/dataset/accept.mjs --require-all   # final gate: every book fetched AND the artifact signed
```

DevEco Studio is looked up at `$DEVECO_HOME` (default
`/Applications/DevEco-Studio.app/Contents`); `$DEVECO_JAVA` / `$DEVECO_SDK_HOME` /
`$HVIGORW` override the individual pieces. Without DevEco, use `--no-build`, which
still produces and verifies the corpus and the rawfile assets.

`schema-check.mjs` replays the SQL that `entry/src/main/ets/repository/*.ets`
issues (list tabs, search, detail lookups, progress joins, app-owned local DDL,
indexes) against a built database. It is the closest verification available
without a device.

`--order size` processes the smallest books first, so an interrupted run still
leaves a usable corpus.

## Resuming

Every stage is resumable and idempotent:

- `words` skips a book once `<slug>.jsonl.done` exists; a partial file is refetched.
- `details` keeps an append-only `<slug>.jsonl` and skips the word slugs already
  present. A word that failed is simply left out, so the next run retries exactly
  the failures and the `.done` marker is withheld until the book is clean.
- `sqlite` only includes books whose details are complete, and reports which were
  skipped. It also leaves out 乱序版 books up front (`SKIP_PATTERNS = [/luan/]`): they
  carry the same words and cover as their ordered counterpart, so shipping both would
  roughly double the install size for no extra vocabulary. Those are reported separately
  as `duplicateBooks`, not as "not fetched".

To continue an interrupted crawl:

```sh
node tools/dataset/dataset.mjs details --order size
```

## Throughput

Per word, five detail procedures are called
(`getWordTranslations`, `getWordPhrases`, `getWordSentences`,
`getWordSynonyms`, `getWordCognates`). That is roughly 762k requests for the full
corpus.

The public API throttles to about **22 requests/second per client** — measured by
raising client concurrency from 20 to 70 without a throughput change — so a full
corpus export takes **roughly 9–10 hours**. Concurrency above ~40 buys nothing;
raise `WF_RPS` only if you are exporting from your own deployment.

Tuning knobs:

| Env var | Default | Meaning |
|---|---|---|
| `WF_BASE` | `https://wordsfunny.com` | API base URL (point it at your own deployment to go faster) |
| `WF_RPS` | 25 | global request rate limit |
| `WF_CONCURRENCY` | 8 | in-flight requests |
| `WF_WORD_CONCURRENCY` | 4 | words processed in parallel |

## Faster alternative: run your own backend

The upstream README links an official database dump. Importing that into a local
Postgres instance and pointing `WF_BASE` at your own deployment removes the
throttle entirely. The pipeline's output format is identical either way.

## Outputs

```
tools/dataset/work/                              # intermediates (gitignored)
  catalog.json
  words/<slug>.jsonl[.done]
  details/<slug>.jsonl[.done]
  wordsfunny.db
  build-report.json

entry/src/main/resources/rawfile/wordsfunny/     # shipped
  covers/<slug>.webp
  db/wordsfunny.db.zip                           # single entry: wordsfunny.db
  meta.json                                      # dataVersion, counts, sizes, sha256
```

`meta.json` is the contract with the app: `dataVersion` drives re-import, and
`words`/`dbBytes` are used to validate the import.

## Content schema

Content tables are read-only at runtime; the app creates its own local tables
separately.

| Table | Columns |
|---|---|
| `Book` | `id, slug, name, coverUrl, coverLocal, wordsCount` |
| `Word` | `id, bookSlug, slug, word, usPronounce, ukPronounce, remember` |
| `Translation` | `wordSlug, pos, transCn, transEn` |
| `Phrase` | `wordSlug, content, transCn` |
| `Sentence` | `wordSlug, content, transCn` |
| `Synonym` | `wordSlug, pos, content, transCn` |
| `Cognate` | `wordSlug, pos, content, transCn` |

## Licensing

The corpus is derived from `SteveSuv/remix-words-funny` (MIT), whose data
originates from `RealKai42/qwerty-learner` (MIT). The app credits both in its
About section.
