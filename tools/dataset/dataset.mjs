#!/usr/bin/env node
/**
 * WordsFunny offline dataset pipeline.
 *
 * Reads the public wordsfunny.com oRPC API (see docs: POST /rpc/<router>/<procedure>
 * with a {"json": <input>} envelope) and produces the offline corpus shipped inside
 * the HarmonyOS app as rawfile assets.
 *
 * Zero npm dependencies: uses global fetch, node:sqlite, node:zlib, node:crypto.
 *
 * Usage:
 *   node tools/dataset/dataset.mjs status
 *   node tools/dataset/dataset.mjs catalog
 *   node tools/dataset/dataset.mjs words   [--books a,b,c]
 *   node tools/dataset/dataset.mjs details [--books a,b,c]
 *   node tools/dataset/dataset.mjs covers
 *   node tools/dataset/dataset.mjs sqlite
 *   node tools/dataset/dataset.mjs pack
 *   node tools/dataset/dataset.mjs verify
 *
 * Env:
 *   WF_BASE         API base URL (default https://wordsfunny.com)
 *   WF_RPS          global request rate limit (default 25)
 *   WF_CONCURRENCY  concurrent in-flight requests (default 8)
 *   WF_WORD_CONCURRENCY  words processed in parallel per book (default 4)
 */

import { createWriteStream, createReadStream, existsSync, mkdirSync, rmSync } from 'node:fs';
import { readFile, writeFile, readdir, stat } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { createInterface } from 'node:readline';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const WORK = path.join(HERE, 'work');
const OUT = path.join(ROOT, 'entry', 'src', 'main', 'resources', 'rawfile', 'wordsfunny');

const BASE = (process.env.WF_BASE ?? 'https://wordsfunny.com').replace(/\/+$/, '');
const RPC_URL = `${BASE}/rpc`;
const RPS = Number(process.env.WF_RPS ?? 25);
const CONCURRENCY = Number(process.env.WF_CONCURRENCY ?? 8);
const WORD_CONCURRENCY = Number(process.env.WF_WORD_CONCURRENCY ?? 4);
const PAGE_SIZE = 20;

const COVERS_RAW = 'https://raw.githubusercontent.com/SteveSuv/remix-words-funny/main/public/books';

// ---------------------------------------------------------------- utilities

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

function ensureDir(p) {
  mkdirSync(p, { recursive: true });
}

/** Global concurrency + rate limiter. */
function createLimiter(concurrency, rps) {
  let active = 0;
  const waiters = [];
  let tokens = rps;
  let last = Date.now();
  function refill() {
    const now = Date.now();
    if (now > last) {
      tokens = Math.min(rps, tokens + ((now - last) / 1000) * rps);
      last = now;
    }
  }
  async function acquire() {
    while (active >= concurrency) {
      await new Promise((r) => waiters.push(r));
    }
    active += 1;
  }
  function release() {
    active -= 1;
    const next = waiters.shift();
    if (next) next();
  }
  async function throttle() {
    for (;;) {
      refill();
      if (tokens >= 1) {
        tokens -= 1;
        return;
      }
      await sleep(Math.max(5, Math.ceil(((1 - tokens) / rps) * 1000)));
    }
  }
  return async function run(fn) {
    await acquire();
    try {
      await throttle();
      return await fn();
    } finally {
      release();
    }
  };
}

const limit = createLimiter(CONCURRENCY, RPS);

const RETRYABLE_STATUS = new Set([408, 425, 429, 500, 502, 503, 504]);

async function rpc(procedure, input, { retries = 5 } = {}) {
  const url = `${RPC_URL}/${procedure}`;
  let lastErr;
  for (let attempt = 0; attempt <= retries; attempt += 1) {
    try {
      return await limit(async () => {
        const res = await fetch(url, {
          method: 'POST',
          headers: {
            'content-type': 'application/json',
            'user-agent': 'wordsfunny-harmonyos-dataset/1.0 (offline corpus builder)',
          },
          body: JSON.stringify({ json: input }),
        });
        const text = await res.text();
        let body;
        try {
          body = JSON.parse(text);
        } catch {
          const err = new Error(`${procedure}: malformed response (${text.slice(0, 160)})`);
          err.retryable = true;
          throw err;
        }
        if (res.status >= 400) {
          const env = body?.json ?? {};
          const err = new Error(`${procedure} ${res.status} ${env.code ?? ''} ${env.message ?? ''}`.trim());
          err.status = res.status;
          err.retryable = RETRYABLE_STATUS.has(res.status);
          throw err;
        }
        return body.json;
      });
    } catch (err) {
      lastErr = err;
      if (err.retryable === false) throw err;
      if (attempt === retries) break;
      const backoff = Math.min(30000, 400 * 2 ** attempt) + Math.random() * 300;
      await sleep(backoff);
    }
  }
  throw lastErr;
}

