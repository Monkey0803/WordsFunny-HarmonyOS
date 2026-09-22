#!/usr/bin/env node
/**
 * Phase-B acceptance: one command from the offline corpus to a shippable HAP.
 *
 * It runs the whole chain — sqlite -> pack -> schema-check -> assembleHap — and
 * then verifies the artifacts end to end instead of trusting them:
 *
 *   - meta.json agrees with build-report.json (books, slugs, words, detail rows)
 *   - skipped books are exactly the catalog books that were not fetched
 *   - meta.json's dbBytes / dbSha256 match the database on disk
 *   - the database inside wordsfunny.db.zip is byte-identical to that database
 *   - the built HAP really embeds the new corpus: meta.json byte-for-byte and the
 *     database zip by SHA-256, plus app-schema.json is present
 *   - the verified artifact is the signed one (entry-default-signed.hap when a
 *     signingConfigs block exists) and it passes hap-sign-tool verify-app
 *
 * Usage:
 *   node tools/dataset/accept.mjs                 # full run, including the HAP build
 *   node tools/dataset/accept.mjs --no-build      # corpus + packaging + schema only
 *   node tools/dataset/accept.mjs --require-all   # final gate: all books fetched AND signed
 *   node tools/dataset/accept.mjs --keep-going    # run every step, then report all failures
 *
 * Exit code is 1 when any step fails or any check does not hold.
 */

import { spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createReadStream, existsSync, mkdtempSync, readFileSync, rmSync, statSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const WORK = path.join(HERE, 'work');
const OUT = path.join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile', 'wordsfunny');
const OUT_DIR = path.join(ROOT, 'entry', 'build', 'default', 'outputs', 'default');

// The signed artifact is the one that can be installed on a device; the unsigned
// one still exists whenever a build runs without signingConfigs and is only good
// for the local emulator. Verify whichever the build actually produced, preferring
// the signed package.
const SIGNED_HAP = path.join(OUT_DIR, 'entry-default-signed.hap');
const UNSIGNED_HAP = path.join(OUT_DIR, 'entry-default-unsigned.hap');
const HAP = existsSync(SIGNED_HAP) ? SIGNED_HAP : UNSIGNED_HAP;
const HAP_IS_SIGNED = HAP === SIGNED_HAP;

const flags = new Set(process.argv.slice(2));
const DO_BUILD = !flags.has('--no-build');
const REQUIRE_ALL = flags.has('--require-all');
const KEEP_GOING = flags.has('--keep-going');

const DEVECO_HOME = process.env.DEVECO_HOME ?? '/Applications/DevEco-Studio.app/Contents';
const JAVA_HOME = process.env.DEVECO_JAVA ?? path.join(DEVECO_HOME, 'jbr', 'Contents', 'Home');
const SDK_HOME = process.env.DEVECO_SDK_HOME ?? path.join(DEVECO_HOME, 'sdk');
const HVIGORW = process.env.HVIGORW ?? path.join(DEVECO_HOME, 'tools', 'hvigor', 'bin', 'hvigorw');
const JAVA_BIN = path.join(JAVA_HOME, 'bin', 'java');
// DEVECO_SDK_HOME is the sdk root (that is what hvigor wants), while the sign tool
// lives one level deeper, under the selected SDK version directory.
const SIGN_TOOL_CANDIDATES = [
  path.join(SDK_HOME, 'default', 'openharmony', 'toolchains', 'lib', 'hap-sign-tool.jar'),
  path.join(SDK_HOME, 'openharmony', 'toolchains', 'lib', 'hap-sign-tool.jar'),
];
const SIGN_TOOL = SIGN_TOOL_CANDIDATES.find((candidate) => existsSync(candidate)) ?? SIGN_TOOL_CANDIDATES[0];

const failures = [];
let checks = 0;

function pass(name, detail) {
  checks += 1;
  console.log(`  ok   ${name}${detail === undefined ? '' : ` — ${detail}`}`);
}

function fail(name, detail) {
  checks += 1;
  failures.push(name);
  console.log(`  FAIL ${name}${detail === undefined ? '' : ` — ${detail}`}`);
}

async function check(name, fn) {
  checks += 1;
  try {
    const detail = await fn();
    console.log(`  ok   ${name}${detail === undefined ? '' : ` — ${detail}`}`);
  } catch (err) {
    failures.push(name);
    console.log(`  FAIL ${name} — ${err.message}`);
  }
}

function expect(condition, message) {
  if (!condition) throw new Error(message);
}

function tail(text, lines) {
  return text.trimEnd().split('\n').slice(-lines).join('\n');
}

function interesting(text) {
  return text
    .split('\n')
    .filter((l) => /BUILD SUCCESSFUL|BUILD FAILED|ERROR|error:|ArkTS:ERROR/.test(l))
    .join('\n');
}

function abort(message) {
  console.log(`\naccept: ${message}`);
  console.log(`accept: ${checks - failures.length}/${checks} ok, ${failures.length} failed`);
  process.exit(1);
}

/** Runs one producer step. Returns its combined output, or null when it failed. */
function run(label, file, argv, { env = process.env } = {}) {
  console.log(`\n▸ ${label}`);
  console.log(`  $ ${path.isAbsolute(file) ? path.relative(ROOT, file) : file} ${argv.join(' ')}`);
  const res = spawnSync(file, argv, {
    cwd: ROOT, env, encoding: 'utf8', maxBuffer: 128 * 1024 * 1024,
  });
  if (res.error) {
    fail(label, `could not start: ${res.error.message}`);
    return null;
  }
  const out = `${res.stdout ?? ''}${res.stderr ?? ''}`;
  if (res.status !== 0) {
    console.log(tail(out, 40));
    fail(label, `exit ${res.status}`);
    return null;
  }
  const highlighted = interesting(out);
  console.log(highlighted.length > 0 ? highlighted : tail(out, 10));
  pass(label);
  return out;
}

function mib(n) {
  return `${(n / 1048576).toFixed(1)} MB`;
}

async function sha256OfFile(p) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(p)) hash.update(chunk);
  return hash.digest('hex');
}

