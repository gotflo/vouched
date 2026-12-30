// Runs the worker outside of a browser, on files as people have them.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import vm from 'node:vm';

const dist = new URL('../dist/', import.meta.url);
const read = (name) => fs.readFileSync(new URL(name, dist));

function open() {
  let answer;
  const self = { postMessage: (message) => (answer = message.answer) };
  const context = vm.createContext(Object.assign(self, { self, TextDecoder, console }));
  context.importScripts = (name) => vm.runInContext(read(name).toString(), context);
  vm.runInContext(read('worker.js').toString(), context);
  return (message) => {
    self.onmessage({ data: { id: 1, args: [], ...message } });
    return answer;
  };
}
const ask = open();
const file = (text, encoding = 'utf8') => ask({ ask: 'read', bytes: Buffer.from(text, encoding) });
const check = (column, ...args) => ask({ ask: 'check', column, args });
const names = (audit) => Array.from(audit.faults, (f) => `${f.why} ${f.count}`);

test('the armband: 0 is a question, then a code', () => {
  const table = ask({ ask: 'read', bytes: read('heart_rate.csv') });
  assert.deepEqual([...table.columns], ['armband', 'strap']);
  const before = check('armband');
  assert.equal(before.questions[0].about, 'zero');
  assert.equal(before.summary.mean.value.toFixed(1), '54.9');
  const after = check('armband', '--nothing', '0');
  assert.equal(after.summary.mean.value.toFixed(1), '63.8');
  assert.equal(after.questions.length, 0);
  // Each silence is named once.
  assert.deepEqual(names(after), ['placeholder 92', 'placeholder 20', 'placeholder 8']);
  assert.equal(after.times.length, 867);
  assert.equal(after.values.filter((v, i) => v === 0 && (after.kinds[i] & 7) === 3).length, 120);
});

test('the greenhouse: every kind of fault', () => {
  ask({ ask: 'read', bytes: read('greenhouse.csv') });
  assert.deepEqual(names(check('temperature (°C)')), ['spike 1', 'stuck 36', 'gap 0', 'placeholder 1']);
});

test('the same as the package for JavaScript', async () => {
  const { audit } = await import('../../packages/vouched_js/dist/index.mjs');
  const rows = read('heart_rate.csv').toString().trim().split('\n').slice(1).map((l) => l.split(',').map(Number));
  const there = audit(rows.map(([s, v]) => [Math.round(s * 1000), v]), { min: 20, max: 250 });
  ask({ ask: 'read', bytes: read('heart_rate.csv') });
  const here = check('armband', '--range', '20:250');
  assert.equal(here.summary.mean.value, there.summary().mean.value);
  assert.equal(here.good, [...there].filter((r) => r.quality === 'good').length);
});

test('a French spreadsheet, in the Windows alphabet', () => {
  let text = 'Date;Température\r\n';
  for (let i = 0; i < 60; i++) text += `${String(1 + (i % 28)).padStart(2, '0')}/${String(1 + Math.floor(i / 28)).padStart(2, '0')}/2026 08:00;${(20 + (i % 5) / 10).toFixed(1).replace('.', ',')}\r\n`;
  const table = file(text, 'latin1');
  assert.deepEqual([...table.columns], ['Température']);
  assert.equal(table.lines, 60);
});

test('UTF-16, as Excel writes it', () => {
  let text = '\ufefftime\tvalue\r\n';
  for (let i = 0; i < 40; i++) text += `2026-01-01 00:${String(i).padStart(2, '0')}\t${20 + (i % 3)}\r\n`;
  assert.deepEqual([...file(text, 'utf16le').columns], ['value']);
});

test('a date that can be read in two ways asks, then reads', () => {
  let text = 'date,value\n';
  for (let i = 1; i <= 12; i++) text += `0${1 + (i % 2)}/0${3}/2026 ${String(i).padStart(2, '0')}:00,${20 + i / 10}\n`;
  const { error } = file(text);
  assert.match(error, /--day-first.*--month-first/s);
  assert.equal(ask({ ask: 'read', args: ['--day-first'] }).lines, 12);
});

test('two sensors in one file: asks which one', () => {
  let text = 'time,sensor,value\n';
  for (let i = 0; i < 40; i++) for (const s of ['north', 'south']) text += `2026-01-01 00:${String(i).padStart(2, '0')},${s},${s === 'north' ? 10 : 30}\n`;
  assert.match(file(text).error, /told apart by the column "sensor": "north", "south"/);
  assert.equal(ask({ ask: 'read', args: ['--only', 'sensor=south'] }).lines, 40);
});

test('numbers alone, one per line', () => {
  const table = file(Array.from({ length: 50 }, (_, i) => (i === 25 ? 90 : 20 + (i % 4) / 10)).join('\n'));
  assert.equal(table.columns.length, 1);
  assert.deepEqual(names(check(table.columns[0])), ['spike 1']);
});

test('nothing to read is said, never thrown', () => {
  for (const text of ['', '\n\n', 'hello', 'a,b\nc,d\ne,f', '{"a":1}', '<html></html>']) {
    assert.equal(typeof file(text).error, 'string', JSON.stringify(text));
  }
});

test('the checked file is the one of the command', () => {
  ask({ ask: 'read', bytes: read('heart_rate.csv') });
  const { file: csv } = ask({ ask: 'flags', args: ['--column', 'armband', '--nothing', '0'] });
  const lines = csv.trim().split('\n');
  assert.equal(lines.length, 868);
  assert.match(lines[0], /^time,armband,armband flag,armband why$/);
  assert.equal(lines.filter((l) => l.endsWith(',4,placeholder code')).length, 120);
});
