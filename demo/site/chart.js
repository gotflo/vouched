// Draws a checked series, with the look of vouched_chart: the line follows what
// is good, and each fault keeps its own mark.
import { number, roundMarks, timeMarks, usefulDecimals } from './numbers.js';

const NS = 'http://www.w3.org/2000/svg';
const GOOD = 0, LEARNING = 1, STUCK = 2, HIDDEN = 3, CUT = 8;
const REACH = 6.5;

const FAMILY = {
  spike: 'spike', outOfRange: 'spike', stuck: 'stuck',
  placeholder: 'code', maybePlaceholder: 'code', notFinite: 'code',
};
export const familyOf = (why) => FAMILY[why] ?? 'gap';

function el(name, attributes, text) {
  const node = document.createElementNS(NS, name);
  for (const key in attributes) node.setAttribute(key, attributes[key]);
  if (text !== undefined) node.textContent = text;
  return node;
}

const pen = document.createElement('canvas').getContext('2d');
function measure(text, strong = false) {
  pen.font = `${strong ? 600 : 400} 12px Poppins, sans-serif`;
  return pen.measureText(text).width;
}

/** The first place where the times reach [at]. */
export function indexAt(times, at) {
  let a = 0, b = times.length;
  while (a < b) {
    const m = (a + b) >> 1;
    times[m] < at ? (a = m + 1) : (b = m);
  }
  return a;
}

/** The scale follows the good values. A fault too far away stands on the edge. */
export function scaleOf(series, view) {
  const { times, values, kinds } = series;
  let low = Infinity, high = -Infinity, floor = Infinity, top = -Infinity;
  const end = Math.min(times.length, indexAt(times, view.to) + 1);
  for (let i = Math.max(0, indexAt(times, view.from) - 1); i < end; i++) {
    const v = values[i], kind = kinds[i] & 7;
    if (!Number.isFinite(v)) continue;
    if (v < floor) floor = v;
    if (v > top) top = v;
    if (kind > LEARNING) continue;
    if (v < low) low = v;
    if (v > high) high = v;
  }
  if (low > high) [low, high] = floor <= top ? [floor, top] : [0, 1];
  const size = high - low || Math.abs(high) * 0.1 || 1;
  return [
    low - size * (floor < low ? 0.28 : 0.12),
    Math.max(high + size * 0.12, Math.min(high + size * 0.55, top)),
  ];
}

export function decimalsOf(series) {
  const { values, kinds } = series, some = [];
  let low = Infinity, high = -Infinity;
  const step = Math.max(1, Math.floor(values.length / 400));
  for (let i = 0; i < values.length; i++) {
    if ((kinds[i] & 7) === HIDDEN || !Number.isFinite(values[i])) continue;
    low = Math.min(low, values[i]);
    high = Math.max(high, values[i]);
    if (i % step === 0) some.push(values[i]);
  }
  return usefulDecimals(some, high - low);
}

/**
 * Draws [series] in [svg] and returns where everything stands, so that a
 * pointer can find it.
 */