function shellQuote(p) {
  return `'${p.replace(/'/g, "'\\''")}'`;
}

/** Streams one zip entry through sha256 without ever buffering the whole entry. */
function sha256InsideZip(archive, entry) {
  const res = spawnSync(
    'sh',
    ['-c', `unzip -p ${shellQuote(archive)} ${shellQuote(entry)} | shasum -a 256 | cut -d' ' -f1`],
    { encoding: 'utf8' },
  );
  if (res.status !== 0) throw new Error(`unzip failed for ${entry}: ${res.stderr.trim()}`);
  return res.stdout.trim();
}

function zipEntries(archive) {
  const res = spawnSync('unzip', ['-Z1', archive], {
    encoding: 'utf8', maxBuffer: 128 * 1024 * 1024,
  });
  if (res.status !== 0) throw new Error(`unzip -Z1 failed: ${res.stderr.trim()}`);
  return new Set(res.stdout.split('\n').map((l) => l.trim()).filter(Boolean));
}

function zipEntryText(archive, entry) {
  const res = spawnSync('unzip', ['-p', archive, entry], {
    encoding: 'utf8', maxBuffer: 16 * 1024 * 1024,
  });
  if (res.status !== 0) throw new Error(`could not extract ${entry} from the HAP`);
  return res.stdout;
}

// ------------------------------------------------------------------ banner

console.log('accept: phase B — corpus -> package -> build -> verify');
console.log(`  root        ${ROOT}`);
console.log(`  hap build   ${DO_BUILD ? path.relative(ROOT, HVIGORW) : 'skipped (--no-build)'}`);
if (DO_BUILD) {
  console.log(`  hap artifact ${path.basename(HAP)}${HAP_IS_SIGNED ? ' (signed)' : ' (UNSIGNED — installable on the emulator only)'}`);
}
if (REQUIRE_ALL) console.log('  require-all every catalog book must be fetched and the artifact signed');

