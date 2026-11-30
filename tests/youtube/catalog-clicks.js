// Run the actual injected script against browser-shaped fixtures. No account/network required.
const fs = require('fs');
const vm = require('vm');
const assert = require('assert');
const source = fs.readFileSync('Source/RegularYouTube/YTMUYouTubeCatalogController.m', 'utf8');
const declaration = source.match(/NSString \*script = ([\s\S]*?);\n/)[1];
const script = [...declaration.matchAll(/"(?:\\.|[^"\\])*"/g)].map(m => JSON.parse(m[0])).join('');
function click(href, host = 'm.youtube.com') {
  let listener, sent, prevented = false, stopped = false;
  vm.runInNewContext(script, {
    URL,
    location: { hostname: host, href: `https://${host}/` },
    document: { addEventListener: (type, cb) => { assert.equal(type, 'click'); listener = cb; } },
    window: { webkit: { messageHandlers: { ytmuVideo: { postMessage: url => { sent = url; } } } } }
  });
  if (listener) listener({
    target: { closest: () => href === null ? null : { href } },
    preventDefault: () => { prevented = true; },
    stopImmediatePropagation: () => { stopped = true; }
  });
  return { sent, prevented, stopped };
}
for (const href of ['/watch?v=abcdefghijk', '/shorts/abcdefghijk', '/live/abcdefghijk']) {
  const result = click(href);
  assert(result.sent && result.prevented && result.stopped, 'intercept SPA video click for native handoff');
}
for (const href of ['/feed/library', '/playlist?list=PLabc', '/watch?v=invalid',
  'https://youtube.com.attacker.example/watch?v=abcdefghijk',
  'http://m.youtube.com/watch?v=abcdefghijk', 'javascript:alert(1)', null]) {
  const result = click(href);
  assert(!result.sent && !result.prevented, 'preserve browsing and never hand off unsafe URLs');
}
assert(!click('/watch?v=abcdefghijk', 'accounts.google.com').sent, 'leave Google login untouched');
console.log('PASS: 11 catalog click-bridge cases');