export function draw(svg, { series, view, scale, size, words, valueText, spanText, selected }) {
  const { times, values, kinds, faults, gap, counted } = series;
  const { width, height } = size, [low, high] = scale;
  const guess = roundMarks(low, high, Math.max(3, Math.floor((height - 92) / 42)));
  const left = 14 + Math.max(0, ...guess.at.map((v) => measure(number(v, guess.decimals, words))));
  const plot = { left, top: 46, right: width - 8, bottom: height - 46 };
  const across = plot.right - plot.left, down = plot.bottom - plot.top - 4;
  const xOf = (t) => (view.to > view.from ? plot.left + ((t - view.from) / (view.to - view.from)) * across : plot.left + across / 2);
  const yOf = (v) => plot.bottom - 4 - ((Math.min(high, Math.max(low, v)) - low) / (high - low)) * down;
  const beyond = (v) => (v > high ? 1 : v < low ? -1 : 0);

  const parts = [];
  for (const v of guess.at) {
    const y = yOf(v).toFixed(1);
    parts.push(el('line', { class: 'grid', x1: plot.left, x2: plot.right, y1: y, y2: y }));
    parts.push(el('text', { class: 'axis', x: plot.left - 8, y, dy: '0.35em', 'text-anchor': 'end' }, number(v, guess.decimals, words)));
  }
  for (const { at, text } of timeMarks(view.from, view.to, across, measure, counted, words)) {
    const half = measure(text) / 2, x = Math.min(width - half - 1, Math.max(half, xOf(at)));
    parts.push(el('text', { class: 'axis', x: x.toFixed(1), y: height - 22, 'text-anchor': 'middle' }, text));
  }

  // Where the faults stand.
  const places = [];
  faults.forEach((fault, index) => {
    const from = fault.at ?? fault.from, to = fault.at ?? fault.to;
    if (to < view.from || from > view.to) return;
    const a = xOf(Math.max(from, view.from)), b = Math.max(xOf(Math.min(to, view.to)), a + 3);
    const band = fault.why === 'gap' || fault.why === 'stuck' || b - a > 4 * REACH;
    const v = fault.value ?? NaN;
    places.push({
      fault, index, left: a, right: b, band,
      y: band ? null : Number.isNaN(v) ? plot.bottom - 4 : yOf(v),
      beyond: beyond(v),
    });
  });

  // One shape for all the faults of a family: a bad file has thousands.
  const bands = {}, full = {}, hollow = {}, edges = {};
  const add = (group, family, d) => (group[family] = (group[family] ?? '') + d);
  const crowded = places.length > 60, r = crowded ? 3.2 : REACH;
  for (const p of places) {
    const family = familyOf(p.fault.why);
    if (p.band) {
      add(bands, family, `M${p.left.toFixed(1)} ${plot.top}H${p.right.toFixed(1)}V${plot.bottom}H${p.left.toFixed(1)}Z`);
    } else if (p.beyond) {
      const s = p.beyond * r;
      add(p.fault.out ? full : hollow, family, `M${p.left.toFixed(1)} ${(p.y - s).toFixed(1)}l${r} ${1.8 * s}h${-2 * r}Z`);
    } else {
      add(p.fault.out ? full : hollow, family, `M${(p.left - r).toFixed(1)} ${p.y.toFixed(1)}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`);
    }
  }
  for (const family in bands) parts.push(el('path', { class: `band ${family}`, d: bands[family] }));

  // The line. On one pixel, a column from the lowest to the highest is enough.
  const lines = ['', '', ''];
  let kind = -1, column = null, before = null, x, enter, least, most, leave;
  const flush = () => {
    if (column === null) return;
    const order = Math.abs(enter - least) < Math.abs(enter - most) ? [least, most] : [most, least];
    for (const y of [...order, leave]) if (least !== most) lines[kind] += `L${x.toFixed(1)} ${y.toFixed(1)}`;
    column = null;
  };
  const start = Math.max(0, indexAt(times, view.from) - 1);
  const end = Math.min(times.length, indexAt(times, view.to) + 1);
  for (let i = start; i < end; i++) {
    const k = kinds[i] & 7;
    if (kinds[i] & CUT) before = null;
    if (k === HIDDEN || !Number.isFinite(values[i]) || (k === STUCK && beyond(values[i]))) continue;
    const px = xOf(times[i]), y = yOf(values[i]);
    const joined = before && (!gap || times[i] - before.time <= gap);
    if (!joined || k !== kind) {
      flush();
      const linked = joined && k !== STUCK && kind !== STUCK;
      lines[k] += linked ? `M${before.x.toFixed(1)} ${before.y.toFixed(1)}L${px.toFixed(1)} ${y.toFixed(1)}` : `M${px.toFixed(1)} ${y.toFixed(1)}h.01`;
      kind = k;
    } else if (Math.floor(px) === column) {
      least = Math.min(least, y);
      most = Math.max(most, y);
      leave = y;
      before = { time: times[i], x: px, y };
      continue;
    } else {
      flush();
      lines[k] += `L${px.toFixed(1)} ${y.toFixed(1)}`;
    }
    column = Math.floor(px);
    x = px;
    enter = least = most = leave = y;
    before = { time: times[i], x: px, y };
  }
  flush();
  const clip = el('clipPath', { id: 'plot' });
  clip.append(el('rect', { x: plot.left - 2, y: 0, width: across + 4, height: plot.bottom }));
  const curve = el('g', { 'clip-path': 'url(#plot)' });
  curve.append(
    el('path', { class: 'line learning', d: lines[LEARNING] }),
    el('path', { class: 'line', d: lines[GOOD] }),
    el('path', { class: 'line stuck', d: lines[STUCK] }),
  );
  parts.push(clip, curve);
  for (const family in full) parts.push(el('path', { class: `mark ${family}`, d: full[family] }));
  for (const family in hollow) parts.push(el('path', { class: `mark hollow ${family}`, d: hollow[family] }));

  const chosen = places.find((p) => p.fault === selected);
  if (chosen) {
    parts.push(chosen.band
      ? el('rect', { class: `chosen ${familyOf(chosen.fault.why)}`, x: chosen.left - 2, y: plot.top - 2, width: chosen.right - chosen.left + 4, height: plot.bottom - plot.top + 4, rx: 6 })
      : el('circle', { class: `chosen ${familyOf(chosen.fault.why)}`, cx: chosen.left, cy: chosen.y, r: r + 5 }));
  }

  // The names, as long as they have room. The panel says them all.
  if (places.length <= 9) {
    const taken = [];
    // A name never covers a mark, its own included.
    const covers = (box) => places.some((q) => !q.band && q.left > box.left - r - 2 && q.left < box.right + r + 2 && q.y > box.top - r && q.y < box.bottom + r);
    const free = (box) => box.left >= 0 && box.right <= width && !taken.some((t) => t.left < box.right + 6 && t.right > box.left - 6 && t.top < box.bottom + 2 && t.bottom > box.top - 2);
    for (const p of places) {
      const { fault } = p;
      // A code all along a gap already names it.
      if (fault.why === 'gap' && places.some((q) => q !== p && q.band && q.fault.why !== 'gap' && q.left >= p.left - 1 && q.right <= p.right + 1 && q.right - q.left > (p.right - p.left) / 2)) continue;
      const value = fault.why === 'gap' || fault.value == null ? '' : valueText(fault);
      const name = words.faults[fault.why];
      const second = !p.band ? value : p.beyond || fault.why === 'placeholder' ? words.lasting(value, spanText(fault.to - fault.from)) : spanText(fault.to - fault.from);
      const wide = Math.max(measure(name, true), measure(second));
      const middle = Math.min(width - wide / 2 - 1, Math.max(wide / 2, (p.left + p.right) / 2));
      const spots = p.band
        ? [{ x: middle, top: 0 }]
        : [
          { x: p.left + r + 8 + wide / 2, top: p.y - 16 },
          { x: p.left - r - 8 - wide / 2, top: p.y - 16 },
          { x: middle, top: p.y - r - 40 },
          { x: middle, top: p.y + r + 6 },
        ];
      for (const s of spots) {
        s.top = Math.min(plot.bottom - 32, s.top);
        const box = { left: s.x - wide / 2, right: s.x + wide / 2, top: s.top, bottom: s.top + 32 };
        if (!p.band && (box.top < 0 || hides(box) || covers(box) || places.some((q) => q.band && q.left < box.right + 3 && q.right > box.left - 3))) continue;
        if (!free(box)) continue;
        taken.push(box);
        parts.push(el('text', { class: `name ${familyOf(fault.why)}`, x: s.x.toFixed(1), y: s.top + 12, 'text-anchor': 'middle' }, name));
        parts.push(el('text', { class: 'axis', x: s.x.toFixed(1), y: s.top + 28, 'text-anchor': 'middle' }, second));
        break;
      }
    }
  }
  function hides(box) {
    const when = (px) => view.from + ((px - plot.left) / across) * (view.to - view.from);
    const a = indexAt(times, when(box.left)), b = Math.min(times.length - 1, indexAt(times, when(box.right)));
    for (let i = a; i <= b; i += 1 + Math.floor((b - a) / 200)) {
      if ((kinds[i] & 7) === HIDDEN) continue;
      const y = yOf(values[i]);
      if (y > box.top - 2 && y < box.bottom + 2) return true;
    }
    return false;
  }

  // The whole signal in one thin band.
  const strip = height - 8;
  parts.push(el('path', { class: 'ribbon', d: `M${plot.left} ${strip}H${plot.right}` }));
  for (const p of places) {
    const family = familyOf(p.fault.why);
    add(edges, family, `M${p.left.toFixed(1)} ${strip}H${Math.max(p.right, p.left + 2).toFixed(1)}`);
  }
  for (const family in edges) parts.push(el('path', { class: `ribbon ${family}`, d: edges[family] }));

  svg.setAttribute('viewBox', `0 0 ${width} ${height}`);
  svg.replaceChildren(...parts);
  return { plot, places, xOf, yOf, timeAt: (px) => view.from + ((px - plot.left) / across) * (view.to - view.from) };
}