function writeLine(stream, line) {
  return new Promise((resolve, reject) => {
    stream.write(`${line}\n`, (err) => (err ? reject(err) : resolve()));
  });
}

function closeStream(stream) {
  return new Promise((resolve, reject) => {
    stream.end((err) => (err ? reject(err) : resolve()));
  });
}

/** Tolerant JSONL reader: a trailing partial line (crash mid-write) is ignored. */
async function readJsonl(p) {
  if (!existsSync(p)) return [];
  const txt = await readFile(p, 'utf8');
  const out = [];
  for (const raw of txt.split('\n')) {
    const line = raw.trim();
    if (!line) continue;
    try {
      out.push(JSON.parse(line));
    } catch {
      // trailing partial line
    }
  }
  return out;
}

/** Streaming JSONL reader for large files. */
async function streamJsonl(p, onObject) {
  if (!existsSync(p)) return;
  const rl = createInterface({ input: createReadStream(p, 'utf8'), crlfDelay: Infinity });
  for await (const line of rl) {
    const s = line.trim();
    if (!s) continue;
    let obj;
    try {
      obj = JSON.parse(s);
    } catch {
      continue;
    }
    await onObject(obj);
  }
}

async function runPool(items, concurrency, worker) {
  let index = 0;
  const workers = Array.from({ length: Math.min(concurrency, items.length || 1) }, async () => {
    for (;;) {
      const i = index;
      index += 1;
      if (i >= items.length) return;
      await worker(items[i], i);
    }
  });
  await Promise.all(workers);
}

function parseArgs(argv) {
  const out = { books: undefined, order: 'size', baseUrl: undefined, flags: new Set() };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--books') {
      out.books = String(argv[++i] ?? '')
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);
    } else if (a.startsWith('--books=')) {
      out.books = a.slice('--books='.length).split(',').map((s) => s.trim()).filter(Boolean);
    } else if (a === '--order') {
      out.order = String(argv[++i] ?? 'size');
    } else if (a.startsWith('--order=')) {
      out.order = a.slice('--order='.length);
    } else if (a === '--base-url') {
      out.baseUrl = String(argv[++i] ?? '');
    } else if (a.startsWith('--base-url=')) {
      out.baseUrl = a.slice('--base-url='.length);
    } else {
      out.flags.add(a);
    }
  }
  return out;
}

function progress(label) {
  let done = 0;
  let errors = 0;
  const started = Date.now();
  const timer = setInterval(() => {
    const secs = Math.max(1, (Date.now() - started) / 1000);
    process.stdout.write(`\r  ${label}: ${done} ok, ${errors} failed, ${(done / secs).toFixed(1)}/s   `);
  }, 2000);
  timer.unref?.();
  return {
    ok() {
      done += 1;
    },
    fail() {
      errors += 1;
    },
    stop() {
      clearInterval(timer);
      const secs = Math.max(1, (Date.now() - started) / 1000);
      process.stdout.write(`\r  ${label}: ${done} ok, ${errors} failed, ${secs.toFixed(0)}s          \n`);
      return { done, errors, secs };
    },
  };
}

async function loadCatalog() {
  const p = path.join(WORK, 'catalog.json');
  if (!existsSync(p)) throw new Error(`missing ${p} — run: dataset.mjs catalog`);
  const catalog = JSON.parse(await readFile(p, 'utf8'));
  return catalog.sort((a, b) => a.slug.localeCompare(b.slug));
}

async function selectBooks(args) {
  const catalog = await loadCatalog();
  ensureDir(WORK);
  const order = args.order ?? 'size';
  const sorted = [...catalog].sort((a, b) =>
    order === 'slug' ? a.slug.localeCompare(b.slug) : a.wordsCount - b.wordsCount,
  );
  if (!args.books) return sorted;
  const wanted = new Set(args.books);
  const picked = sorted.filter((b) => wanted.has(b.slug));
  const missing = args.books.filter((s) => !picked.some((b) => b.slug === s));
  if (missing.length) throw new Error(`unknown book slug(s): ${missing.join(', ')}`);
  return picked;
}

// ---------------------------------------------------------------- commands

