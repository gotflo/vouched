const DAY = 864e5;

// Date.parse also takes "12" or "03/04/2026", and each engine reads them its own way.
const ISO = /^\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:Z|[+-]\d{2}:?\d{2})?)?$/;

// How a wrong value is named in a message. JSON.stringify alone throws on a BigInt.
function show(value) {
  if (typeof value === 'bigint') return `${value}n`;
  if (typeof value === 'string' || Array.isArray(value)) {
    try {
      return JSON.stringify(value);
    } catch {
      return String(value);
    }
  }
  return String(value);
}

// Date.parse turns February 30 into March 2 without a word.
function inMonth(iso) {
  const [year, month, day] = iso.slice(0, 10).split('-').map(Number);
  return day <= new Date(Date.UTC(year, month, 0)).getUTCDate();
}

// Seconds pass for a day of January 1970, and every duration comes out a thousand times too short.
function first(time) {
  if (typeof time === 'number' && time >= 1e9 && time < 1e10) {
    throw new RangeError(`${time} looks like seconds. Give milliseconds since 1970: multiply by 1000.`);
  }
}

function milliseconds(time, where) {
  const ms = time instanceof Date ? time.getTime()
    : typeof time === 'number' ? time
    : typeof time === 'string' && ISO.test(time) && inMonth(time) ? Date.parse(time)
    : NaN;
  // The dates JavaScript itself can hold.
  if (!(Math.abs(ms) <= 1e8 * DAY)) {
    throw new TypeError(`${where}: ${show(time)} is not a time. Give a Date, milliseconds since 1970, or an ISO string.`);
  }
  return ms;
}

function number(value, where) {
  if (value === null || value === undefined) return NaN;
  // "21.5" read from a file would pass for a number in many places, not here.
  if (typeof value !== 'number') {
    throw new TypeError(`${where}: ${show(value)} is not a number. Give a number, or null when there is none.`);
  }
  return value;
}

function columns(samples) {
  if (samples && samples.times && samples.values) {
    const { times, values } = samples;
    // Without a length, Float64Array.from would read nothing and say nothing.
    if (typeof times.length !== 'number' || typeof values.length !== 'number') {
      throw new TypeError('times and values must be arrays, or typed arrays.');
    }
    if (times.length !== values.length) throw new RangeError('There must be one time per value.');
    first(times[0]);
    return [
      Float64Array.from(times, (t, i) => milliseconds(t, `Time ${i}`)),
      Float64Array.from(values, (v, i) => number(v, `Value ${i}`)),
    ];
  }
  if (samples === null || typeof samples !== 'object' || !(Symbol.iterator in samples)) {
    throw new TypeError('Give a list of [time, value] pairs, or { times, values }.');
  }
  const times = [], values = [];
  let i = 0;
  for (const sample of samples) {
    const [time, value] = pair(sample, `Sample ${i}`);
    if (i === 0) first(time);
    times.push(milliseconds(time, `Sample ${i}`));
    values.push(number(value, `Sample ${i}`));
    i++;
  }
  return [Float64Array.from(times), Float64Array.from(values)];
}

function pair(sample, where) {
  if (Array.isArray(sample)) return sample;
  if (sample && typeof sample === 'object' && 'time' in sample) return [sample.time, sample.value];
  throw new TypeError(`${where}: give [time, value], or { time, value }.`);
}

const KNOWN = ['source', 'min', 'max', 'placeholders', 'leaveOut', 'rules'];
const CHANGES = ['cadence', 'gap', 'min', 'max', 'placeholders', 'doubtful', 'stuckAfter', 'leaveOut'];
const LEAVE_OUT = ['nothing', 'sure', 'marked'];
const LISTS = ['placeholders', 'doubtful'];
const WHOLE = ['stuckAfter', 'warmUp'];
const DURATIONS = ['cadence', 'gap', 'size', 'window'];

