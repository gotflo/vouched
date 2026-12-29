import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import { audit, Gate } from '@gotflo/vouched';

// Both packages come from the same code. This is the proof that the compiler
// changed no verdict on the way.
const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const dir = path.join(root, 'build', 'reference');
fs.rmSync(dir, { recursive: true, force: true });
execFileSync('dart', ['run', 'tool/reference.dart'], {
  cwd: root,
  stdio: ['ignore', 'ignore', 'inherit'],
  shell: process.platform === 'win32',
});

const doubles = (file) => {
  const b = fs.readFileSync(file);
  return new Float64Array(b.buffer.slice(b.byteOffset, b.byteOffset + b.length));
};

const verdict = (r) =>
  `${r.quality} ${r.reasons.join(' ')}${r.silence === undefined ? '' : ` after ${decimal(r.silence)}`}`;
// Dart writes 60000.0 where JavaScript writes 60000.
const decimal = (n) => (Number.isInteger(n) ? n.toFixed(1) : String(n));

// Sines and logarithms may differ in their last digit from one machine to
// another, so numbers are compared to nine digits, and the rest exactly.
function same(a, b, where = '') {
  if (typeof a === 'number' && typeof b === 'number') {
    const most = Math.max(1, Math.abs(a), Math.abs(b));
    assert.ok(Math.abs(a - b) <= 1e-9 * most, `${where}: ${a} and ${b}`);
  } else if (a && b && typeof a === 'object' && typeof b === 'object') {
    assert.deepEqual(Object.keys(a).sort(), Object.keys(b).sort(), where);
    for (const k of Object.keys(a)) same(a[k], b[k], `${where}.${k}`);
  } else {
    assert.equal(a, b, where);
  }
}

const names = fs.readdirSync(dir).filter((f) => f.endsWith('.json')).map((f) => f.slice(0, -5));
assert.equal(names.length, 12);

for (const name of names) {
  const file = path.join(dir, name);
  const times = doubles(`${file}.times`), values = doubles(`${file}.values`);
  const dart = JSON.parse(fs.readFileSync(`${file}.json`, 'utf8'));

  test(`${name}, after the fact`, () => {
    const mine = audit({ times, values });
    assert.deepEqual([...mine].map(verdict), dart.offline);
    same(mine.toJSON(), dart.audit);
    assert.equal(mine.report(), dart.report);
  });

  test(`${name}, live`, () => {
    const gate = new Gate();
    const live = [];
    for (let i = 0; i < times.length; i++) live.push(...gate.add(times[i], values[i]));
    live.push(...gate.close());
    assert.deepEqual(live.map(verdict), dart.live);
    same(gate.rules, dart.rules);
  });
}
