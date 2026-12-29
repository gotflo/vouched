import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import { Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import test from 'node:test';
import { inspect } from 'node:util';

import * as vouched from '@gotflo/vouched';

const { adjustRules, audit, Gate } = vouched;
const start = Date.UTC(2026, 2, 1, 8);

// One value a minute, a glitch, 20 minutes of silence, and a code.
const samples = [];
for (let i = 0; i < 120; i++) {
  if (i >= 60 && i < 80) continue;
  samples.push([start + i * 60_000, i === 30 ? 37.2 : i === 95 ? -127 : 20.5 + (i % 4) * 0.1]);
}

// The same thermometer, one value a minute and nothing wrong.
const series = (n) => Array.from({ length: n }, (_, i) => [start + i * 60_000, 20.5 + (i % 4) * 0.1]);

test('a value has its verdict, and what was refused is null', () => {
  const a = audit(samples);
  assert.equal(a.length, 100);
  assert.deepEqual(a.at(30), {
    time: new Date(start + 30 * 60_000), value: null, raw: 37.2, quality: 'refused', reasons: ['spike'], qartod: 4,
  });
  const code = a.at(75);
  assert.equal(code.value, null);
  assert.equal(code.raw, -127);
  assert.deepEqual(code.reasons, ['placeholder']);
  assert.equal(a.at(60).silence, 21 * 60_000);
  assert.deepEqual(a.at(-1), a.at(99));
  assert.equal(a.at(100), undefined);
  assert.deepEqual([...a].map((r) => r.qartod), [...a.qartod]);
});

test('the results leave out what was found', () => {
  const a = audit(samples);
  const all = a.summary();
  assert.equal(all.mean.value.toFixed(2), '20.65');
  assert.equal(all.coverage.toFixed(2), '0.82');
  assert.ok(all.from instanceof Date);
  assert.deepEqual(a.counts, { spike: 1, placeholder: 1 });
  assert.deepEqual(a.episodes.map((e) => e.what), ['spike', 'gap', 'placeholder']);
  assert.equal(a.sight.gap, 150_000);
  assert.equal(a.toReview()[0].impact.highest.before, 37.2);
  assert.ok(a.impact().changes.includes('highest: 20.8 instead of 37.2'));
  assert.equal(a.windows(3_600_000).length, 2);
  assert.equal(a.summary({ from: new Date(start), to: '2026-03-01T08:30:00Z' }).seen, 30);
  assert.equal(`${a}`, a.report());
  assert.equal(JSON.parse(JSON.stringify(a)).samples, 100);
});

test('samples come in every usual form', () => {
  const report = audit(samples).report();
  const forms = [
    samples.map(([time, value]) => ({ time, value })),
    samples.map(([time, value]) => [new Date(time), value]),
    samples.map(([time, value]) => [new Date(time).toISOString(), value]),
    new Map(samples),
    { times: samples.map((s) => s[0]), values: Float32Array.from(samples, (s) => s[1]) },
  ];
  for (const form of forms.slice(0, 4)) assert.equal(audit(form).report(), report);
  assert.equal(audit(forms[4]).length, 100);
  assert.deepEqual(audit([[start, null], [start + 1000, undefined]]).at(1).reasons, ['missing']);
  assert.equal(audit([]).report(), 'No sample.');
});

test('a mistake is named, and nothing passes for good in silence', () => {
  const wrong = [
    [() => audit([[start, '21.5']]), TypeError, /Sample 0: "21.5" is not a number/],
    [() => audit([['yesterday', 2]]), TypeError, /"yesterday" is not a time/],
    [() => audit([['12', 2]]), TypeError, /"12" is not a time/],
    [() => audit([['03/04/2026', 2]]), TypeError, /is not a time/],
    [() => audit([[start, 10n]]), TypeError, /10n is not a number/],
    [() => audit([[NaN, 2]]), TypeError, /is not a time/],
    [() => audit([5]), TypeError, /give \[time, value\]/],
    [() => audit(null), TypeError, /list/],
    [() => audit({ times: [1], values: [] }), RangeError, /one time per value/],
    [() => audit({ times: new Set([1]), values: new Set([1]) }), TypeError, /must be arrays/],
    [() => audit(samples, { minimum: 3 }), TypeError, /Unknown option "minimum"/],
    [() => audit(samples, { min: '3' }), TypeError, /min: "3" is not a number/],
    [() => audit(samples, { max: Infinity }), TypeError, /finite number/],
    [() => audit(samples, { placeholders: -127 }), TypeError, /list of numbers/],
    [() => audit(samples, { rules: '{}' }), TypeError, /JSON\.parse/],
    [() => audit(samples, { rules: {}, min: 3 }), TypeError, /min was given with rules/],
    [() => new Gate({ rules: {}, warmUp: 100 }), TypeError, /no use with rules/],
    [() => adjustRules({}, { stuckAfter: 2.5 }), TypeError, /whole number/],
    [() => adjustRules({}, { cadence: 0 }), RangeError, /cadence: give milliseconds, more than 0/],
    [() => audit(samples, { rules: { max: '30' } }), RangeError, /"max" cannot be the text "30"/],
    [() => audit(samples, { min: 5, max: 1 }), RangeError, /larger than max/],
    [() => audit(samples, { rules: { spyke: 1 } }), RangeError, /"spyke" is not known/],
    [() => audit([]).summary(), RangeError, /no sample/],
    [() => audit(samples).windows(0), RangeError, /size: give milliseconds, more than 0/],
    [() => audit(samples).windows(1), RangeError, /The size is in milliseconds/],
    [() => audit(samples).windows(60_000, { coverage: 1 }), TypeError, /Unknown option "coverage"/],
    [() => audit(samples).summary({ form: start }), TypeError, /Unknown option "form"/],
    [() => audit(samples).toReview({ size: 1 }), TypeError, /Unknown option "size"/],
    [() => new Gate({ warmUp: 3 }), RangeError, /^warmUp/],
    [() => new Gate({ onLearned: 3 }), TypeError, /onLearned/],
    [() => new Gate().add('later', 3), TypeError, /is not a time/],
  ];
  for (const [f, name, message] of wrong) assert.throws(f, { name: name.name, message });
});

test('an ISO string is read as JavaScript reads it', () => {
  for (const text of ['2026-03-01', '2026-03-01T08:30Z', '2026-03-01T08:30:15.250+01:00', '2026-03-01T08:30:15']) {
    assert.equal(audit([[text, 2]]).at(0).time.getTime(), Date.parse(text));
  }
});

test('one value far too large does not hide the others', () => {
  const v = Array.from({ length: 400 }, (_, i) => Math.round(2000 + 20 * Math.sin(i / 60) + (i * 7) % 5) / 100);
  v[100] = 2147483647;
  v[300] += 15;
  const a = audit(v.map((value, i) => [start + i * 60_000, value]));
  assert.deepEqual(a.at(100).reasons, ['spike']);
  assert.deepEqual(a.at(300).reasons, ['spike']);
  assert.equal(a.summary().mean.value.toFixed(0), '20');
});

test('leaveOut decides what leaves the results, and is kept with the rules', () => {
  const top = (leaveOut) => audit(samples, { leaveOut }).summary().max.value;
  assert.equal(top('nothing'), 37.2);
  assert.ok(top('sure') < 25);
  const { rules } = audit(samples, { leaveOut: 'nothing' });
  assert.equal(rules.leave_out, 'nothing');
  assert.equal(audit(samples, { rules }).at(30).value, 37.2);
  assert.equal(audit(samples, { rules, leaveOut: 'sure' }).at(30).value, null);
  assert.equal(adjustRules(rules, { leaveOut: 'marked' }).leave_out, 'marked');
  const gate = new Gate({ rules });
  const live = [...samples.flatMap(([t, v]) => gate.add(t, v)), ...gate.close()];
  assert.equal(live.find((r) => r.raw === 37.2).value, 37.2);
  assert.throws(() => audit(samples, { leaveOut: 'all' }), /not one of nothing, sure, marked/);
});

test('rules are kept as text, adjusted, and given back', () => {
  const learned = JSON.parse(JSON.stringify(audit(samples).rules));
  assert.equal(audit(samples, { rules: learned }).at(30).quality, 'refused');
  const mine = adjustRules(learned, { min: -20, max: 30, stuckAfter: 9 });
  assert.equal(mine.max, 30);
  assert.equal(mine.stuck_after, 9);
  assert.equal(learned.max, undefined);
  assert.deepEqual(audit(samples, { rules: mine }).at(30).reasons, ['outOfRange']);
  assert.throws(() => adjustRules(learned, { maximum: 3 }), /Unknown option/);
});

test('a code to add does not take away those already learned', () => {
  const learned = audit(series(400).map(([t, v], i) => [t, i % 40 === 7 ? -127 : v])).rules;
  assert.deepEqual(learned.placeholders, [-127]);
  assert.deepEqual(adjustRules(learned, { placeholders: [-999] }).placeholders.sort(), [-127, -999]);
  assert.deepEqual(adjustRules(learned, { max: 50 }).placeholders, [-127]);
});

test('a mean moved by one doubtful value says so', () => {
  const samples = series(400);
  samples[200][1] = 500;
  samples[201][1] = 900;
  const { mean } = audit(samples).summary();
  assert.equal(mean.quality, 'suspect');
  assert.deepEqual(mean.reasons, ['spike']);
});

test('a day that does not exist, or seconds, are not taken for a time', () => {
  for (const day of ['2026-02-30', '2025-02-29', '2026-04-31T08:00']) {
    assert.throws(() => audit([[day, 1]]), /is not a time/, day);
  }
  assert.equal(audit([['2028-02-29', 1]]).at(0).time.toISOString(), '2028-02-29T00:00:00.000Z');
  const seconds = 1_772_352_000;
  assert.throws(() => audit([[seconds, 1]]), /looks like seconds/);
  assert.throws(() => audit({ times: [seconds], values: [1] }), /looks like seconds/);
  assert.throws(() => new Gate().add(seconds, 1), /looks like seconds/);
  // A clock that starts at zero is fine.
  assert.equal(audit([[0, 1], [1000, 2]]).length, 2);
});

test('console.log shows the report', () => {
  const result = audit(series(60));
  assert.equal(inspect(result), result.report());
});

test('live, three samples late, and nothing is lost', async () => {
  const learned = audit(samples).rules;
  const gate = new Gate({ rules: learned });
  assert.equal(gate.add(...samples[0]).length + gate.add(...samples[1]).length, 0);
  assert.equal(gate.isSilent(samples[1][0] + 60_000), false);
  assert.equal(gate.tick(samples[1][0] + 600_000).length, 2);

  async function* stream() {
    yield* samples;
  }
  const found = [];
  for await (const r of new Gate({ rules: learned }).follow(stream())) found.push(r);
  assert.equal(found.length, 100);
  assert.deepEqual(found.filter((r) => r.quality !== 'good').map((r) => r.raw), [37.2, -127]);

  const piped = [];
  await pipeline(Readable.from(samples), new Gate({ rules: learned }).follow, async (readings) => {
    for await (const r of readings) piped.push(r);
  });
  assert.deepEqual(piped, found);
});

test('a gate says when it has learned', () => {
  const learned = [];
  const gate = new Gate({ source: 'a', onLearned: (rules) => learned.push(rules.cadence_s) });
  for (let i = 0; i < 100; i++) gate.add(start + i * 1000, 20 + (i % 7) * 0.1);
  assert.equal(learned[0], 1);
});

test('nothing is left in the program that loads it', () => {
  assert.equal('__vouched' in globalThis, false);
  const met = [];
  for (const name in function () {}) met.push(name);
  assert.deepEqual(met, []);
  const required = createRequire(import.meta.url)('@gotflo/vouched');
  assert.deepEqual(Object.keys(required).sort(), Object.keys(vouched).sort());
  assert.equal(required.audit(samples).report(), audit(samples).report());
});
