// Compiles the Dart package to JavaScript, and writes dist/ for npm.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { gzipSync } from 'node:zlib';
import { fileURLToPath } from 'node:url';

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const at = (...p) => path.join(root, ...p);
const dart = (...args) =>
  execFileSync('dart', args, { cwd: root, stdio: ['ignore', 'pipe', 'inherit'], shell: process.platform === 'win32' });

const version = /^version: (.+)$/m.exec(fs.readFileSync(at('../vouched/pubspec.yaml'), 'utf8'))[1].trim();
const packed = JSON.parse(fs.readFileSync(at('package.json'), 'utf8'));
if (packed.version !== version) throw new Error(`package.json says ${packed.version}, vouched is ${version}.`);

fs.rmSync(at('dist'), { recursive: true, force: true });
fs.mkdirSync(at('dist'));
fs.mkdirSync(at('build'), { recursive: true });
dart('pub', 'get');
dart('compile', 'js', '-O2', '--no-source-maps', '-o', 'build/core.js', 'src/bridge.dart');

const compiled = fs.readFileSync(at('build/core.js'), 'utf8');
const facade = fs.readFileSync(at('src/index.js'), 'utf8');

// The compiled code writes its functions on a global name, which is given back
// at once. It also adds helpers to every function, and a table to Object: they
// are hidden, so that a loop over the keys never meets them.
const body = `const core = (() => {
  const hosts = [Function.prototype, Object];
  const own = hosts.map((host) => Object.keys(host));
  const before = Object.getOwnPropertyDescriptor(globalThis, '__vouched');
  const out = {};
  Object.defineProperty(globalThis, '__vouched', { value: out, configurable: true, writable: true });
  const self = globalThis;
${compiled}
  if (before) Object.defineProperty(globalThis, '__vouched', before);
  else delete globalThis.__vouched;
  hosts.forEach((host, i) => {
    for (const name of Object.keys(host)) {
      if (!own[i].includes(name)) Object.defineProperty(host, name, { enumerable: false });
    }
  });
  return out;
})();

${facade}`;

const names = 'audit, Gate, adjustRules';
const head = `// vouched ${version}, BSD-3-Clause. Compiled from https://github.com/gotflo/vouched/tree/main/packages/vouched\n`;
fs.writeFileSync(at('dist/index.mjs'), `${head}${body}\nexport { ${names} };\n`);
fs.writeFileSync(at('dist/index.cjs'), `${head}'use strict';\n${body}\nmodule.exports = { ${names} };\n`);

// One set of types, read as a module by one side and as a script by the other.
const types = fs.readFileSync(at('src/index.d.ts'), 'utf8');
fs.writeFileSync(at('dist/index.d.mts'), types);
fs.writeFileSync(at('dist/index.d.cts'), types);

for (const f of fs.readdirSync(at('dist'))) {
  const bytes = fs.readFileSync(at('dist', f));
  console.log(`${f}: ${(bytes.length / 1024).toFixed(0)} KB, ${(gzipSync(bytes).length / 1024).toFixed(0)} KB compressed`);
}
