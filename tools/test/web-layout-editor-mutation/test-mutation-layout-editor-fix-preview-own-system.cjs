// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-preview-own-system.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Preview Types What The Board Draws
 * DESCRIPTION:
 * Under « Every OS » the board shows a key set for this computer's system alone;
 * the preview typed nothing for it. Both now read one rule of the editor's model:
 * the mapping every system shares, else this computer's own, never another's.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { openSource, key, strike, output } = require('../lib/mutation-layout-editor-tools.cjs');

const SOURCE = `
[[dead_keys]]
id = "circ"
terminator = "^"
rules = [{ input = "w", text = "ŵ" }]

[[layers]]
id = "base"
required = []
optional = []
[layers.keys]
KeyA = { text = "a" }
KeyB = { text = "b" }
KeyC = { key = "KeyA" }
Backslash = { dead_key = "circ" }
[layers.platform_keys.windows]
KeyA = { text = "A of Windows" }
KeyC = { key = "KeyB" }
KeyW = { text = "w" }
[layers.platform_keys.linux]
KeyL = { text = "l" }
KeyC = { key = "KeyB" }
[layers.platform_keys.macos]
KeyM = { key = "KeyB" }
KeyW = { text = "m" }

[[layers]]
id = "shift"
required = ["shift"]
optional = []
[layers.keys]
[layers.platform_keys.windows]
KeyW = { text = "W" }
`;

/** What the preview shows after these keys are struck, the field emptied first. */
function typed(page, ...codes) {
	page.click('#le-preview-clear');
	strike(page, ...codes);
	return output(page);
}

const drawn = (page, code) =>
	page.get(`#le-board [data-code="${code}"] .keyviz-button`).getAttribute('aria-label');

const on = (platform) => openSource(SOURCE, { host: { platform } });

test('under every OS, a key set for this system alone is typed as it is drawn', async () => {
	const page = await on('windows');
	assert.match(drawn(page, 'KeyW'), /w/);
	assert.equal(typed(page, 'KeyW'), 'w');
	assert.equal(typed(page, 'KeyL', 'KeyM'), '', 'a key of another system is not drawn, nor typed');
});

test('under every OS, the shared mapping is drawn and typed before this system’s own', async () => {
	const page = await on('windows');
	assert.doesNotMatch(drawn(page, 'KeyA'), /Windows/);
	assert.equal(typed(page, 'KeyA'), 'a');
	assert.equal(typed(page, 'KeyC'), 'a', 'a key the emulation sends follows the same rule');
});

test('a key of this system alone answers a dead key and has its own Shift level', async () => {
	const page = await on('windows');
	assert.equal(typed(page, 'Backslash', 'KeyW'), 'ŵ');
	page.click('#le-preview-clear');
	key(page, 'keydown', 'ShiftLeft');
	strike(page, 'KeyW');
	assert.equal(output(page), 'W');
});

test('a system chosen types its own mapping first, then every OS the shared one again', async () => {
	const page = await on('windows');
	assert.equal(typed(page, 'KeyC'), 'a');
	page.choose('#le-scope', 'windows');
	assert.equal(typed(page, 'KeyC'), 'b', 'the same system, now edited alone');
	assert.equal(typed(page, 'KeyA'), 'A of Windows');
	page.choose('#le-scope', 'linux');
	assert.equal(typed(page, 'KeyL', 'KeyW'), 'l');
	page.choose('#le-scope', '');
	assert.equal(typed(page, 'KeyC', 'KeyW'), 'aw');
});

test('a page that knows no system types the shared keys alone', async () => {
	const page = await openSource(SOURCE);
	assert.equal(typed(page, 'KeyA', 'KeyW', 'KeyM', 'KeyL'), 'a');
});

test('an edit of the shared key is typed at once', async () => {
	const page = await on('windows');
	assert.equal(typed(page, 'KeyA'), 'a');
	// An empty key copied, then pasted: the shared key is emptied.
	page.click('#le-board [data-code="KeyZ"] .keyviz-button');
	page.click('#le-copy');
	page.click('#le-board [data-code="KeyA"] .keyviz-button');
	page.click('#le-paste');
	assert.equal(
		typed(page, 'KeyA'),
		'A of Windows',
		'this system’s own shows once no shared one is left'
	);
});
