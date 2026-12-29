import { audit, Gate } from '@gotflo/vouched';

// A thermometer, one value a minute. The 37.2 is a glitch, nothing came for 20
// minutes, and -127 is what this sensor writes with its probe unplugged.
const start = Date.UTC(2026, 2, 1, 8);
const samples = [];
for (let i = 0; i < 120; i++) {
  if (i >= 60 && i < 80) continue;
  const value = i === 30 ? 37.2 : i === 95 ? -127 : 18 + i / 25 + (i % 4) * 0.1;
  samples.push([start + i * 60_000, value]);
}

// Data you already have. Nothing to set: the checks are learned.
const result = audit(samples, { source: 'thermometer' });
console.log(result.report());

// The mean, and how much of the time it stands on.
const day = result.summary();
console.log(`\nmean ${day.mean.value.toFixed(1)}, ${Math.round(100 * day.coverage)}% measured`);

// The same checks, live.
const gate = new Gate({ source: 'thermometer', rules: result.rules });
const live = samples.flatMap(([time, value]) => gate.add(time, value));
// The last ones still wait for their neighbours.
live.push(...gate.close());
for (const r of live) {
  if (r.quality !== 'good') console.log(r.time.toISOString(), r.raw, r.quality, r.reasons.join(', '));
}