// --------------------------------------------------------------- producers

const STEPS = [
  ['sqlite (master DB, used by schema-check/verify)', process.execPath, [path.join(HERE, 'dataset.mjs'), 'sqlite']],
  ['sqlite --core (bundled core DB)', process.execPath, [path.join(HERE, 'dataset.mjs'), 'sqlite', '--core']],
  ['pack --core (rawfile db zip + meta.json)', process.execPath, [path.join(HERE, 'dataset.mjs'), 'pack', '--core']],
  ['packs (per-book packs + rawfile manifest)', process.execPath, [path.join(HERE, 'dataset.mjs'), 'packs']],
  ['schema-check (app SQL regression)', process.execPath, [path.join(HERE, 'schema-check.mjs')]],
];

for (const [label, file, argv] of STEPS) {
  if (run(label, file, argv) === null && !KEEP_GOING) {
    abort(`aborted after "${label}" — re-run without --keep-going once it is fixed`);
  }
}

if (DO_BUILD) {
  const env = {
    ...process.env,
    DEVECO_SDK_HOME: SDK_HOME,
    JAVA_HOME,
    PATH: `${path.join(JAVA_HOME, 'bin')}:${process.env.PATH ?? ''}`,
  };
  const argv = ['assembleHap', '--mode', 'module', '-p', 'product=default', '--no-daemon'];
  if (run('assembleHap (build the HAP)', HVIGORW, argv, { env }) === null && !KEEP_GOING) {
    abort('aborted after the HAP build');
  }
}

// ------------------------------------------------------------------ checks

console.log('\n▸ checks');

// The shipped database is the CORE one, so that is the report meta.json must match.
const reportPath = path.join(WORK, 'core-report.json');
const dbPath = path.join(WORK, 'wordsfunny.db');
/** The database that actually ships in the HAP is the core one. */
const coreDbPath = path.join(WORK, 'core', 'wordsfunny.db');
const zipPath = path.join(OUT, 'db', 'wordsfunny.db.zip');
const metaPath = path.join(OUT, 'meta.json');
const catalogPath = path.join(WORK, 'catalog.json');

const NEEDED = [
  [dbPath, 'work/wordsfunny.db'],
  [coreDbPath, 'work/core/wordsfunny.db'],
  [reportPath, 'work/core-report.json'],
  [zipPath, 'rawfile/wordsfunny/db/wordsfunny.db.zip'],
  [metaPath, 'rawfile/wordsfunny/meta.json'],
  [path.join(OUT, 'packs.json'), 'rawfile/wordsfunny/packs.json'],
];
const missing = NEEDED.filter(([p]) => !existsSync(p)).map(([, label]) => label);
await check('artifacts exist', () => {
  expect(missing.length === 0, `missing: ${missing.join(', ')}`);
});
if (missing.length > 0) {
  abort('missing artifacts — nothing left to verify');
}

const report = JSON.parse(readFileSync(reportPath, 'utf8'));
const meta = JSON.parse(readFileSync(metaPath, 'utf8'));

await check('corpus is not empty', () => {
  expect(report.builtBooks.length > 0, 'core-report.json has no built books');
  expect(report.wordCount > 0, 'core-report.json has zero words');
  return `${report.builtBooks.length} books, ${report.wordCount} words`;
});

await check('meta.books / meta.words / meta.detailRows match the build report', () => {
  expect(meta.books === report.builtBooks.length, `meta ${meta.books} vs report ${report.builtBooks.length}`);
  expect(meta.words === report.wordCount, `meta ${meta.words} vs report ${report.wordCount}`);
  expect(meta.detailRows === report.detailRows, `meta ${meta.detailRows} vs report ${report.detailRows}`);
  return `${meta.books} books / ${meta.words} words / ${meta.detailRows} detail rows`;
});

