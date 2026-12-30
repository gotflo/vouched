// Numbers, lengths and marks, written the way vouched_chart writes them.
const SECOND = 1000, MINUTE = 60 * SECOND, HOUR = 60 * MINUTE, DAY = 24 * HOUR;

const power = (v) => Math.floor(Math.log10(Math.abs(v)) + 1e-9);

/** How many decimals say all there is to say, and no more than the spread deserves. */
export function usefulDecimals(some, spread) {
  let needed = 0;
  for (const v of some) {
    if (!v || !Number.isFinite(v)) continue;
    const most = Math.max(6, 2 - power(v));
    while (needed < most) {
      const big = v * 10 ** needed;
      if (Math.abs(big - Math.round(big)) <= 1e-6 * Math.abs(big)) break;
      needed++;
    }
  }
  if (!(spread > 0)) return needed;
  return Math.min(needed, Math.max(0, 2 - power(spread)));
}

const formats = new Map();

export function number(v, decimals, words) {
  if (!Number.isFinite(v)) return '';
  if (Math.abs(v) >= 1e15 || (v !== 0 && decimals > 6 && Math.abs(v) < 1e-3)) return v.toExponential(2);
  const digits = Math.min(20, decimals), key = `${words.locale} ${digits}`;
  if (!formats.has(key)) {
    formats.set(key, new Intl.NumberFormat(words.locale, { minimumFractionDigits: digits, maximumFractionDigits: digits }));
  }
  const text = formats.get(key).format(v);
  return /[1-9]/.test(text) ? text : text.replace(/^[-\u2212]/, '');
}

/** A share in percent. 100 always means all, and 0 always means none. */
export function percent(share, words) {
  if (!(share > 0)) return words.percent('0');
  if (share >= 1) return words.percent('100');
  const v = share * 100;
  return v >= 1 && v < 99
    ? words.percent(number(Math.round(v), 0, words))
    : words.percent(number(Math.min(99.9, Math.max(0.1, v)), 1, words));
}

/** A length of time, such as 5.1 h. */
export function span(ms, words) {
  const [v, unit] = ms >= 2 * DAY ? [ms / DAY, words.days]
    : ms >= 90 * MINUTE ? [ms / HOUR, 'h']
    : ms >= 90 * SECOND ? [ms / MINUTE, 'min']
    : ms >= SECOND || ms === 0 ? [ms / SECOND, 's']
    : [ms, 'ms'];
  const precise = v < 10 && Math.abs(v - Math.round(v)) >= 0.05;
  return `${number(v, precise ? 1 : 0, words)}\u00a0${unit}`;
}

/** Round marks between two values: steps of 1, 2 or 5 times a power of ten. */
export function roundMarks(low, high, most) {
  const size = high - low;
  if (!(size > 0) || !Number.isFinite(size)) return { at: [], decimals: 0 };
  const tens = power(size / most);
  let step, digits;
  search: for (let p = tens - 1; p <= tens + 1; p++) {
    for (const m of [1, 2, 5]) {
      step = m * 10 ** p;
      digits = Math.max(0, -p);
      if (size / step <= most) break search;
    }
  }
  const at = [];
  for (let k = Math.ceil(low / step - 1e-9); k * step <= high + 1e-9 * step; k++) {
    at.push(Number((k * step).toFixed(Math.min(20, digits))));
  }
  return { at, decimals: Math.min(20, digits) };
}

const STEPS = [
  ...[1, 2, 5, 10, 20, 50, 100, 200, 500],
  ...[1, 2, 5, 10, 15, 30].map((n) => n * SECOND),
  ...[1, 2, 5, 10, 15, 30].map((n) => n * MINUTE),
  ...[1, 2, 3, 6, 12].map((n) => n * HOUR),
  ...[1, 2, 5, 10].map((n) => n * DAY),
];
const MONTHS = [1, 2, 3, 6, 12, 24, 60, 120, 240];

const two = (n) => String(n).padStart(2, '0');

/** A time counted from the start of the recording. */
export function elapsed(ms, step, words) {
  const s = Math.floor(ms / SECOND), m = Math.floor(s / 60), h = Math.floor(m / 60);
  if (step >= DAY) return words.elapsedDay(Math.round(ms / DAY));
  if (step >= HOUR) return `${h}\u00a0h`;
  if (step >= MINUTE) return h > 0 ? `${h}\u00a0h${m % 60 ? `\u00a0${two(m % 60)}` : ''}` : `${m}\u00a0min`;
  const clock = `${h > 0 ? `${h}:${two(m % 60)}` : m}:${two(s % 60)}`;
  return step >= SECOND ? clock : `${clock}.${String(Math.floor(ms % SECOND)).padStart(3, '0')}`;
}

function written(ms, step, counted, words) {
  if (counted) return elapsed(ms, step, words);
  const d = new Date(ms);
  if (step >= 28 * DAY) return step >= 365 * DAY ? String(d.getUTCFullYear()) : words.month(d);
  if (step >= DAY || ms % DAY === 0) return words.day(d);
  if (step >= MINUTE) return words.clock(d);
  const clock = `${d.getUTCHours()}:${two(d.getUTCMinutes())}:${two(d.getUTCSeconds())}`;
  return step >= SECOND ? clock : `${clock}.${String(d.getUTCMilliseconds()).padStart(3, '0')}`;
}

/** The marks of the axis of time, as many as the width allows. */
export function timeMarks(from, to, width, measure, counted, words) {
  const fits = (marks) => {
    let edge = -Infinity;
    return marks.every(({ at, text }) => {
      const x = ((at - from) / (to - from)) * width, half = measure(text) / 2;
      const free = x - half > edge + 14;
      edge = x + half;
      return free;
    });
  };
  if (!(to > from)) return [{ at: from, text: written(from, SECOND, counted, words) }];
  const least = (to - from) / Math.max(2, width / 40);
  for (const step of STEPS) {
    if (step < least) continue;
    const marks = [];
    for (let at = Math.ceil(from / step) * step; at <= to; at += step) marks.push({ at, text: written(at, step, counted, words) });
    if (fits(marks) && marks.length > 0) return marks;
  }
  for (const months of MONTHS) {
    const marks = [], first = new Date(from);
    let m = Math.ceil((first.getUTCFullYear() * 12 + first.getUTCMonth()) / months) * months;
    for (; ; m += months) {
      const at = Date.UTC(Math.floor(m / 12), m % 12);
      if (at > to) break;
      if (at >= from) marks.push({ at, text: written(at, months >= 12 ? 365 * DAY : 28 * DAY, counted, words) });
    }
    if (fits(marks) && marks.length > 0) return marks;
  }
  return [{ at: from, text: written(from, 28 * DAY, counted, words) }];
}

/** A moment, for the panel and the pointer. */
export function moment(ms, counted, words) {
  if (counted) return ms >= DAY ? `${words.elapsedDay(Math.floor(ms / DAY))}, ${elapsed(ms % DAY, SECOND, words)}` : elapsed(ms, SECOND, words);
  const d = new Date(ms);
  const clock = d.getUTCSeconds() ? `${d.getUTCHours()}:${two(d.getUTCMinutes())}:${two(d.getUTCSeconds())}` : words.clock(d);
  return `${words.date(d)}, ${clock}`;
}