async function cmdCatalog() {
  ensureDir(WORK);
  const { allBooks } = await rpc('loader/getAllBooks', {});
  const total = allBooks.reduce((n, b) => n + b.wordsCount, 0);
  await writeFile(path.join(WORK, 'catalog.json'), JSON.stringify(allBooks, null, 1));
  console.log(`catalog: ${allBooks.length} books, ${total} words`);
  return allBooks;
}

async function cmdWords(args) {
  ensureDir(path.join(WORK, 'words'));
  const books = await selectBooks(args);
  for (const book of books) {
    const outPath = path.join(WORK, 'words', `${book.slug}.jsonl`);
    const donePath = `${outPath}.done`;
    if (existsSync(donePath)) {
      console.log(`words ${book.slug}: already done`);
      continue;
    }
    rmSync(outPath, { force: true });
    const stream = createWriteStream(outPath);
    let cursor = 0;
    let count = 0;
    for (;;) {
      const res = await rpc('loader/getWordsOfBook', { bookSlug: book.slug, cursor });
      const batch = res?.wordsOfBook ?? [];
      for (const item of batch) {
        await writeLine(stream, JSON.stringify(item.Word));
        count += 1;
      }
      if (res?.nextCursor === undefined || batch.length === 0) break;
      cursor = res.nextCursor;
    }
    await closeStream(stream);
    await writeFile(donePath, '');
    const drift = count - book.wordsCount;
    console.log(`words ${book.slug}: ${count} words${drift === 0 ? '' : ` (catalog says ${book.wordsCount})`}`);
  }
}

async function cmdDetails(args) {
  ensureDir(path.join(WORK, 'details'));
  const books = await selectBooks(args);
  for (const book of books) {
    const wordsPath = path.join(WORK, 'words', `${book.slug}.jsonl`);
    if (!existsSync(wordsPath)) {
      console.log(`details ${book.slug}: no word list yet, skipping`);
      continue;
    }
    const outPath = path.join(WORK, 'details', `${book.slug}.jsonl`);
    const donePath = `${outPath}.done`;
    if (existsSync(donePath)) {
      console.log(`details ${book.slug}: already done`);
      continue;
    }

    const words = await readJsonl(wordsPath);
    const seen = new Set();
    for (const row of await readJsonl(outPath)) seen.add(row.s);
    const todo = words.filter((w) => !seen.has(w.slug));

    console.log(
      `details ${book.slug}: ${words.length} words, ${seen.size} cached, ${todo.length} to fetch`,
    );
    if (todo.length === 0) {
      await writeFile(donePath, '');
      continue;
    }

    const stream = createWriteStream(outPath, { flags: 'a' });
    const bar = progress(`details ${book.slug}`);
    const failed = [];

    await runPool(todo, WORD_CONCURRENCY, async (word) => {
      try {
        const [trans, phr, sent, syn, cog] = await Promise.all([
          rpc('loader/getWordTranslations', { wordSlug: word.slug }),
          rpc('loader/getWordPhrases', { wordSlug: word.slug }),
          rpc('loader/getWordSentences', { wordSlug: word.slug }),
          rpc('loader/getWordSynonyms', { wordSlug: word.slug }),
          rpc('loader/getWordCognates', { wordSlug: word.slug }),
        ]);
        const row = {
          s: word.slug,
          t: (trans.wordTranslations ?? []).map((x) => [x.pos, x.transCn, x.transEn]),
          p: (phr.wordPhrases ?? []).map((x) => [x.content, x.transCn]),
          n: (sent.wordSentences ?? []).map((x) => [x.content, x.transCn]),
          y: (syn.wordSynonyms ?? []).map((x) => [x.pos, x.content, x.transCn]),
          c: (cog.wordCognates ?? []).map((x) => [x.pos, x.content, x.transCn]),
        };
        await writeLine(stream, JSON.stringify(row));
        bar.ok();
      } catch (err) {
        // Leave the word unwritten: it is retried on the next run and blocks the .done marker.
        failed.push(`${word.slug}: ${err.message}`);
        bar.fail();
      }
    });

    await closeStream(stream);
    const stats = bar.stop();
    if (failed.length) {
      console.log(`  ! ${failed.length} word(s) failed, first: ${failed[0]}`);
      console.log('  ! .done NOT written; re-run this command to retry only the failures');
    } else {
      await writeFile(donePath, '');
      console.log(`details ${book.slug}: complete (${stats.done} words)`);
    }
  }
}

