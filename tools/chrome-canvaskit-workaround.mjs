// Reversible workaround for Flutter 3.41.8's Windows test asset routing:
// fromUri produces backslashes, but the SDK handler tests 'canvaskit/'. The
// resulting 404 prevents test bootstrap. Serve the identical installed SDK
// bytes through this isolated test browser's DevTools Fetch domain. No app,
// SDK, test assertions, user browser or production server is modified.
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';

const [port, sdk] = process.argv.slice(2);
if (!/^\d+$/.test(port ?? '') || !sdk) {
  throw new Error('Usage: node tools/chrome-canvaskit-workaround.mjs TEST_DEBUG_PORT FLUTTER_SDK_PATH');
}
const tabs = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
const tab = tabs.find(t => /^http:\/\/localhost:\d+\/static\/index.html/.test(t.url));
if (!tab) throw new Error('No isolated Flutter test tab found. Refusing other browser targets.');
const socket = new WebSocket(tab.webSocketDebuggerUrl);
let id = 0;
const pending = new Map();
function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    pending.set(++id, {resolve, reject});
    socket.send(JSON.stringify({id, method, params}));
  });
}
socket.addEventListener('message', async event => {
  const message = JSON.parse(event.data);
  if (message.id && pending.has(message.id)) {
    const task = pending.get(message.id); pending.delete(message.id);
    if (message.error) task.reject(new Error(message.error.message)); else task.resolve(message.result);
  }
  if (message.method !== 'Fetch.requestPaused') return;
  const {requestId, request} = message.params;
  const url = new URL(request.url);
  const path = url.pathname;
  if (!/^\/canvaskit\/(chromium\/)?canvaskit\.(js|wasm)$/.test(path)) {
    await send('Fetch.continueRequest', {requestId}); return;
  }
  const bytes = await readFile(join(sdk, 'bin/cache/flutter_web_sdk', path.slice(1)));
  await send('Fetch.fulfillRequest', {requestId, responseCode:200,
    responseHeaders:[{name:'Content-Type',value:path.endsWith('.wasm')?'application/wasm':'text/javascript'}],
    body:bytes.toString('base64'),
  });
  console.log(`Served installed SDK asset: ${path}`);
});
socket.addEventListener('open', async () => {
  await send('Fetch.enable', {patterns:[{urlPattern:'http://localhost:*/canvaskit/*'}]});
  await send('Runtime.evaluate', {expression:'document.querySelector("iframe").contentWindow.location.reload()'});
  console.log('Reloaded only the isolated Flutter test iframe. Waiting for test completion.');
});
socket.addEventListener('close', () => process.exit(0));