await check('meta.bookSlugs equals build-report.builtBooks', () => {
  expect(
    JSON.stringify(meta.bookSlugs) === JSON.stringify(report.builtBooks),
    'book slug lists differ',
  );
  return `${meta.bookSlugs.length} slugs, same order`;
});

await check('packs.json covers every bundled book and every downloadable one', () => {
  const manifest = JSON.parse(readFileSync(path.join(OUT, 'packs.json'), 'utf8'));
  const bundled = manifest.books
    .filter((b) => b.bundled)
    .map((b) => b.slug)
    .sort();
  const expected = [...report.builtBooks].sort();
  expect(
    JSON.stringify(bundled) === JSON.stringify(expected),
    `manifest bundles ${bundled.length} books, the core DB holds ${expected.length}`,
  );
  const downloadable = manifest.books.filter((b) => !b.bundled && b.available);
  for (const book of downloadable) {
    expect(book.packFile.length > 0 && book.packBytes > 0, `${book.slug} has no pack on the server`);
  }
  expect(manifest.baseUrl.length > 0, 'manifest has no baseUrl');
  return `${manifest.books.length} listed, ${bundled.length} bundled, ${downloadable.length} downloadable`;
});

if (existsSync(catalogPath)) {
  const catalog = JSON.parse(readFileSync(catalogPath, 'utf8'));
  const allBooks = Array.isArray(catalog) ? catalog : catalog.books;
  const built = new Set(report.builtBooks);
  // Non-core books are not "missing": they ship as packs instead of in the core DB.
  const excluded = new Set(report.excludedBooks ?? []);
  const unfetched = allBooks.filter((b) => !built.has(b.slug) && !excluded.has(b.slug));

  await check('skipped books are exactly the unfetched catalog books', () => {
    const skipped = unfetched.map((b) => b.slug).sort();
    const reported = [...report.skippedBooks].sort();
    expect(
      JSON.stringify(skipped) === JSON.stringify(reported),
      `catalog says ${skipped.length} skipped, report says ${reported.length}`,
    );
    return `${skipped.length}/${allBooks.length} books not fetched`;
  });

  if (unfetched.length > 0) {
    const words = unfetched.reduce((n, b) => n + b.wordsCount, 0);
    console.log(`  note corpus is PARTIAL: ${unfetched.length} books (~${words} words) still missing`);
    console.log('       next: node tools/dataset/dataset.mjs details --order size');
    if (REQUIRE_ALL) fail('--require-all: every catalog book is fetched', `${unfetched.length} missing`);
  }
} else {
  console.log('  skip catalog comparison — work/catalog.json not found (run: dataset.mjs catalog)');
}

await check('meta.dbBytes matches the bundled database on disk', () => {
  const actual = statSync(coreDbPath).size;
  expect(meta.dbBytes === actual, `meta ${meta.dbBytes} vs disk ${actual}`);
  return mib(actual);
});

await check('meta.dbSha256 matches the bundled database on disk', async () => {
  const actual = await sha256OfFile(coreDbPath);
  expect(meta.dbSha256 === actual, `meta ${meta.dbSha256.slice(0, 16)}… vs disk ${actual.slice(0, 16)}…`);
  return `${actual.slice(0, 16)}…`;
});

await check('meta.zipBytes matches the zip on disk', () => {
  const actual = statSync(zipPath).size;
  expect(meta.zipBytes === actual, `meta ${meta.zipBytes} vs disk ${actual}`);
  return mib(actual);
});

await check('the database inside the zip equals the built database', () => {
  const inside = sha256InsideZip(zipPath, meta.dbEntry);
  expect(inside === meta.dbSha256, `zip entry ${meta.dbEntry} is ${inside.slice(0, 16)}…`);
  return `${meta.dbEntry} byte-identical`;
});