async function cmdCovers() {
  ensureDir(path.join(OUT, 'covers'));
  const catalog = await loadCatalog();
  let ok = 0;
  let skipped = 0;
  for (const book of catalog) {
    const dest = path.join(OUT, 'covers', `${book.slug}.webp`);
    if (existsSync(dest)) {
      skipped += 1;
      continue;
    }
    try {
      const res = await fetch(`${COVERS_RAW}/${book.slug}.webp`);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const buf = Buffer.from(await res.arrayBuffer());
      await writeFile(dest, buf);
      ok += 1;
    } catch (err) {
      console.warn(`  cover ${book.slug} failed: ${err.message}`);
    }
  }
  console.log(`covers: ${ok} downloaded, ${skipped} already present -> ${path.relative(ROOT, path.join(OUT, 'covers'))}`);
}

const CONTENT_SCHEMA = `
CREATE TABLE Book(
  id INTEGER PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  coverUrl TEXT NOT NULL,
  coverLocal TEXT NOT NULL,
  wordsCount INTEGER NOT NULL
);
CREATE TABLE Word(
  id INTEGER PRIMARY KEY,
  bookSlug TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  word TEXT NOT NULL,
  usPronounce TEXT NOT NULL,
  ukPronounce TEXT NOT NULL,
  remember TEXT NOT NULL
);
CREATE TABLE Translation(wordSlug TEXT NOT NULL, pos TEXT NOT NULL, transCn TEXT NOT NULL, transEn TEXT NOT NULL);
CREATE TABLE Phrase(wordSlug TEXT NOT NULL, content TEXT NOT NULL, transCn TEXT NOT NULL);
CREATE TABLE Sentence(wordSlug TEXT NOT NULL, content TEXT NOT NULL, transCn TEXT NOT NULL);
CREATE TABLE Synonym(wordSlug TEXT NOT NULL, pos TEXT NOT NULL, content TEXT NOT NULL, transCn TEXT NOT NULL);
CREATE TABLE Cognate(wordSlug TEXT NOT NULL, pos TEXT NOT NULL, content TEXT NOT NULL, transCn TEXT NOT NULL);
`;

const CONTENT_INDEXES = `
CREATE INDEX idx_word_book ON Word(bookSlug, id);
CREATE INDEX idx_word_word ON Word(word COLLATE NOCASE);
CREATE INDEX idx_translation_word ON Translation(wordSlug);
CREATE INDEX idx_phrase_word ON Phrase(wordSlug);
CREATE INDEX idx_sentence_word ON Sentence(wordSlug);
CREATE INDEX idx_synonym_word ON Synonym(wordSlug);
CREATE INDEX idx_cognate_word ON Cognate(wordSlug);
`;

/**
 * Books bundled into the HAP. Everything else ships as a per-book pack that the app
 * downloads on demand, so this list decides the install size: keep the mainstream
 * school and exam books here and let the long tail (出国考试 / 专四专八 / BEC / 乱序版)
 * download. `packs` records which books ended up bundled in the manifest.
 */
const CORE_PATTERNS = [
  /^PEPXiaoXue/,
  /^PEPChuZhong/,
  /^PEPGaoZhong/,
  /^ChuZhong_/,
  /^GaoZhong_/,
  /^CET4_/,
  /^CET6_/,
  /^KaoYan_/,
];

function isCore(slug) {
  if (slug.includes('luan')) {
    return false; // 乱序版: the same words as the ordered book
  }
  return CORE_PATTERNS.some((re) => re.test(slug));
}

const PACKS_DIR = path.join(WORK, 'packs');
/**
 * The bundled core database. It keeps the name `wordsfunny.db` inside its own
 * directory because `pack` zips it with `-j`, which stores the source basename as the
 * archive entry — and the app extracts that entry by name.
 */
const CORE_DB = path.join(WORK, 'core', 'wordsfunny.db');
const CORE_REPORT = path.join(WORK, 'core-report.json');
/** Where the app fetches packs from; override with --base-url when publishing. */
const PACK_BASE_URL_DEFAULT = 'https://REPLACE_WITH_YOUR_HOST/wordsfunny/packs';

