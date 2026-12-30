import { decimalsOf, draw, familyOf, indexAt, scaleOf } from './chart.js';
import { moment, number, percent, span } from './numbers.js';
import { en, fr } from './words.js';

const $ = (id) => document.getElementById(id);
const calm = matchMedia('(prefers-reduced-motion: reduce)');
const LARGEST = 100e6;

const kept = (() => {
  try {
    return localStorage.getItem('language');
  } catch {
    return null;
  }
})();
let words = (kept ?? navigator.language ?? 'en').startsWith('fr') ? fr : en;

// What the person opened, what they said of it, and what came out.
const EMPTY = { min: null, max: null, codes: [], leave: 'sure', unit: '' };
let source = null;
let said = { ...EMPTY };
let table = null, column = null, series = null;
let view = null, scale = null, places = null;
let selected = null, settled = null;
let dismissed = new Set();
let tab = 'js';

// The checks run beside the page. A new file drops the one in progress.
let worker = null, asked = 0;
const waiting = new Map();

function fresh() {
  worker?.terminate();
  waiting.clear();
  worker = new Worker('worker.js');
  worker.onmessage = ({ data: { id, answer } }) => {
    waiting.get(id)?.(answer);
    waiting.delete(id);
  };
  worker.onerror = (e) => {
    e.preventDefault();
    for (const done of waiting.values()) done({ error: e.message, broken: true });
    waiting.clear();
  };
}

function ask(message, moved = []) {
  if (!worker || (message.ask === 'read' && waiting.size > 0)) fresh();
  return new Promise((done) => {
    waiting.set(++asked, done);
    worker.postMessage({ id: asked, ...message }, moved);
  });
}

const options = () => [
  ...(said.min !== null || said.max !== null ? ['--range', `${said.min ?? ''}:${said.max ?? ''}`] : []),
  ...said.codes.flatMap((c) => ['--nothing', String(c)]),
  ...(said.leave === 'sure' ? [] : ['--leave-out', said.leave]),
];

// Opening

async function open(next) {
  source = { args: [], ...next };
  said = { ...EMPTY, codes: [], unit: next.unit ?? '' };
  dismissed = new Set();
  settled = null;
  for (const id of ['heart', 'greenhouse', 'paste']) $(id).setAttribute('aria-pressed', String(next.id === id));
  if (next.id !== 'paste') {
    $('paster').hidden = true;
    $('paste').setAttribute('aria-expanded', 'false');
  }
  fill();
  await read();
}

async function read() {
  const mine = source;
  busy(words.reading);
  const bytes = mine.bytes.slice(0);
  const answer = await ask({ ask: 'read', bytes, args: mine.args }, [bytes]);
  if (mine !== source) return;
  if (answer.error) return trouble(answer);
  table = answer;
  column = answer.columns.includes(column) && mine.id === undefined ? column : answer.columns[0];
  if (!said.unit) said.unit = unitOf(column);
  fill();
  await check();
}

// "temperature (°C)" says its unit.
const unitOf = (title) => /[([]([^)\]\d]{1,8})[)\]]\s*$/.exec(title)?.[1] ?? '';

async function check() {
  const mine = source, asking = column, options_ = options();
  busy(words.checking(number(table.lines, 0, words)));
  const answer = await ask({ ask: 'check', column: asking, args: options_ });
  if (mine !== source || asking !== column || options_.join() !== options().join()) return;
  if (answer.error) return trouble(answer);
  const before = series?.source === mine && series.column === asking ? scale : null;
  const whole = { from: Infinity, to: -Infinity };
  for (const t of answer.times) {
    if (t < whole.from) whole.from = t;
    if (t > whole.to) whole.to = t;
  }
  series = {
    ...answer, source: mine, column: asking, whole,
    // A count from the start gives no date: it stays in 1970.
    counted: !table.utc && whole.from >= 0 && whole.to < 366 * 864e5,
  };
  series.decimals = decimalsOf(series);
  if (!before) view = whole;
  selected = null;
  $('trouble').hidden = true;
  $('checked').hidden = false;
  $('more').hidden = false;
  $('result').setAttribute('aria-busy', 'false');
  show(before);
}

