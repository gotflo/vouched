import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import { number, timeMarks } from '../site/numbers.js';
import { en, fr } from '../site/words.js';

const shape = (o) => (o && typeof o === 'object' && !Array.isArray(o) ? Object.fromEntries(Object.keys(o).sort().map((k) => [k, shape(o[k])])) : typeof o);

test('both languages say the same things', () => {
  // The messages of the reader are in English already.
  const { errors: _, ...a } = en, { errors: __, ...b } = fr;
  assert.deepEqual(shape(a), shape(b));
});

test('the page holds the English words, for those who come without a script', () => {
  const page = fs.readFileSync(new URL('../site/index.html', import.meta.url), 'utf8');
  const marked = [...page.matchAll(/data-t="(\w+)"[^>]*>([^<]*)</g)];
  assert.ok(marked.length > 30);
  for (const [, key, text] of marked) assert.equal(text, en.text[key], key);
});

test('numbers are written as each language does', () => {
  assert.equal(number(1234.5, 1, en), '1,234.5');
  assert.equal(number(1234.5, 1, fr).replace(/\s/g, ' '), '1 234,5');
});

test('time marks never crowd', () => {
  const measure = (t) => t.length * 7;
  for (const span of [5e3, 6e5, 36e5, 864e5, 3e9, 4e11]) {
    for (const width of [230, 600, 1100]) {
      const from = Date.UTC(2026, 0, 3, 7, 11), marks = timeMarks(from, from + span, width, measure, false, fr);
      assert.ok(marks.length >= 1, `${span} on ${width}`);
      for (let i = 1; i < marks.length; i++) {
        const gap = ((marks[i].at - marks[i - 1].at) / span) * width;
        assert.ok(gap >= (measure(marks[i].text) + measure(marks[i - 1].text)) / 2, `${span} on ${width}: ${marks[i - 1].text} ${marks[i].text}`);
      }
    }
  }
});