async function cmdSqlite(args = {}) {
  const catalog = await loadCatalog();
  ensureDir(WORK);
  const coreOnly = args.flags?.has('--core') ?? false;
  const dbPath = coreOnly ? CORE_DB : path.join(WORK, 'wordsfunny.db');
  const reportPath = coreOnly ? CORE_REPORT : path.join(WORK, 'build-report.json');
  ensureDir(path.dirname(dbPath));
  rmSync(dbPath, { force: true });

  const db = new DatabaseSync(dbPath);
  db.exec('PRAGMA journal_mode = OFF;');
  db.exec('PRAGMA synchronous = OFF;');
  db.exec(CONTENT_SCHEMA);

  const insBook = db.prepare('INSERT INTO Book VALUES (?,?,?,?,?,?)');
  const insWord = db.prepare('INSERT INTO Word VALUES (?,?,?,?,?,?,?)');
  const insTrans = db.prepare('INSERT INTO Translation VALUES (?,?,?,?)');
  const insPhrase = db.prepare('INSERT INTO Phrase VALUES (?,?,?)');
  const insSentence = db.prepare('INSERT INTO Sentence VALUES (?,?,?)');
  const insSynonym = db.prepare('INSERT INTO Synonym VALUES (?,?,?,?)');
  const insCognate = db.prepare('INSERT INTO Cognate VALUES (?,?,?,?)');

  let wordCount = 0;
  let detailRows = 0;
  const builtBooks = [];
  const skippedBooks = [];
  const excludedBooks = [];

  db.exec('BEGIN');
  try {
    for (const book of catalog) {
      const wordsPath = path.join(WORK, 'words', `${book.slug}.jsonl`);
      const detailsPath = path.join(WORK, 'details', `${book.slug}.jsonl`);
      if (!existsSync(wordsPath) || !existsSync(detailsPath) || !existsSync(`${detailsPath}.done`)) {
        skippedBooks.push(book.slug);
        continue;
      }
      if (coreOnly && !isCore(book.slug)) {
        excludedBooks.push(book.slug);
        continue;
      }
      insBook.run(book.id, book.slug, book.name, book.cover, `${book.slug}.webp`, book.wordsCount);
      for (const w of await readJsonl(wordsPath)) {
        insWord.run(
          w.id,
          w.bookSlug,
          w.slug,
          w.word,
          w.usPronounce ?? '',
          w.ukPronounce ?? '',
          w.remember ?? '',
        );
        wordCount += 1;
      }
      await streamJsonl(detailsPath, (row) => {
        for (const [pos, cn, en] of row.t ?? []) {
          insTrans.run(row.s, pos ?? '', cn ?? '', en ?? '');
          detailRows += 1;
        }
        for (const [content, cn] of row.p ?? []) {
          insPhrase.run(row.s, content ?? '', cn ?? '');
          detailRows += 1;
        }
        for (const [content, cn] of row.n ?? []) {
          insSentence.run(row.s, content ?? '', cn ?? '');
          detailRows += 1;
        }
        for (const [pos, content, cn] of row.y ?? []) {
          insSynonym.run(row.s, pos ?? '', content ?? '', cn ?? '');
          detailRows += 1;
        }
        for (const [pos, content, cn] of row.c ?? []) {
          insCognate.run(row.s, pos ?? '', content ?? '', cn ?? '');
          detailRows += 1;
        }
      });
      builtBooks.push(book.slug);
      console.log(`  built ${book.slug}`);
    }
    db.exec('COMMIT');
  } catch (err) {
    db.exec('ROLLBACK');
    throw err;
  }

  db.exec(CONTENT_INDEXES);
  db.exec('VACUUM;');
  db.exec('PRAGMA user_version = 1;');
  db.close();

  const size = (await stat(dbPath)).size;
  console.log(
    `sqlite${coreOnly ? ' --core' : ''}: ${builtBooks.length}/${catalog.length} books, ${wordCount} words, ${detailRows} detail rows, ${(size / 1048576).toFixed(1)} MB`,
  );
  if (excludedBooks.length) {
    console.log(`  excluded (not core — they ship as downloadable packs): ${excludedBooks.length} books`);
  }
  if (skippedBooks.length) {
    console.log(`  skipped (not fetched yet): ${skippedBooks.join(', ')}`);
  }
  await writeFile(
    reportPath,
    JSON.stringify(
      { coreOnly, builtBooks, skippedBooks, excludedBooks, wordCount, detailRows, dbBytes: size },
      null,
      1,
    ),
  );
  return { builtBooks, wordCount, detailRows, dbBytes: size };
}

/**
 * Splits the master content database into one pack per non-core book and writes the
 * manifest the app ships inside its rawfile.
 *
 * A pack is a zip of JSONL files — one per content table — holding just that book's
 * rows. The app streams those rows into its own store, so search, paging and progress
 * keep working across bundled and downloaded books without a second database.
 */
