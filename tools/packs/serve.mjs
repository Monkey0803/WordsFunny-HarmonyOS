#!/usr/bin/env node
/**
 * Serves the generated book packs with HTTP Range support, for testing the app's
 * download / pause / resume path against a real device without a CDN.
 *
 * The app fetches a pack as a sequence of ranged requests, so this has to answer 206
 * with a correct Content-Range — the point of the test is that resuming really does
 * continue from the byte offset the partial file holds.
 *
 * Usage:
 *   node tools/packs/serve.mjs [--port 8788] [--root tools/dataset/work/packs] [--throttle-ms 0]
 *
 * Then generate a manifest pointing at this host and rebuild:
 *   node tools/dataset/dataset.mjs packs --base-url http://<lan-ip>:8788
 *   node tools/sign/signing.mjs apply && hvigorw assembleHap ...
 */

import { createReadStream, existsSync, statSync } from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(HERE, '..', '..');

function argValue(name, fallback) {
  const index = process.argv.indexOf(name);
  if (index >= 0 && process.argv[index + 1] !== undefined) {
    return process.argv[index + 1];
  }
  return fallback;
}

const PORT = Number(argValue('--port', '8788'));
const ROOT = path.resolve(ROOT_DIR, argValue('--root', 'tools/dataset/work/packs'));
/** Delay before answering, so a download lasts long enough to pause by hand. */
const THROTTLE_MS = Number(argValue('--throttle-ms', '0'));

/** Parses `bytes=start-end` into a concrete range, or null when unusable. */
function parseRange(header, size) {
  if (!header || !header.startsWith('bytes=')) {
    return null;
  }
  const spec = header.slice('bytes='.length).split(',')[0].trim();
  const dash = spec.indexOf('-');
  if (dash < 0) {
    return null;
  }
  const startText = spec.slice(0, dash);
  const endText = spec.slice(dash + 1);
  const start = startText === '' ? 0 : Number(startText);
  const end = endText === '' ? size - 1 : Number(endText);
  if (!Number.isFinite(start) || !Number.isFinite(end) || start > end || start >= size) {
    return null;
  }
  return { start, end: Math.min(end, size - 1) };
}

const server = http.createServer((req, res) => {
  const name = decodeURIComponent((req.url ?? '/').split('?')[0]).replace(/^\/+/, '');
  const file = path.join(ROOT, name);
  const rangeHeader = req.headers.range;
  const stamp = new Date().toISOString().slice(11, 23);

  if (name === '' || !file.startsWith(ROOT) || !existsSync(file)) {
    console.log(`${stamp} 404 ${name}`);
    res.writeHead(404).end('not found');
    return;
  }

  const size = statSync(file).size;
  const range = parseRange(rangeHeader, size);

  const send = () => {
    if (range === null) {
      console.log(`${stamp} 200 ${name} (${size} B)${rangeHeader ? ` [ignored Range ${rangeHeader}]` : ''}`);
      res.writeHead(200, { 'Content-Length': size, 'Accept-Ranges': 'bytes' });
      createReadStream(file).pipe(res);
      return;
    }
    const length = range.end - range.start + 1;
    console.log(`${stamp} 206 ${name} bytes ${range.start}-${range.end}/${size}`);
    res.writeHead(206, {
      'Content-Length': length,
      'Content-Range': `bytes ${range.start}-${range.end}/${size}`,
      'Accept-Ranges': 'bytes',
    });
    createReadStream(file, { start: range.start, end: range.end }).pipe(res);
  };

  if (THROTTLE_MS > 0) {
    setTimeout(send, THROTTLE_MS);
  } else {
    send();
  }
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`packs: serving ${ROOT}`);
  console.log(`packs: http://0.0.0.0:${PORT}/ (throttle ${THROTTLE_MS} ms per response)`);
});
