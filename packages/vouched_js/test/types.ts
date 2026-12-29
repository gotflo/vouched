// Never run: `tsc --noEmit` reads it, and stops if the types and their use part.
import { adjustRules, audit, Gate, type Audit, type Reading, type Rules } from '@gotflo/vouched';

const pairs: [Date, number | null][] = [[new Date(0), 1], [new Date(1000), null]];
const result: Audit = audit(pairs, { source: 'a', min: 0, placeholders: new Set([-127]) });
audit([{ time: '2026-01-01T00:00:00Z', value: 2 }] as const);
audit({ times: new Float64Array(2), values: [1, undefined] });

const first: Reading | undefined = result.at(0);
const value: number | null = first?.value ?? null;
if (first?.reasons.includes('spike') && first.quality === 'suspect') console.log(value);
const mean: number | null = result.summary({ from: new Date(0), minCoverage: 0.8 }).mean.value;
const days: Date[] = result.windows(864e5).map((w) => w.from);
const spike: number | undefined = result.sight.spike;
for (const r of result) console.log(r.time.getTime(), mean, days, spike);

const rules: Rules = adjustRules(JSON.parse(JSON.stringify(result.rules)), { min: -20, max: 50 });
const gate = new Gate({ rules, onLearned: (now) => console.log(now.spike?.limit) });
const ready: Reading[] = gate.add(Date.now(), 20.5);
async function follow(stream: AsyncIterable<{ time: number; value: number }>) {
  for await (const r of gate.follow(stream)) ready.push(r);
}
void follow;

// @ts-expect-error a value read from a file is not a number yet
audit([[0, '21.5']]);
// @ts-expect-error a name misspelt
audit(pairs, { minimum: 3 });
// @ts-expect-error an unknown reason
first?.reasons.includes('peak');