async function cmdPacks(args = {}) {
  const dbPath = path.join(WORK, 'wordsfunny.db');
  if (!existsSync(dbPath)) throw new Error('missing work/wordsfunny.db — run: dataset.mjs sqlite');
  const reportPath = path.join(WORK, 'build-report.json');
  if (!existsSync(reportPath)) {
    throw new Error('missing work/build-report.json — run: dataset.mjs sqlite');
  }
  const report = JSON.parse(await readFile(reportPath, 'utf8'));
  const built = new Set(report.builtBooks);
  const catalog = await loadCatalog();
  const baseUrl = (args.baseUrl ?? PACK_BASE_URL_DEFAULT).replace(/\/+$/, '');

  ensureDir(PACKS_DIR);
  const db = new DatabaseSync(dbPath, { readOnly: true });
  const TABLES = [
    ['book.jsonl', 'SELECT * FROM Book WHERE slug = ?'],
    ['word.jsonl', 'SELECT * FROM Word WHERE bookSlug = ? ORDER BY id'],
    ['translation.jsonl', 'SELECT * FROM Translation WHERE wordSlug IN (SELECT slug FROM Word WHERE bookSlug = ?)'],
    ['phrase.jsonl', 'SELECT * FROM Phrase WHERE wordSlug IN (SELECT slug FROM Word WHERE bookSlug = ?)'],
    ['sentence.jsonl', 'SELECT * FROM Sentence WHERE wordSlug IN (SELECT slug FROM Word WHERE bookSlug = ?)'],
    ['synonym.jsonl', 'SELECT * FROM Synonym WHERE wordSlug IN (SELECT slug FROM Word WHERE bookSlug = ?)'],
    ['cognate.jsonl', 'SELECT * FROM Cognate WHERE wordSlug IN (SELECT slug FROM Word WHERE bookSlug = ?)'],
  ];

  const books = [];
  let packCount = 0;
  let packBytesTotal = 0;

  for (const book of catalog) {
    const isBuilt = built.has(book.slug);
    const bundled = isCore(book.slug) && isBuilt;
    const entry = {
      id: book.id,
      slug: book.slug,
      name: book.name,
      coverLocal: `${book.slug}.webp`,
      wordsCount: book.wordsCount,
      bundled,
      available: isBuilt,
      packFile: '',
      packBytes: 0,
      packSha256: '',
    };
    if (!isBuilt || bundled) {
      books.push(entry);
      continue;
    }

    const staging = path.join(PACKS_DIR, `${book.slug}.d`);
    rmSync(staging, { recursive: true, force: true });
    ensureDir(staging);
    const files = [];
    for (const [file, sql] of TABLES) {
      const rows = db.prepare(sql).all(book.slug);
      const body = rows.length === 0 ? '' : `${rows.map((r) => JSON.stringify(r)).join('\n')}\n`;
      const out = path.join(staging, file);
      await writeFile(out, body);
      files.push(out);
    }
    const zipPath = path.join(PACKS_DIR, `${book.slug}.zip`);
    rmSync(zipPath, { force: true });
    try {
      execFileSync('/usr/bin/zip', ['-X', '-9', '-j', zipPath, ...files], { stdio: 'pipe' });
    } catch (err) {
      throw new Error(`zip failed for ${book.slug}: ${err.message}`);
    }
    rmSync(staging, { recursive: true, force: true });

    entry.packFile = `${book.slug}.zip`;
    entry.packBytes = (await stat(zipPath)).size;
    entry.packSha256 = createHash('sha256').update(await readFile(zipPath)).digest('hex');
    packCount += 1;
    packBytesTotal += entry.packBytes;
    books.push(entry);
  }
  db.close();

  const coreMetaPath = path.join(OUT, 'meta.json');
  const coreDataVersion = existsSync(coreMetaPath)
    ? JSON.parse(await readFile(coreMetaPath, 'utf8')).dataVersion
    : '';

  const manifest = { manifestVersion: 1, baseUrl, coreDataVersion, books };
  await writeFile(path.join(OUT, 'packs.json'), JSON.stringify(manifest, null, 1));

  const bundledCount = books.filter((b) => b.bundled).length;
  const unavailable = books.filter((b) => !b.available).length;
  console.log(`packs: ${packCount} packs, ${(packBytesTotal / 1048576).toFixed(1)} MB on the server`);
  console.log(`  bundled in the HAP: ${bundledCount} books`);
  if (unavailable) console.log(`  not fetched yet (shown as unavailable): ${unavailable} books`);
  console.log(`  base url: ${baseUrl}`);
  console.log(`  ${path.relative(ROOT, path.join(OUT, 'packs.json'))}`);
  return manifest;
}