// A name misspelled would leave a check off without a word.
function named(given, known) {
  if (given === undefined || given === null) return {};
  if (typeof given !== 'object' || Array.isArray(given)) {
    throw new TypeError(`Give the options as an object. Known: ${known.join(', ')}.`);
  }
  for (const name of Object.keys(given)) {
    if (!known.includes(name)) throw new TypeError(`Unknown option "${name}". Known: ${known.join(', ')}.`);
  }
  return given;
}

function only(given, known) {
  const options = named(given, known);
  const kept = {};
  for (const name of known) {
    const value = options[name];
    if (value === undefined || value === null) continue;
    kept[name] = LISTS.includes(name) ? list(name, value)
      : name === 'rules' ? text(value)
      : name === 'source' ? String(value)
      : name === 'onLearned' ? value
      : name === 'leaveOut' ? oneOf(LEAVE_OUT, name, value)
      : setting(name, value);
  }
  // With rules, nothing is learned: a limit given beside them would be dropped without a word.
  if ('rules' in kept) {
    for (const name of ['min', 'max', 'placeholders']) {
      if (name in kept) throw new TypeError(`${name} was given with rules. Put it in them first: adjustRules(rules, { ${name} }).`);
    }
    for (const name of ['warmUp', 'onLearned']) {
      if (name in kept) throw new TypeError(`${name} has no use with rules: nothing is learned then.`);
    }
  }
  return kept;
}

function oneOf(words, name, value) {
  if (!words.includes(value)) throw new TypeError(`${name}: ${show(value)} is not one of ${words.join(', ')}.`);
  return value;
}

function setting(name, value) {
  if (typeof value !== 'number' || Number.isNaN(value)) {
    throw new TypeError(`${name}: ${show(value)} is not a number.`);
  }
  const whole = WHOLE.includes(name);
  if (!Number.isFinite(value) || (whole && !Number.isInteger(value))) {
    throw new TypeError(`${name}: give a ${whole ? 'whole' : 'finite'} number, not ${value}.`);
  }
  if (DURATIONS.includes(name) && value <= 0) {
    throw new RangeError(`${name}: give milliseconds, more than 0, not ${value}.`);
  }
  return value;
}

function list(name, value) {
  if (typeof value !== 'object' || !(Symbol.iterator in value)) {
    throw new TypeError(`${name}: give a list of numbers, such as [-127].`);
  }
  return Array.from(value, (v) => setting(name, v));
}

// Rules cross as text. A text given in their place would be quoted a second time.
function text(rules) {
  if (rules === null || typeof rules !== 'object' || Array.isArray(rules)) {
    throw new TypeError('rules: give the object that result.rules holds. A saved text goes through JSON.parse first.');
  }
  return JSON.stringify(rules);
}

// What Dart throws, with its message, as an error of this language.
function ask(f) {
  try {
    return f();
  } catch (e) {
    if (e instanceof TypeError || !('dartException' in Object(e))) throw e;
    const message = String(e.dartException)
      .replace(/^(Invalid argument\(s\)|Bad state|FormatException): /, '')
      .replace(/^(RangeError|Invalid argument) \((\w+)\): /, '$2: ');
    throw new RangeError(message);
  }
}

const dates = (key, value) =>
  (key === 'from' || key === 'to' || key === 'time') && typeof value === 'string' ? new Date(value) : value;
const revive = (json) => JSON.parse(json, dates);

function reading(r) {
  const out = {
    time: new Date(r.time),
    value: r.value ?? null,
    raw: r.raw ?? null,
    quality: r.quality,
    reasons: [...r.reasons],
    qartod: r.qartod,
  };
  if (r.silence != null) out.silence = r.silence;
  return out;
}

const edge = (time, name) => (time === undefined || time === null ? null : milliseconds(time, name));

class Audit {
  #dart;
  #kept = new Map();

  constructor(dart) {
    this.#dart = dart;
  }

  // Worked out once, when it is first asked for.
  #once(name, make) {
    if (!this.#kept.has(name)) this.#kept.set(name, ask(make));
    return this.#kept.get(name);
  }

  get length() {
    return this.#dart.length();
  }

