#!/usr/bin/env node
/**
 * Exercises the exact SQL shapes the app issues (see
 * entry/src/main/ets/repository/*.ets) against a built corpus database.
 *
 * This is the closest verification available without a device: it proves the
 * shipped schema has the columns, aliases and indexes the ArkTS code expects,
 * and that the list/search/detail/progress queries all return sane results.
 *
 * Usage: node tools/dataset/schema-check.mjs [path/to/wordsfunny.db]
 */

import { existsSync } from 'node:fs';
import { copyFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { DatabaseSync } from 'node:sqlite';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const DEFAULT_DB = path.join(HERE, 'work', 'wordsfunny.db');
const sourceDb = process.argv[2] ?? DEFAULT_DB;

if (!existsSync(sourceDb)) {
  console.error(`missing database: ${sourceDb}\nrun: node tools/dataset/dataset.mjs sqlite`);
  process.exit(1);
}

// Work on a throwaway copy so the app's local DDL can be applied on top of the
// shipped content schema exactly as it is on device.
const scratch = mkdtempSync(path.join(tmpdir(), 'wordsfunny-schema-'));
const dbPath = path.join(scratch, 'wordsfunny.db');
copyFileSync(sourceDb, dbPath);

const db = new DatabaseSync(dbPath);
let failures = 0;
let checks = 0;

function check(name, fn) {
  checks += 1;
  try {
    const detail = fn();
    console.log(`  ok   ${name}${detail === undefined ? '' : ` — ${detail}`}`);
  } catch (err) {
    failures += 1;
    console.log(`  FAIL ${name} — ${err.message}`);
  }
}

function expect(condition, message) {
  if (!condition) throw new Error(message);
}

const LOCAL_DDL = [
  `CREATE TABLE IF NOT EXISTS StarBook(
     bookSlug TEXT NOT NULL, ownerKey TEXT NOT NULL, createdAt INTEGER NOT NULL,
     updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL DEFAULT 1,
     PRIMARY KEY (bookSlug, ownerKey))`,
  `CREATE TABLE IF NOT EXISTS WordProgress(
     wordSlug TEXT NOT NULL, ownerKey TEXT NOT NULL, doneAt INTEGER NOT NULL,
     updatedAt INTEGER NOT NULL, dirty INTEGER NOT NULL DEFAULT 1,
     PRIMARY KEY (wordSlug, ownerKey))`,
  `CREATE TABLE IF NOT EXISTS PendingOp(
     id INTEGER PRIMARY KEY AUTOINCREMENT, ownerKey TEXT NOT NULL, entity TEXT NOT NULL,
     entityKey TEXT NOT NULL, op TEXT NOT NULL, updatedAt INTEGER NOT NULL)`,
];

console.log(`schema-check: ${dbPath}`);

// The local tables live in the same file at runtime; creating them here proves
// the app's idempotent DDL runs cleanly on top of the shipped content schema.
for (const ddl of LOCAL_DDL) db.exec(ddl);

const book = db.prepare('SELECT id, slug, name, coverLocal, wordsCount FROM Book ORDER BY id LIMIT 1').get();
expect(book !== undefined, 'Book table is empty');

const WORD_COLUMNS =
  'w.id AS id, w.bookSlug AS bookSlug, w.slug AS slug, w.word AS word, ' +
  'w.usPronounce AS usPronounce, w.ukPronounce AS ukPronounce, w.remember AS remember';

check('Book columns match Rows.book()', () => {
  for (const key of ['id', 'slug', 'name', 'coverLocal', 'wordsCount']) {
    expect(key in book, `Book is missing ${key}`);
  }
});

check('Word ALL tab query', () => {
  const rows = db
    .prepare(`SELECT ${WORD_COLUMNS} FROM Word w WHERE w.bookSlug = ? ORDER BY w.id ASC LIMIT ? OFFSET ?`)
    .all(book.slug, 20, 0);
  expect(rows.length > 0, 'no rows');
  for (const key of ['id', 'bookSlug', 'slug', 'word', 'usPronounce', 'ukPronounce', 'remember']) {
    expect(key in rows[0], `Word row is missing ${key}`);
  }
  return `${rows.length} rows in ${book.slug}`;
});

check('Word DONE tab query (progress join)', () => {
  const rows = db
    .prepare(
      `SELECT ${WORD_COLUMNS} FROM Word w
       INNER JOIN WordProgress p ON p.wordSlug = w.slug AND p.ownerKey = ?
       WHERE w.bookSlug = ? ORDER BY w.id ASC LIMIT ? OFFSET ?`,
    )
    .all('local', book.slug, 20, 0);
  return `${rows.length} rows (empty before any progress is recorded)`;
});

check('Word UNDONE tab query (NOT EXISTS)', () => {
  const rows = db
    .prepare(
      `SELECT ${WORD_COLUMNS} FROM Word w
       WHERE w.bookSlug = ?
         AND NOT EXISTS (SELECT 1 FROM WordProgress p WHERE p.wordSlug = w.slug AND p.ownerKey = ?)
       ORDER BY w.id ASC LIMIT ? OFFSET ?`,
    )
    .all(book.slug, 'local', 20, 0);
  expect(rows.length > 0, 'no undone rows');
  return `${rows.length} rows`;
});

check('Global search query (contains match)', () => {
  const rows = db
    .prepare(
      `SELECT DISTINCT ${WORD_COLUMNS} FROM Word w
       INNER JOIN Book b ON b.slug = w.bookSlug
       WHERE w.word LIKE ? ORDER BY w.id ASC LIMIT ? OFFSET ?`,
    )
    .all('%a%', 20, 0);
  expect(rows.length > 0, 'no search rows');
  return `${rows.length} rows for '%a%'`;
});

check('Progress per book aggregate', () => {
  const row = db
    .prepare(
      `SELECT w.bookSlug AS bookSlug, COUNT(*) AS n
       FROM WordProgress p INNER JOIN Word w ON w.slug = p.wordSlug
       WHERE p.ownerKey = ? GROUP BY w.bookSlug`,
    )
    .all('local');
  return `${row.length} books with progress`;
});

check('Detail queries return expected columns', () => {
  const detailTables = [
    ['Translation', 'SELECT pos, transCn, transEn FROM Translation WHERE wordSlug = ?', ['pos', 'transCn', 'transEn']],
    ['Phrase', 'SELECT content, transCn FROM Phrase WHERE wordSlug = ?', ['content', 'transCn']],
    ['Sentence', 'SELECT content, transCn FROM Sentence WHERE wordSlug = ?', ['content', 'transCn']],
    ['Synonym', 'SELECT pos, content, transCn FROM Synonym WHERE wordSlug = ?', ['pos', 'content', 'transCn']],
    ['Cognate', 'SELECT pos, content, transCn FROM Cognate WHERE wordSlug = ?', ['pos', 'content', 'transCn']],
  ];
  let totalRows = 0;
  for (const [name, sql, keys] of detailTables) {
    const rows = db.prepare(sql).all(pickWordSlugWithDetail(name));
    for (const key of keys) {
      expect(rows.length === 0 || key in rows[0], `${name} is missing column ${key}`);
    }
    totalRows += rows.length;
  }
  return `${detailTables.length} tables, ${totalRows} rows for the sampled word`;
});

function pickWordSlugWithDetail(table) {
  const row = db.prepare(`SELECT wordSlug FROM ${table} LIMIT 1`).get();
  expect(row !== undefined, `${table} is empty`);
  return row.wordSlug;
}

check('Expected indexes exist', () => {
  const names = db
    .prepare("SELECT name FROM sqlite_master WHERE type = 'index' AND name NOT LIKE 'sqlite_%'")
    .all()
    .map((row) => row.name);
  const required = [
    'idx_word_book', 'idx_word_word', 'idx_translation_word',
    'idx_phrase_word', 'idx_sentence_word', 'idx_synonym_word', 'idx_cognate_word',
  ];
  for (const index of required) {
    expect(names.includes(index), `missing index ${index}`);
  }
  return `${required.length} indexes`;
});

check('user_version marker is set', () => {
  const row = db.prepare('PRAGMA user_version').get();
  const version = row.user_version;
  expect(version === 1, `unexpected user_version ${version}`);
  return `v${version}`;
});

db.close();
rmSync(scratch, { recursive: true, force: true });

console.log(`\nschema-check: ${checks - failures}/${checks} passed`);
if (failures > 0) {
  process.exitCode = 1;
}