async function cmdPack(args = {}) {
  const coreOnly = args.flags?.has('--core') ?? false;
  const dbPath = coreOnly ? CORE_DB : path.join(WORK, 'wordsfunny.db');
  if (!existsSync(dbPath)) {
    throw new Error(`missing ${path.relative(ROOT, dbPath)} — run: dataset.mjs sqlite${coreOnly ? ' --core' : ''}`);
  }
  const reportPath = coreOnly ? CORE_REPORT : path.join(WORK, 'build-report.json');
  if (!existsSync(reportPath)) {
    throw new Error(`missing ${path.relative(ROOT, reportPath)} — run: dataset.mjs sqlite${coreOnly ? ' --core' : ''}`);
  }
  const report = JSON.parse(await readFile(reportPath, 'utf8'));

  ensureDir(path.join(OUT, 'db'));
  const zipPath = path.join(OUT, 'db', 'wordsfunny.db.zip');
  rmSync(zipPath, { force: true });

  try {
    execFileSync('/usr/bin/zip', ['-X', '-9', '-j', zipPath, dbPath], { stdio: 'pipe' });
  } catch (err) {
    throw new Error(`zip failed (is /usr/bin/zip available?): ${err.message}`);
  }

  const dbBytes = (await stat(dbPath)).size;
  const zipBytes = (await stat(zipPath)).size;
  const sha256 = createHash('sha256').update(await readFile(dbPath)).digest('hex');

  const meta = {
    // Content-derived: a repack with a different corpus must produce a different
    // version, otherwise a device that already imported today's build would skip
    // the import even though the shipped data changed.
    dataVersion: `${new Date().toISOString().slice(0, 10)}.1-${sha256.slice(0, 8)}`,
    source: BASE,
    generatedAt: new Date().toISOString(),
    books: report.builtBooks.length,
    bookSlugs: report.builtBooks,
    words: report.wordCount,
    detailRows: report.detailRows,
    dbBytes,
    zipBytes,
    dbSha256: sha256,
    dbEntry: 'wordsfunny.db',
  };
  await writeFile(path.join(OUT, 'meta.json'), JSON.stringify(meta, null, 1));

  console.log(`pack: db ${(dbBytes / 1048576).toFixed(1)} MB -> zip ${(zipBytes / 1048576).toFixed(1)} MB`);
  console.log(`  ${path.relative(ROOT, zipPath)}`);
  console.log(`  ${path.relative(ROOT, path.join(OUT, 'meta.json'))}`);
  if (zipBytes > 200 * 1048576) {
    console.log('  !! zip exceeds 200 MB — review the packaging strategy before shipping');
  }
  return meta;
}

async function cmdVerify() {
  const dbPath = path.join(WORK, 'wordsfunny.db');
  if (!existsSync(dbPath)) throw new Error('missing work/wordsfunny.db — run: dataset.mjs sqlite');
  const catalog = await loadCatalog();
  const db = new DatabaseSync(dbPath, { readOnly: true });

  // Only verify books that are actually present in this build.
  const builtSlugs = db.prepare('SELECT slug FROM Book ORDER BY id').all().map((row) => row.slug);
  if (builtSlugs.length === 0) {
    throw new Error('the database contains no books');
  }
  const sample = catalog.filter((b) => builtSlugs.includes(b.slug)).slice(0, 3);
  let failures = 0;
  const fail = (msg) => {
    failures += 1;
    console.log(`  FAIL ${msg}`);
  };

  for (const book of sample) {
    const local = db.prepare('SELECT COUNT(*) AS n FROM Word WHERE bookSlug = ?').get(book.slug).n;
    if (local !== book.wordsCount) fail(`${book.slug}: local words ${local} != API wordsCount ${book.wordsCount}`);
    else console.log(`  ${book.slug}: ${local} words OK`);

    const words = await readJsonl(path.join(WORK, 'words', `${book.slug}.jsonl`));
    for (const w of words.slice(0, 4)) {
      const [trans, phr, sent, syn, cog] = await Promise.all([
        rpc('loader/getWordTranslations', { wordSlug: w.slug }),
        rpc('loader/getWordPhrases', { wordSlug: w.slug }),
        rpc('loader/getWordSentences', { wordSlug: w.slug }),
        rpc('loader/getWordSynonyms', { wordSlug: w.slug }),
        rpc('loader/getWordCognates', { wordSlug: w.slug }),
      ]);
      const expect = {
        Translation: trans.wordTranslations?.length ?? 0,
        Phrase: phr.wordPhrases?.length ?? 0,
        Sentence: sent.wordSentences?.length ?? 0,
        Synonym: syn.wordSynonyms?.length ?? 0,
        Cognate: cog.wordCognates?.length ?? 0,
      };
      for (const [table, n] of Object.entries(expect)) {
        const got = db.prepare(`SELECT COUNT(*) AS n FROM ${table} WHERE wordSlug = ?`).get(w.slug).n;
        if (got !== n) fail(`${w.slug} ${table}: local ${got} != API ${n}`);
      }
      // content spot-check for the first translation row
      const apiCn = trans.wordTranslations?.[0]?.transCn;
      if (apiCn) {
        const localCn = db
          .prepare('SELECT transCn FROM Translation WHERE wordSlug = ? LIMIT 1')
          .get(w.slug)?.transCn;
        if (localCn !== apiCn) fail(`${w.slug} Translation.transCn: "${localCn}" != "${apiCn}"`);
      }
    }
    console.log(`  ${book.slug}: sampled ${Math.min(4, words.length)} words' detail counts OK`);
  }

  db.close();
  if (failures) {
    console.log(`verify: ${failures} mismatch(es)`);
    process.exitCode = 1;
  } else {
    console.log('verify: OK');
  }
}

