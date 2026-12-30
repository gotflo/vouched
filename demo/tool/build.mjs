// Compiles the package for the page, and gathers the site in dist/.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const at = (...p) => path.join(root, ...p);
const dart = (...args) =>
  execFileSync('dart', args, { cwd: root, stdio: ['ignore', 'pipe', 'inherit'], shell: process.platform === 'win32' });

fs.rmSync(at('dist'), { recursive: true, force: true });
fs.cpSync(at('site'), at('dist'), { recursive: true });
fs.mkdirSync(at('build'), { recursive: true });
dart('pub', 'get');
dart('compile', 'js', '-O2', '--no-source-maps', '-o', 'build/core.js', 'src/bridge.dart');
fs.copyFileSync(at('build/core.js'), at('dist/core.js'));

// The recording stays in one place, with the examples of the package.
fs.copyFileSync(at('../packages/vouched/example/heart_rate.csv'), at('dist/heart_rate.csv'));
fs.copyFileSync(at('../google_fonts/OFL.txt'), at('dist/fonts/OFL.txt'));

// The version shown is the one that was compiled.
const version = /^version: (.+)$/m.exec(fs.readFileSync(at('../packages/vouched/pubspec.yaml'), 'utf8'))[1].trim();
const page = fs.readFileSync(at('dist/index.html'), 'utf8');
if (!page.includes('{version}')) throw new Error('index.html no longer says {version}.');
fs.writeFileSync(at('dist/index.html'), page.replaceAll('{version}', version));
console.log(`demo of vouched ${version}: ${fs.readdirSync(at('dist')).join(', ')}`);