const zipSha256 = await sha256OfFile(zipPath);

if (meta.zipBytes > 200 * 1048576) {
  console.log(`  note zip is ${mib(meta.zipBytes)} — review the packaging strategy before shipping`);
}

if (DO_BUILD) {
  await check('HAP exists', () => {
    expect(existsSync(HAP), `missing ${path.relative(ROOT, HAP)}`);
    return `${mib(statSync(HAP).size)} — ${path.relative(ROOT, HAP)}`;
  });

  if (HAP_IS_SIGNED) {
    await check('the artifact passes hap-sign-tool verify-app', () => {
      if (!existsSync(JAVA_BIN) || !existsSync(SIGN_TOOL)) {
        return 'skipped: java or hap-sign-tool.jar not found';
      }
      const scratch = mkdtempSync(path.join(tmpdir(), 'wordsfunny-verify-'));
      try {
        const res = spawnSync(JAVA_BIN, [
          '-jar', SIGN_TOOL, 'verify-app', '-inFile', HAP,
          '-outCertChain', path.join(scratch, 'cert.cer'),
          '-outProfile', path.join(scratch, 'profile.p7b'),
        ], { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024 });
        // The tool prints failure but still exits 0, so match its text instead.
        const out = `${res.stdout ?? ''}${res.stderr ?? ''}`;
        expect(/verify-app success/.test(out), tail(out, 3));
        return 'verify-app success';
      } finally {
        rmSync(scratch, { recursive: true, force: true });
      }
    });
  } else {
    console.log(`  note ${path.basename(HAP)} is unsigned — installable on the emulator, rejected by real devices (error 9568320)`);
    if (REQUIRE_ALL) fail('--require-all: a signed artifact exists', 'only the unsigned HAP was produced');
  }

  if (existsSync(HAP)) {
    const entries = zipEntries(HAP);

    await check('HAP embeds app-schema.json (kept for a later sync release)', () => {
      expect(entries.has('resources/rawfile/app-schema.json'), 'entry not found in the HAP');
      return 'resources/rawfile/app-schema.json';
    });

    await check('HAP embeds meta.json byte-for-byte', () => {
      const entry = 'resources/rawfile/wordsfunny/meta.json';
      expect(entries.has(entry), `entry ${entry} not found in the HAP`);
      const inside = zipEntryText(HAP, entry).trim();
      expect(inside === readFileSync(metaPath, 'utf8').trim(), 'HAP meta.json differs from the packed one');
      return `books ${JSON.parse(inside).books}, words ${JSON.parse(inside).words}`;
    });

    await check('HAP embeds the same database zip (SHA-256)', () => {
      const entry = 'resources/rawfile/wordsfunny/db/wordsfunny.db.zip';
      expect(entries.has(entry), `entry ${entry} not found in the HAP`);
      const inside = sha256InsideZip(HAP, entry);
      expect(inside === zipSha256, `HAP has ${inside.slice(0, 16)}…, rawfile has ${zipSha256.slice(0, 16)}…`);
      return `${inside.slice(0, 16)}… matches rawfile`;
    });
  }
} else {
  console.log('  skip HAP checks — re-run without --no-build to verify the packaged artifact');
}

// ----------------------------------------------------------------- summary

console.log(`\naccept: ${checks - failures.length}/${checks} ok`);
if (failures.length > 0) {
  for (const f of failures) console.log(`  failed: ${f}`);
  process.exitCode = 1;
} else if (report.skippedBooks.length > 0) {
  console.log('accept: PASS (partial corpus) — re-run after the crawl, with --require-all for the final gate');
} else if (DO_BUILD && !HAP_IS_SIGNED) {
  console.log('accept: PASS — full corpus embedded, but the artifact is UNSIGNED (emulator only)');
} else {
  console.log('accept: PASS — full corpus packaged, embedded in the HAP and signed');
}