async function cmdStatus() {
  const catalog = await loadCatalog();
  ensureDir(path.join(WORK, 'words'));
  ensureDir(path.join(WORK, 'details'));
  const wordFiles = new Set(await readdir(path.join(WORK, 'words')));
  const detailFiles = new Set(await readdir(path.join(WORK, 'details')));

  let wordsDone = 0;
  let detailsDone = 0;
  let wordsTotal = 0;
  const pending = [];
  for (const book of catalog) {
    wordsTotal += book.wordsCount;
    const hasWords = wordFiles.has(`${book.slug}.jsonl.done`);
    const hasDetails = detailFiles.has(`${book.slug}.jsonl.done`);
    if (hasWords) wordsDone += book.wordsCount;
    if (hasDetails) detailsDone += book.wordsCount;
    if (!hasDetails) pending.push(book.slug);
  }
  const reportPath = path.join(WORK, 'build-report.json');
  console.log(`books      : ${catalog.length}`);
  console.log(`words done : ${wordsDone}/${wordsTotal}`);
  console.log(`details done: ${detailsDone}/${wordsTotal}`);
  if (existsSync(path.join(WORK, 'wordsfunny.db'))) {
    console.log(`db         : ${((await stat(path.join(WORK, 'wordsfunny.db'))).size / 1048576).toFixed(1)} MB`);
  }
  if (existsSync(reportPath)) {
    const r = JSON.parse(await readFile(reportPath, 'utf8'));
    console.log(`db books   : ${r.builtBooks.length} (skipped ${r.skippedBooks.length})`);
  }
  if (existsSync(path.join(OUT, 'meta.json'))) {
    const m = JSON.parse(await readFile(path.join(OUT, 'meta.json'), 'utf8'));
    console.log(`packaged   : zip ${(m.zipBytes / 1048576).toFixed(1)} MB, dataVersion ${m.dataVersion}`);
  }
  if (pending.length) {
    console.log(`pending books (${pending.length}): ${pending.slice(0, 12).join(', ')}${pending.length > 12 ? ', …' : ''}`);
  }
}

// ---------------------------------------------------------------- main

const COMMANDS = {
  catalog: cmdCatalog,
  words: cmdWords,
  details: cmdDetails,
  covers: cmdCovers,
  sqlite: cmdSqlite,
  pack: cmdPack,
  packs: cmdPacks,
  verify: cmdVerify,
  status: cmdStatus,
};

async function main() {
  const [, , command, ...rest] = process.argv;
  if (!command || command === 'help' || !COMMANDS[command]) {
    console.log('commands: catalog | words | details | covers | sqlite | pack | packs | verify | status');
    console.log('  sqlite [--core]        build the master DB (full corpus) or the bundled core DB');
    console.log('  pack   [--core]        zip that DB into rawfile + meta.json');
    console.log('  packs  [--base-url u]  per-book packs for non-core books + rawfile/packs.json');
    if (command && !COMMANDS[command]) process.exitCode = 1;
    return;
  }
  const args = parseArgs(rest);
  console.log(`# ${command} (base=${BASE} rps=${RPS} concurrency=${CONCURRENCY})`);
  await COMMANDS[command](args);
}

main().catch((err) => {
  console.error(`\nERROR: ${err.message}`);
  process.exitCode = 1;
});