function busy(text) {
  $('result').setAttribute('aria-busy', 'true');
  $('trouble').hidden = true;
  if (!series || series.source !== source) {
    $('extent').textContent = text;
    $('name').textContent = source.name();
  }
}

// What the file does not say, the person does.
function trouble({ error = '', broken, plain }) {
  // The number and the scale may still be on their way.
  cancelAnimationFrame(counting);
  cancelAnimationFrame(moving);
  const choices = [], flag = (f) => error.includes(f);
  let title = words.failed, text = plain ? words[plain] : broken ? words.broken : words.errors[error] ?? error;
  const choose = (args) => () => {
    source.args = [...source.args, ...args];
    read();
  };
  const offer = (list) => {
    for (const f of list) if (flag(f)) choices.push([words.choices[f], choose(f.split(' '))]);
  };
  let names = null;
  if (flag('-first') && flag('can be read in')) {
    title = words.asks.dates(/The date (.+?) can/.exec(error)?.[1] ?? '');
    offer(['--day-first', '--month-first', '--year-first']);
  } else if (flag('--clock')) {
    title = words.asks.clock(/Is (.+?) in /.exec(error)?.[1] ?? '');
    offer(['--clock hh:mm', '--clock mm:ss']);
  } else if (flag('--decimal')) {
    title = words.asks.decimal;
    offer(['--decimal ,', '--decimal .']);
  } else if (flag('--only')) {
    const title_ = /by the column "(.+?)": /.exec(error)?.[1] ?? '';
    title = words.asks.only(title_);
    const list = error.slice(error.indexOf('": ') + 3, error.indexOf('. Read one'));
    names = title_;
    for (const [, name] of list.matchAll(/"([^"]*)"/g)) choices.push([name, choose(['--only', `${title_}=${name}`])]);
    if (!list.endsWith('...')) names = null;
  } else if (flag('if it is a date')) {
    title = words.asks.epoch(/^Is (.+?) in "/.exec(error)?.[1] ?? '');
    const [, date, counts] = /Add --unit (\w+) if it is a date, or (.+?) if it/.exec(error);
    choices.push([words.aDate, choose(['--unit', date])]);
    for (const [, unit] of counts.matchAll(/--unit (\w+)/g)) choices.push([words.aCount[unit], choose(['--unit', unit])]);
  } else if (flag('--unit')) {
    title = words.asks.unit;
    for (const unit of ['us', 'ms', 's', 'min', 'h']) choices.push([words.choices[`--unit ${unit}`], choose(['--unit', unit])]);
  } else if (flag('--time')) {
    title = words.asks.time;
    const [, name, example] = /^"(.+)" looks like the time, but "(.+)" cannot be read/s.exec(error) ?? [];
    if (name) text = words.unread(name, example);
    choices.push([words.choices['--time none'], choose(['--time', 'none'])]);
  }
  if (choices.length > 0 && title !== words.asks.time) text = '';
  const english = text === error && words !== en;
  text = tidy(text);

  const box = $('trouble');
  const head = document.createElement('h2');
  head.textContent = title;
  box.replaceChildren(head);
  if (text) {
    const p = document.createElement('p');
    p.textContent = text;
    if (english) p.lang = 'en';
    box.append(p);
  }
  if (choices.length > 0) {
    const row = document.createElement('div');
    row.className = 'row';
    for (const [name, act] of choices) row.append(button(name, act));
    box.append(row);
  }
  if (names !== null) {
    const form = document.createElement('form'), input = document.createElement('input'), go = document.createElement('button');
    form.className = 'row';
    input.setAttribute('aria-label', words.another);
    input.placeholder = words.another;
    go.textContent = words.use;
    form.append(input, go);
    form.onsubmit = (e) => {
      e.preventDefault();
      if (input.value.trim()) choose(['--only', `${names}=${input.value.trim()}`])();
    };
    box.append(form);
  }
  broke = { error, broken, plain };
  series = null;
  box.hidden = false;
  $('question').hidden = true;
  $('checked').hidden = true;
  $('more').hidden = true;
  $('result').setAttribute('aria-busy', 'false');
}
let broke = null;

// The reader speaks to someone who types a command: its options have no place here.
function tidy(text) {
  return text
    .replace(/ \((?:"[^"]*"(?:, )?)+ could be it too: --time chooses\)/, '')
    .replace(' (--unit changes it)', '')
    .replace(/\. "[^"]*" only goes up: if it is the time, add --time .*$/s, '')
    .replace(/,? or name another column with --time/, '');
}

function button(name, act, main = false) {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = name;
  if (main) b.className = 'main';
  b.onclick = act;
  return b;
}

// Showing

const withUnit = (text, unit = said.unit) => (unit && text ? `${text}\u00a0${unit}` : text);
// A code is written as the sensor sends it: 7999, not 7,999.
const plain = (v) => number(v, Number.isInteger(v) ? 0 : Math.min(6, String(v).split('.')[1]?.length ?? 0), words).replaceAll(/[\s\u00a0\u202f]/g, '').replaceAll(words === en ? ',' : '\u0000', '');
const value = (v, more = 0) => withUnit(number(v, series.decimals + more, words));
const isCode = (why) => why === 'placeholder' || why === 'maybePlaceholder';
const faultValue = (f) => (f.value == null ? '' : isCode(f.why) ? plain(f.value) : value(f.value));
const spanText = (ms) => span(ms, words);

// Of several sensors in one file, the name of the one that was chosen.
function only() {
  const at = source.args.lastIndexOf('--only');
  return at < 0 ? null : source.args[at + 1].slice(source.args[at + 1].indexOf('=') + 1);
}

function show(before = null) {
  const { summary, impact, faults, count, whole } = series;
  const { mean } = summary;
  $('name').textContent = series.column === 'armband' && source.id === 'heart' ? words.text.armband
    : source.id === 'greenhouse' ? words.text.greenhouse
    : only() ?? (/^column \d+$/.test(series.column) ? source.name() : series.column);
  // Up to the end of the last reading, as the command counts it.
  const long = Date.parse(summary.to) - Date.parse(summary.from);
  $('extent').textContent = table.time === null
    ? `${words.readings(number(count, 0, words))}, ${words.timeless}`
    : `${[words.readings(number(count, 0, words)), long > 0 ? words.over(spanText(long)) : ''].filter(Boolean).join(' ')}, ${words.measured(percent(summary.coverage, words))}`;

  $('mean-name').textContent = mean.value == null ? words.tooLittle
    : mean.quality === 'suspect' ? words.doubtfulMean
    : mean.quality === 'unchecked' ? words.uncheckedMean : words.mean;
  count_($('mean'), mean.value);
  const raw = impact.mean.before;
  $('raw').textContent = raw != null && mean.value != null && value(raw) !== value(mean.value) ? words.raw(value(raw)) : '';

  $('chooser').hidden = table.columns.length < 2 || source.id === 'heart';
  $('column').replaceChildren(...table.columns.map((c) => new Option(c, c, false, c === column)));

  const tally = new Map();
  for (const f of faults) tally.set(f.why, (tally.get(f.why) ?? 0) + 1);
  const bits = [...tally].map(([why, n]) => {
    const s = document.createElement('span');
    s.className = `name ${familyOf(why)}`;
    s.textContent = words.counted(words.faults[why], number(n, 0, words));
    return s;
  });
  if (series.sight.spike) {
    const s = document.createElement('span');
    s.textContent = words.sight(withUnit(number(series.sight.spike, Math.max(0, 2 - Math.floor(Math.log10(series.sight.spike)) - 1), words)));
    bits.push(s);
  }
  $('tally').replaceChildren(...bits);
  $('chart').setAttribute('aria-label', words.describe($('name').textContent, bits.slice(0, tally.size).map((b) => b.textContent).join(', ') || (series.judged ? words.allGood : words.unjudged)[0]));
  // A count from the start is not a date of 1970.
  $('report').textContent = series.counted && whole.to < 864e5 ? series.report.replaceAll('1970-01-01T', '') : series.report;
  $('notes').replaceChildren(...table.notes.map((n) => {
    const li = document.createElement('li');
    li.textContent = tidy(n);
    return li;
  }));
  question();
  panel();
  code();
  paint(before);
}

// The number goes from the old mean to the new one, so that the eye sees the change.
let counting = 0;
function count_(output, to) {
  cancelAnimationFrame(counting);
  const from = output.at;
  output.at = to;
  const write = (v) => (output.textContent = v == null ? '' : value(v));
  if (to == null || from == null || calm.matches || output.of !== series.source) {
    output.of = series.source;
    return write(to);
  }
  const start = performance.now();
  const step = (now) => {
    const k = Math.min(1, (now - start) / 600);
    write(from + (to - from) * (1 - (1 - k) ** 3));
    if (k < 1) counting = requestAnimationFrame(step);
  };
  counting = requestAnimationFrame(step);
}

let moving = 0;
function paint(before = null) {
  cancelAnimationFrame(moving);
  if (!series) return;
  const to = scaleOf(series, view);
  const same = !before || (Math.abs(before[0] - to[0]) < 1e-9 && Math.abs(before[1] - to[1]) < 1e-9);
  if (same || calm.matches || series.count > 20000) {
    scale = to;
    return render();
  }
  const start = performance.now();
  const step = (now) => {
    const k = Math.min(1, Math.max(0, (now - start) / 650)), e = 1 - (1 - k) ** 3;
    scale = [before[0] + (to[0] - before[0]) * e, before[1] + (to[1] - before[1]) * e];
    render();
    if (k < 1) moving = requestAnimationFrame(step);
  };
  moving = requestAnimationFrame(step);
}

function render() {
  const box = $('plot-box').getBoundingClientRect();
  if (!series || box.width < 40) return;
  places = draw($('chart'), {
    series, view, scale, words, selected,
    size: { width: Math.round(box.width), height: Math.round(box.height) },
    valueText: faultValue, spanText,
  });
}

function panel() {
  const { faults, judged } = series, i = faults.indexOf(selected), n = faults.length;
  const near = view.from !== series.whole.from || view.to !== series.whole.to;
  $('previous').hidden = $('next').hidden = n === 0;
  $('whole').hidden = !near;
  const small = selected && selected.to - selected.from < (view.to - view.from) / 25;
  $('closer').hidden = !small || series.count < 400;
  if (!selected) {
    const [title, text] = n > 0 ? words.invitation : judged ? words.allGood : words.unjudged;
    $('fault').textContent = title;
    $('fault').className = '';
    $('why').textContent = text;
    return;
  }
  $('fault').textContent = `${words.faults[selected.why]}, ${moment(selected.at ?? selected.from, series.counted, words)}`;
  $('fault').className = `name ${familyOf(selected.why)}`;
  $('why').textContent = `${words.explain(selected, faultValue(selected), series, spanText)}${n > 1 ? ` ${words.place(number(i + 1, 0, words), number(n, 0, words))}.` : ''}`;
}

function select(fault) {
  selected = fault;
  if (fault) {
    const at = fault.at ?? fault.from;
    // Close to another fault, the view follows.
    if (at < view.from || at > view.to) {
      const half = (view.to - view.from) / 2;
      view = within(at - half, at + half);
      scale = scaleOf(series, view);
    }
  }
  panel();
  render();
}

function within(from, to) {
  const { whole } = series, size = Math.min(to - from, whole.to - whole.from);
  const start = Math.min(Math.max(from, whole.from), whole.to - size);
  return { from: start, to: start + size };
}

function step(by) {
  const { faults } = series, i = faults.indexOf(selected);
  if (i < 0) {
    // From the pointer's side: the first one in view.
    const seen = faults.filter((f) => f.to >= view.from && f.from <= view.to);
    return select(by > 0 ? seen[0] ?? faults[0] : seen.at(-1) ?? faults.at(-1));
  }
  select(faults[(i + by + faults.length) % faults.length]);
}

$('previous').onclick = () => step(-1);
$('next').onclick = () => step(1);
$('closer').onclick = () => {
  const from = selected.at ?? selected.from, long = (selected.at ?? selected.to) - from;
  const half = Math.max(long * 2, (series.cadence ?? 0) * 40, (view.to - view.from) / 60);
  view = within(from + long / 2 - half, from + long / 2 + half);
  panel();
  paint(scale);
};
$('whole').onclick = () => {
  view = series.whole;
  panel();
  paint(scale);
};

// Questions

const ORDER = ['zero', 'code', 'many_spikes', 'events'];

function question() {
  const list = series.questions.filter((q) => !dismissed.has(q.text));
  const rank = (q) => (ORDER.includes(q.about) ? ORDER.indexOf(q.about) : ORDER.length);
  const q = list.sort((a, b) => rank(a) - rank(b))[0];
  const box = $('question');
  box.className = 'question';
  // With a keyboard, the answer that was pressed gives its place to the next one.
  const held = $('answers').contains(document.activeElement);
  const answer = (...buttons) => {
    $('answers').replaceChildren(...buttons);
    if (held) buttons[0].focus();
  };
  if (settled) {
    const { mean } = series.summary, before = series.impact.mean.before;
    const after = mean.value == null ? null : value(mean.value);
    const strap = settled.kept ? null : strapMean();
    $('ask').textContent = after === null || before == null ? words.tooLittle
      : `${told(after, value(before))}${strap === null ? '' : ` ${words.strap(value(strap))}`}`;
    box.classList.add('settled');
    box.hidden = false;
    const { said: earlier, kept } = settled;
    answer(button(words.text.undo, () => {
      said = earlier;
      settled = null;
      if (kept) dismissed.delete(kept);
      fill();
      check();
    }));
    return;
  }
  box.hidden = !q;
  if (!q) {
    if (held) $('result').focus({ preventScroll: true });
    return;
  }
  const code = q.about === 'zero' ? 0 : q.about === 'code' ? Number.parseFloat(q.text.replaceAll(',', '')) : null;
  let n = 0;
  if (code !== null) for (const v of series.values) if (v === code) n++;
  const known = Object.hasOwn(words.questions, q.about) && q.about !== 'said';
  const { ask: text, yes, no } = known
    ? words.questions[q.about]({ times: words.times(number(n, 0, words)), code: plain(code ?? 0) })
    : words.questions.said(q);
  $('ask').textContent = text;
  const answers = [];
  if (yes) {
    answers.push(button(yes, () => {
      settled = { said, code, n };
      said = code === null ? { ...said, leave: 'marked' } : { ...said, codes: [...said.codes, code] };
      fill();
      check();
    }, true));
  }
  answers.push(button(no, () => {
    dismissed.add(q.text);
    // Such values are out until someone says that they are real.
    if (q.about !== 'code') return question();
    settled = { said, code, n, kept: q.text };
    said = { ...said, leave: 'nothing' };
    fill();
    check();
  }));
  answer(...answers);
}

// What the answer changed. Other errors may be out too: the code alone does not
// explain the change then.
function told(after, before) {
  if (settled.code === null) return words.marks(after, before);
  const codes = words.codes(plain(settled.code), settled.n);
  if (settled.kept) return words.kept(codes, after);
  const others = series.faults.some((f) => f.out && !['placeholder', 'missing', 'gap'].includes(f.why));
  return (others ? words.others : words.settled)(codes, after, before);
}

// In the example, a chest strap was worn at the same time: its mean, over the
// readings that count.
function strapMean() {
  if (source.id !== 'heart' || !source.strap) return null;
  let sum = 0, n = 0, f = 0;
  const out = series.faults.filter((x) => x.out && x.why !== 'gap');
  for (let i = 0; i < series.count; i++) {
    const t = series.times[i];
    while (f < out.length && out[f].to < t) f++;
    if (f < out.length && t >= out[f].from) continue;
    sum += source.strap[i];
    n++;
  }
  return n ? sum / n : null;
}

// Settings

function fill() {
  const written = (v) => (v === null ? '' : plain(v));
  $('min').value = written(said.min);
  $('max').value = written(said.max);
  $('codes').value = said.codes.map(written).join(words === fr ? ' ; ' : ', ');
  $('unit').value = said.unit;
  $('leave').value = said.leave;
  $('wrong').hidden = true;
}

// 12,5 and 12.5 are the same number.
function parse(text) {
  const t = text.trim().replaceAll(/[\u2212\u2013]/g, '-').replaceAll(/[\s\u00a0\u202f]/g, '');
  if (t === '') return null;
  if (!/^[+-]?(\d+([.,]\d*)?|[.,]\d+)(e[+-]?\d+)?$/i.test(t)) throw new RangeError(words.notNumber(text.trim()));
  return Number(t.replace(',', '.'));
}

function parseCodes(text) {
  // With a comma between two codes, or as a decimal sign: a space tells them apart.
  const parts = /;/.test(text) ? text.split(';') : text.split(/,\s+|\s+|,(?=[-+])/);
  return [...new Set(parts.filter((p) => p.trim()).map(parse))];
}

let pause = 0;
$('settings').oninput = (e) => {
  clearTimeout(pause);
  if (e.target.id === 'unit') {
    said.unit = $('unit').value.trim();
    if (series) show();
    return;
  }
  pause = setTimeout(apply, e.target.id === 'leave' ? 0 : 450);
};
$('settings').onsubmit = (e) => {
  e.preventDefault();
  clearTimeout(pause);
  apply();
};
$('settings').onreset = (e) => {
  e.preventDefault();
  clearTimeout(pause);
  said = { ...EMPTY, codes: [], unit: source.unit ?? unitOf(column) };
  settled = null;
  dismissed = new Set();
  view = series?.whole ?? view;
  fill();
  check();
};

function apply() {
  const wrong = $('wrong');
  try {
    const next = { ...said, min: parse($('min').value), max: parse($('max').value), codes: parseCodes($('codes').value), leave: $('leave').value };
    if (next.min !== null && next.max !== null && next.min >= next.max) throw new RangeError(words.crossed);
    wrong.hidden = true;
    if (JSON.stringify(next) === JSON.stringify(said)) return;
    said = next;
    settled = null;
    check();
  } catch (e) {
    if (!(e instanceof RangeError)) throw e;
    wrong.textContent = e.message;
    wrong.hidden = false;
  }
}

$('column').onchange = () => {
  column = $('column').value;
  said = { ...EMPTY, codes: [], unit: unitOf(column) };
  settled = null;
  dismissed = new Set();
  fill();
  check();
};

// Code

const TABS = ['js', 'dart', 'flutter', 'command'];

function code() {
  const name = column, quote = (t) => `'${t.replaceAll('\\', '\\\\').replaceAll("'", "\\'").replaceAll('$', tab === 'js' ? '$' : '\\$')}'`;
  const list = (open_, close) => {
    const parts = [`source: ${quote(name)}`];
    if (said.min !== null) parts.push(`min: ${said.min}`);
    if (said.max !== null) parts.push(`max: ${said.max}`);
    if (said.codes.length) parts.push(`placeholders: ${open_}${said.codes.join(', ')}${close}`);
    if (said.leave !== 'sure') parts.push(`leaveOut: ${tab === 'js' ? `'${said.leave}'` : `LeaveOut.${said.leave}`}`);
    return parts;
  };
  const call = (start, parts, end) => {
    const one = `${start}${parts.join(', ')}${end}`;
    return one.length <= 64 ? one : `${start}\n${parts.map((p) => `  ${p},`).join('\n')}\n${end}`;
  };
  // Between double quotes, a shell would read $x as a variable.
  const shell = (t) => (/^[\w./:-]+$/.test(t) ? t : /[$`\\]/.test(t) && !t.includes("'") ? `'${t}'` : `"${t.replaceAll('"', '\\"')}"`);
  const text = {
    js: () => `// npm install @gotflo/vouched\nimport { audit } from '@gotflo/vouched';\n\n// ${words.samplesJs}\n${call('const result = audit(samples, { ', list('[', ']'), ' });').replace('{ \n', '{\n').replace('\n });', '\n});')}\nconsole.log(result.report());`,
    dart: () => `// dart pub add vouched\nimport 'package:vouched/vouched.dart';\n\n// ${words.samplesDart}\n${call('final audit = Audit.of(', ['samples', ...list('{', '}')], ');')}\nprint(audit.report());`,
    flutter: () => `// flutter pub add vouched_chart\nimport 'package:vouched_chart/vouched_chart.dart';\n\n// ${words.samplesDart}\n${call('final audit = Audit.of(', ['samples', ...list('{', '}')], ');')}\nVouchedChart(audit${said.unit ? `, unit: ${quote(said.unit)}` : ''})`,
    command: () => `# dart pub global activate vouched\n${['vouched', shell(source.file), ...source.args.map(shell), ...(table.columns.length > 1 ? ['--column', shell(name)] : []), ...options().map(shell)].join(' ')}`,
  }[tab]();
  $('code').textContent = text;
  for (const t of TABS) {
    const b = $(`tab-${t}`), on = t === tab;
    b.setAttribute('aria-selected', String(on));
    b.tabIndex = on ? 0 : -1;
  }
  $('code').setAttribute('aria-labelledby', `tab-${tab}`);
}

for (const t of TABS) {
  $(`tab-${t}`).onclick = () => {
    tab = t;
    code();
  };
  $(`tab-${t}`).onkeydown = (e) => {
    const by = { ArrowRight: 1, ArrowLeft: -1 }[e.key];
    if (!by) return;
    e.preventDefault();
    tab = TABS[(TABS.indexOf(t) + by + TABS.length) % TABS.length];
    code();
    $(`tab-${tab}`).focus();
  };
}

$('copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText($('code').textContent);
    $('copy').textContent = words.text.copied;
    setTimeout(() => ($('copy').textContent = words.text.copy), 1600);
  } catch {
    getSelection().selectAllChildren($('code'));
  }
};

$('download').onclick = async () => {
  $('download').disabled = true;
  const answer = await ask({ ask: 'flags', args: [...source.args, '--column', column, ...options()] });
  $('download').disabled = false;
  if (answer.error) return trouble(answer);
  const link = document.createElement('a');
  link.href = URL.createObjectURL(new Blob([answer.file], { type: 'text/csv' }));
  link.download = `${source.file.replace(/\.[^.]*$/, '')}_checked.csv`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
};

// Pointer

const inside = (e) => {
  const box = $('chart').getBoundingClientRect();
  return { x: e.clientX - box.left, y: e.clientY - box.top };
};

function nearest({ x, y }) {
  let best = null, least = 18;
  for (const p of places?.places ?? []) {
    const dx = Math.max(0, p.left - x, x - p.right), dy = p.band ? 0 : Math.abs(p.y - y);
    const far = p.band ? dx + 0.5 : Math.hypot(dx, dy);
    if (far < least) [best, least] = [p.fault, far];
  }
  return best;
}

$('chart').onclick = (e) => {
  if (series) select(nearest(inside(e)));
};
$('chart').onpointermove = (e) => {
  const tip = $('pointer');
  if (!series || !places || e.pointerType === 'touch') return;
  const at = inside(e), { plot } = places;
  if (at.x < plot.left || at.x > plot.right) return (tip.hidden = true);
  const t = places.timeAt(at.x), { times, values, kinds } = series;
  let i = Math.min(times.length - 1, indexAt(times, t));
  if (i > 0 && t - times[i - 1] < times[i] - t) i--;
  const fault = (kinds[i] & 7) > 1 ? series.faults.find((f) => f.why !== 'gap' && f.from <= times[i] && f.to >= times[i]) : null;
  const v = values[i];
  tip.textContent = [Number.isFinite(v) ? withUnit(number(v, series.decimals, words)) : '', fault ? words.faults[fault.why] : '', moment(times[i], series.counted, words)].filter(Boolean).join(', ');
  tip.hidden = false;
  const width = $('plot-box').clientWidth, half = tip.offsetWidth / 2;
  tip.style.transform = `translate(${Math.min(width - 2 * half, Math.max(0, places.xOf(times[i]) - half))}px, 0)`;
  $('chart').classList.toggle('over', nearest(at) !== null);
};
$('chart').onpointerleave = () => ($('pointer').hidden = true);

let resized = 0;
new ResizeObserver(() => {
  cancelAnimationFrame(resized);
  resized = requestAnimationFrame(render);
}).observe($('plot-box'));
document.fonts?.ready.then(render);

// Where the numbers come from

const example = async (id, file, unit) => {
  const answer = await fetch(file);
  if (!answer.ok) return;
  const bytes = await answer.arrayBuffer();
  const strap = id === 'heart' ? new TextDecoder().decode(bytes).trim().split('\n').slice(1).map((l) => Number(l.split(',')[2])) : null;
  await open({ id, file, unit, bytes, strap, name: () => words.text[id] });
};
$('heart').onclick = () => example('heart', 'heart_rate.csv', 'bpm');
$('greenhouse').onclick = () => example('greenhouse', 'greenhouse.csv');

async function take(file) {
  if (!file) return;
  const fail = (plain) => {
    source = { args: [], file: file.name, name: () => file.name };
    for (const id of ['heart', 'greenhouse', 'paste']) $(id).setAttribute('aria-pressed', 'false');
    trouble({ plain });
  };
  if (file.size > LARGEST) return fail('tooBig');
  const bytes = await file.arrayBuffer();
  const start = new Uint8Array(bytes, 0, Math.min(4000, bytes.byteLength));
  if (start[0] === 0x50 && start[1] === 0x4b) return fail('excel');
  const wide = (start[0] === 0xff && start[1] === 0xfe) || (start[0] === 0xfe && start[1] === 0xff);
  if (!wide && start.includes(0)) return fail('notText');
  await open({ file: file.name, bytes, name: () => file.name });
  $('result').scrollIntoView({ behavior: calm.matches ? 'auto' : 'smooth', block: 'nearest' });
}
$('file').onchange = () => {
  take($('file').files[0]);
  // The same file can be opened again after a change.
  $('file').value = '';
};

$('paste').onclick = () => {
  const paster = $('paster');
  paster.hidden = !paster.hidden;
  $('paste').setAttribute('aria-expanded', String(!paster.hidden));
  if (!paster.hidden) $('pasted').focus();
};
$('pasted').placeholder = '2026-05-04 08:00, 21.4\n2026-05-04 08:10, 21.6\n2026-05-04 08:20, -999';
$('paster').onsubmit = (e) => {
  e.preventDefault();
  if (!$('pasted').value.trim()) return $('pasted').focus();
  open({ id: 'paste', file: 'readings.csv', bytes: new TextEncoder().encode($('pasted').value).buffer, name: () => words.text.pasted });
};

let over = 0;
const holdsFile = (e) => e.dataTransfer?.types.includes('Files');
addEventListener('dragenter', (e) => {
  if (holdsFile(e) && ++over) $('dropping').hidden = false;
});
addEventListener('dragleave', (e) => {
  if (holdsFile(e) && --over <= 0) $('dropping').hidden = true;
});
addEventListener('dragover', (e) => {
  if (holdsFile(e)) e.preventDefault();
});
addEventListener('drop', (e) => {
  if (!holdsFile(e)) return;
  e.preventDefault();
  over = 0;
  $('dropping').hidden = true;
  take(e.dataTransfer.files[0]);
});

// Words

function speak() {
  document.documentElement.lang = words.lang;
  document.title = `vouched${words === en ? '' : '\u00a0'}: ${words === en ? 'can you trust this sensor?' : words.text.title.toLowerCase()}`;
  for (const node of document.querySelectorAll('[data-t]')) node.textContent = words.text[node.dataset.t];
  $('language').textContent = words.other;
  $('language').lang = words === en ? 'fr' : 'en';
}
$('language').onclick = () => {
  words = words === en ? fr : en;
  try {
    localStorage.setItem('language', words.lang);
  } catch {
    // Without storage, the choice lasts as long as the page.
  }
  speak();
  fill();
  if (series) show();
  else if (!$('trouble').hidden && broke) trouble(broke);
};

speak();
$('heart').click();
