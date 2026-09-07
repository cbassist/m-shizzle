import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import test from 'node:test';

test('toolbar and context menu pass the chosen link to the local queue', () => {
  const opened = [], menus = [], handlers = {};
  const event = key => ({ addListener: callback => { handlers[key] = callback; } });
  const chrome = {
    tabs: { create: value => { opened.push(value); return Promise.resolve(); } },
    runtime: { onInstalled: event('installed') },
    action: { onClicked: event('toolbar') },
    contextMenus: {
      onClicked: event('menu'), removeAll: callback => callback(), create: value => menus.push(value),
    },
  };
  vm.runInNewContext(readFileSync(new URL('./background.js', import.meta.url), 'utf8'), { chrome, encodeURIComponent });
  handlers.installed();
  assert.equal(menus.length, 2);
  const url = 'https://youtu.be/mvfFv6bc23o?si=test';
  handlers.toolbar({ url });
  handlers.menu({ menuItemId: 'send-link', linkUrl: url }, {});
  handlers.menu({ menuItemId: 'send-page', pageUrl: url }, {});
  for (const entry of opened) {
    const target = new URL(entry.url);
    assert.equal(target.origin, 'http://127.0.0.1:8766');
    assert.equal(target.search, '');
    assert.equal(new URLSearchParams(target.hash.slice(1)).get('add'), url);
  }
  const manifest = JSON.parse(readFileSync(new URL('./manifest.json', import.meta.url), 'utf8'));
  assert.deepEqual(manifest.permissions, ['activeTab', 'contextMenus']);
  assert.equal(manifest.host_permissions, undefined);
});
