// Reads and checks away from the page, which stays responsive on a long file.
self.vouchedDemo = {};
importScripts('core.js');

let text = '';

// Excel saves CSV files in UTF-16 or in the old Windows alphabet.
function decode(bytes) {
  const [a, b] = bytes;
  if (a === 0xff && b === 0xfe) return new TextDecoder('utf-16le').decode(bytes);
  if (a === 0xfe && b === 0xff) return new TextDecoder('utf-16be').decode(bytes);
  try {
    return new TextDecoder('utf-8', { fatal: true }).decode(bytes);
  } catch {
    return new TextDecoder('windows-1252').decode(bytes);
  }
}

self.onmessage = ({ data: { id, ask, bytes, args, column } }) => {
  try {
    if (ask === 'read') {
      if (bytes) text = decode(new Uint8Array(bytes));
      self.postMessage({ id, answer: JSON.parse(self.vouchedDemo.read(text, args)) });
    } else if (ask === 'check') {
      const { json, times, values, kinds } = self.vouchedDemo.check(column, args);
      const moved = [times, values, kinds].filter(Boolean).map((list) => list.buffer);
      self.postMessage({ id, answer: { ...JSON.parse(json), times, values, kinds } }, moved);
    } else {
      self.postMessage({ id, answer: { file: self.vouchedDemo.flags(text, args) } });
    }
  } catch (e) {
    self.postMessage({ id, answer: { error: String(e?.dartException ?? e?.message ?? e), broken: true } });
  }
};
