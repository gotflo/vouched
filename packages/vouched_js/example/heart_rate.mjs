import { readFileSync } from 'node:fs';
import { audit } from '@gotflo/vouched';

// A real recording: 14 minutes with an optical armband, and a chest strap worn
// at the same time to compare. Three times, the armband had no reading and sent 0.
const file = new URL('../../vouched/example/heart_rate.csv', import.meta.url);
const rows = readFileSync(file, 'utf8').trim().split('\n').slice(1)
  .map((line) => line.split(',').map(Number));

// Here 0 means no reading: say what a heart rate can be, and that is all.
const samples = rows.map(([seconds, armband]) => [Math.round(seconds * 1000), armband]);
const result = audit(samples, { source: 'armband', min: 20, max: 250 });
console.log(result.report());

// What the strap said during the seconds that count.
const kept = rows.filter((_, i) => result.at(i).value !== null).map(([, , strap]) => strap);
const mean = kept.reduce((a, b) => a + b) / kept.length;
console.log(`\nstrap, same seconds: ${mean.toFixed(1)}`);
