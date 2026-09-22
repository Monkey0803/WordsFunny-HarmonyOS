#!/usr/bin/env node
/**
 * Keeps the machine-specific signing configuration out of git.
 *
 * `build-profile.json5` must stay tracked (it carries the product and module
 * definitions), but DevEco Studio writes an absolute-path, machine-bound
 * `signingConfigs` block into it whenever you use automatic signing. hvigor has no
 * local-override or external-file mechanism for that block, so this script moves it
 * in and out of the file:
 *
 *   save   snapshot the current signingConfigs into signing.local.json5 (git-ignored)
 *          and leave `"signingConfigs": []` behind — run this before committing
 *   apply  inject signing.local.json5 back into build-profile.json5 — run this before
 *          a signed build (an unsigned build still works and installs on the emulator)
 *   status show which of the two states the working tree is in
 *
 * `save` always re-snapshots, so it stays in sync with whatever DevEco last wrote.
 */

import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(HERE, '..', '..');
const PROFILE = path.join(ROOT, 'build-profile.json5');
const LOCAL = path.join(ROOT, 'signing.local.json5');

/** Locates the `[ ... ]` span of the signingConfigs value, string-aware. */
function signingSpan(text) {
  const key = text.indexOf('"signingConfigs"');
  if (key < 0) throw new Error('no "signingConfigs" key in build-profile.json5');
  const open = text.indexOf('[', key);
  if (open < 0) throw new Error('malformed signingConfigs value');
  let depth = 0;
  let inString = false;
  let escaped = false;
  for (let i = open; i < text.length; i += 1) {
    const ch = text[i];
    if (inString) {
      if (escaped) escaped = false;
      else if (ch === '\\') escaped = true;
      else if (ch === '"') inString = false;
      continue;
    }
    if (ch === '"') inString = true;
    else if (ch === '[') depth += 1;
    else if (ch === ']') {
      depth -= 1;
      if (depth === 0) return { open, close: i };
    }
  }
  throw new Error('unbalanced signingConfigs array');
}

function readBlock() {
  const text = readFileSync(PROFILE, 'utf8');
  const span = signingSpan(text);
  const literal = text.slice(span.open, span.close + 1);
  let parsed;
  try {
    parsed = JSON.parse(literal);
  } catch (err) {
    throw new Error(`could not parse signingConfigs (${err.message}); leaving the file untouched`);
  }
  return { text, span, parsed };
}

/** Renders the array at the indentation the surrounding file uses. */
function renderBlock(configs) {
  return JSON.stringify(configs, null, 2)
    .split('\n')
    .map((line) => `    ${line}`)
    .join('\n')
    .trimStart();
}

const command = (process.argv[2] ?? 'status').trim();

if (command === 'save') {
  const { text, span, parsed } = readBlock();
  if (parsed.length === 0) {
    console.log('signing: nothing to save — build-profile.json5 already has signingConfigs: []');
  } else {
    writeFileSync(LOCAL, `${JSON.stringify({ signingConfigs: parsed }, null, 2)}\n`);
    console.log(`signing: saved ${parsed.length} config(s) to ${path.relative(ROOT, LOCAL)}`);
    writeFileSync(PROFILE, `${text.slice(0, span.open)}[]${text.slice(span.close + 1)}`);
    console.log('signing: build-profile.json5 now carries signingConfigs: [] — safe to commit');
  }
} else if (command === 'apply') {
  if (!existsSync(LOCAL)) {
    console.error(`signing: ${path.relative(ROOT, LOCAL)} not found — run signing.mjs save first`);
    process.exit(1);
  }
  const local = JSON.parse(readFileSync(LOCAL, 'utf8'));
  const configs = local.signingConfigs ?? [];
  if (configs.length === 0) {
    console.error(`signing: ${path.relative(ROOT, LOCAL)} holds no signingConfigs`);
    process.exit(1);
  }
  const { text, span } = readBlock();
  writeFileSync(PROFILE, `${text.slice(0, span.open)}${renderBlock(configs)}${text.slice(span.close + 1)}`);
  console.log(`signing: injected ${configs.length} config(s) into build-profile.json5`);
  console.log('signing: remember to run `signing.mjs save` again before committing');
} else if (command === 'status') {
  const { parsed } = readBlock();
  const saved = existsSync(LOCAL);
  console.log(`signing: build-profile.json5 holds ${parsed.length} config(s)`);
  console.log(`signing: ${path.relative(ROOT, LOCAL)} ${saved ? 'exists' : 'missing'}`);
  if (parsed.length > 0) {
    console.log('signing: state = APPLIED — `signing.mjs save` before committing the tree');
  } else if (saved) {
    console.log('signing: state = CLEAN — `signing.mjs apply` before a signed build');
  } else {
    console.log('signing: state = CLEAN, no local copy yet — use DevEco automatic signing, then `save`');
  }
} else {
  console.error(`signing: unknown command "${command}" — expected save | apply | status`);
  process.exit(1);
}