  at(i) {
    const n = this.length, place = Math.trunc(i) || 0;
    const from = place < 0 ? place + n : place;
    return from >= 0 && from < n ? reading(this.#dart.at(from)) : undefined;
  }

  *[Symbol.iterator]() {
    const n = this.length;
    for (let i = 0; i < n; i++) yield reading(this.#dart.at(i));
  }

  get qartod() {
    return this.#once('qartod', () => this.#dart.qartod());
  }

  get counts() {
    return this.#once('counts', () => JSON.parse(this.#dart.counts()));
  }

  get episodes() {
    return this.#once('episodes', () => revive(this.#dart.episodes()));
  }

  get excursions() {
    return this.#once('excursions', () => revive(this.#dart.excursions()));
  }

  get sight() {
    return this.#once('sight', () => {
      const { gap_s, ...rest } = JSON.parse(this.#dart.sight());
      return gap_s === undefined ? rest : { ...rest, gap: gap_s * 1000 };
    });
  }

  get rules() {
    return this.#once('rules', () => JSON.parse(this.#dart.rules()));
  }

  summary(options) {
    const { from, to, minCoverage } = named(options, ['from', 'to', 'minCoverage']);
    return ask(() => revive(this.#dart.summary(edge(from, 'from'), edge(to, 'to'), setting('minCoverage', minCoverage ?? 0.5))));
  }

  windows(size, options) {
    const { minCoverage } = named(options, ['minCoverage']);
    return ask(() => this.#dart.windows(setting('size', size), setting('minCoverage', minCoverage ?? 0.5)).map((json) => revive(json)));
  }

  impact(part) {
    const { from, to } = named(part, ['from', 'to']);
    return ask(() => revive(this.#dart.impact(edge(from, 'from'), edge(to, 'to'))));
  }

  toReview(options) {
    const { window, least } = named(options, ['window', 'least']);
    const size = window === undefined || window === null ? null : setting('window', window);
    return ask(() => revive(this.#dart.toReview(size, setting('least', least ?? 0.1))));
  }

  report() {
    return this.#once('report', () => this.#dart.report());
  }

  toString() {
    return this.report();
  }

  // What console.log shows in Node, where the private fields would leave it empty.
  [Symbol.for('nodejs.util.inspect.custom')]() {
    return this.report();
  }

  toJSON() {
    return JSON.parse(this.#once('json', () => this.#dart.json()));
  }
}

function audit(samples, options) {
  const [times, values] = columns(samples);
  const given = only(options, KNOWN);
  return new Audit(ask(() => core.audit(times, values, given)));
}

class Gate {
  #dart;
  #started = false;

  constructor(options) {
    const given = only(options, [...KNOWN, 'warmUp', 'onLearned']);
    if (given.onLearned) {
      const { onLearned } = given;
      if (typeof onLearned !== 'function') throw new TypeError('onLearned: give a function.');
      given.onLearned = (json) => void onLearned(JSON.parse(json));
    }
    this.#dart = ask(() => core.gate(given));
  }

  get rules() {
    return JSON.parse(this.#dart.rules());
  }

  add(time, value) {
    if (!this.#started) first(time);
    this.#started = true;
    return this.#dart.add(milliseconds(time, 'time'), number(value, 'value')).map(reading);
  }

  isSilent(now) {
    return this.#dart.isSilent(milliseconds(now, 'now'));
  }

  tick(now) {
    return this.#dart.tick(milliseconds(now, 'now')).map(reading);
  }

  close() {
    return this.#dart.close().map(reading);
  }

  // Kept as a property, so that it can be handed to a pipeline as it is.
  follow = async function* follow(samples) {
    for await (const sample of samples) {
      const [time, value] = pair(sample, 'Sample');
      yield* this.add(time, value);
    }
    yield* this.close();
  }.bind(this);
}

function adjustRules(rules, changes) {
  const given = only(changes, CHANGES);
  const kept = text(rules);
  // A code to add does not take away those already learned.
  for (const name of LISTS) {
    if (given[name] && Array.isArray(rules[name])) given[name] = [...new Set([...rules[name], ...given[name]])];
  }
  return JSON.parse(ask(() => core.adjust(kept, given)));
}
