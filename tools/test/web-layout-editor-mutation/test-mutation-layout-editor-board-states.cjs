// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-board-states.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Each State of a Board Key
 * DESCRIPTION:
 * How a key is drawn and named when it is mapped, chosen, empty, a dead key, an
 * action, holds a layer or shows its shortcuts, on the system edited or on this
 * computer's, and which tools and board a kept import offers.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { outline } = require('../lib/mutation-l3800-outline.cjs');
const {
	layer,
	openSource,
	key,
	strike,
	output
} = require('../lib/mutation-layout-editor-tools.cjs');
const { exported } = require('../lib/mutation-layout-editor-open-save.cjs');
const { texts } = require('../lib/mutation-layout-editor-keys.cjs');

const KEYS = [
	'KeyA = { text = "a" }, KeyB = { dead_key = "acute" }, KeyD = { action = "arrow_up" }',
	'KeyE = { dead_key = "mute" }, KeyF = { repeat = 1 }'
].join(', ');
const SOURCE = [
	'[[modifiers]]\nid = "nav"\nmode = "held"\nkeys = ["CapsLock"]\n',
	layer('base', [], KEYS),
	'[layers.platform_keys]\nmacos = { KeyA = { text = "m" } }\n',
	'linux = { KeyA = { text = "l" }, KeyC = { text = "c" }, AudioVolumeMute = { text = "q" } }\n',
	layer('nav', ['nav'], 'KeyA = { text = "n" }'),
	'[[dead_keys]]\nid = "acute"\nname = "Acute"\nterminator = "´"\n',
	'rules = [{ input = "a", text = "á" }]\n',
	'[[dead_keys]]\nid = "mute"\nname = "Mute"\nterminator = ""\n',
	'rules = [{ input = "a", text = "à" }]\n',
	'[keys.KeyD]\nshortcut_key = "KeyA"\n',
	'[remap]\nKeyG = "KeyH"\n'
].join('');

const button = (page, code) => page.get(`#le-board [data-code="${code}"] .keyviz-button`);
/** A key's looks, its spoken name, its tooltip and the legend drawn on it. */
function drawn(page, code) {
	const group = page.get(`#le-board [data-code="${code}"]`);
	const looks = group
		.getAttribute('class')
		.split(' ')
		.filter((name) => name.startsWith('le-'));
	const legends = outline(group.querySelector('.keyviz-legends'))
		.slice(1)
		.map((line) => line.trim().replace(/ (x|y|font-size|text-anchor|dominant-baseline)=\S+/g, ''));
	return [
		looks.join(' '),
		button(page, code).getAttribute('aria-label'),
		group.querySelector('title').textContent,
		...legends
	];
}

test('each kind of key has its own looks, name, tooltip and legend', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyA');
	assert.deepEqual(drawn(page, 'KeyA'), [
		'le-mapped le-selected',
		'a (different on macOS, Linux): row 3, key 2. Base a, nav n',
		'a: a (different on macOS, Linux)',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "a"'
	]);
	assert.deepEqual(drawn(page, 'KeyB'), [
		'le-mapped',
		'´: row 4, key 7. Base dead key Acute',
		'KeyB: ´',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-dead keyviz-size-single "´"'
	]);
	assert.deepEqual(drawn(page, 'KeyD'), [
		'le-mapped',
		'↑ Arrow Up: row 3, key 4. Base ↑ Arrow Up',
		'KeyD: ↑ Arrow Up',
		'g class=keyviz-action',
		'text class=keyviz-legend keyviz-kind-action keyviz-action-sign "↑"',
		'text class=keyviz-legend keyviz-kind-action keyviz-action-words "Up"'
	]);
	assert.deepEqual(drawn(page, 'KeyE'), [
		'le-mapped',
		'Mute: row 2, key 4. Base dead key Mute',
		'KeyE: Mute',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-word "Mute"'
	]);
	assert.deepEqual(drawn(page, 'KeyF'), [
		'le-mapped',
		'↻: row 3, key 5. Base Repeat key',
		'KeyF: ↻',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "↻"'
	]);
	assert.deepEqual(drawn(page, 'KeyG'), ['le-remapped', 'row 3, key 6', 'KeyG']);
	assert.deepEqual(drawn(page, 'Tab'), [
		'',
		'Tab, row 2, key 1',
		'Tab',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-function keyviz-size-single keyviz-fn-tab "↹"'
	]);
	assert.deepEqual(drawn(page, 'CapsLock'), [
		'',
		'Caps Lock: row 3, key 1',
		'Caps Lock',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-caption keyviz-size-word "Caps Lock"'
	]);
	assert.deepEqual(drawn(page, 'ShiftLeft'), [
		'',
		'Shift: row 4, key 1',
		'Shift',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-caption keyviz-size-word "Shift"'
	]);
});

test('a named key given a text shows the text, not its name', async () => {
	const page = await openSource(layer('base', [], 'CapsLock = { text = "é" }'));
	const [looks, name, , legend] = drawn(page, 'CapsLock');
	assert.equal(looks, 'le-mapped');
	assert.match(name, /^é Caps Lock: /);
	assert.equal(
		legend,
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "é"'
	);
});

test('the shortcut view draws what each key acts as, and no mapping, move or heat', async () => {
	const page = await openSource(SOURCE);
	assert.equal(page.get('#le-board .keyviz-root').getAttribute('data-movable'), 'true');
	page.click('#le-shortcut-view');
	assert.deepEqual(drawn(page, 'KeyA'), [
		'le-same',
		'=: row 3, key 2. a: same as the base key',
		'a: same as the base key',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "="'
	]);
	assert.deepEqual(drawn(page, 'KeyD'), [
		'le-overridden',
		'A: row 3, key 4. KeyD: For every other modifier, act as the key: A',
		'KeyD: For every other modifier, act as the key: A',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "A"'
	]);
	assert.deepEqual(drawn(page, 'Tab'), [
		'le-same',
		'=: Tab, row 2, key 1. Tab: same as the base key',
		'Tab: same as the base key',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "="'
	]);
	assert.notEqual(page.get('#le-board .keyviz-root').getAttribute('data-movable'), 'true');
});

test('the layer a key holds marks that key and explains it under the board', async () => {
	const page = await openSource(SOURCE);
	page.click('#le-layerbar [data-layer="nav"]');
	assert.deepEqual(drawn(page, 'CapsLock'), [
		'le-held',
		'Hold Caps Lock: row 3, key 1',
		'Caps Lock',
		'g class=keyviz-action',
		'text class=keyviz-legend keyviz-kind-action keyviz-action-words "Hold"'
	]);
	assert.deepEqual(outline(page.get('#le-usual-note')), [
		'p class=le-note id=le-usual-note "The small letter in a key\'s corner is what the key usually types. The « Hold » key opens this layer."'
	]);
});

test('the key panel edits what the key does on the system edited', async () => {
	const page = await openSource(SOURCE);
	page.choose('#le-scope', 'macos');
	await page.selectKey('KeyA');
	assert.equal(page.get('#le-text').value, 'm');
	strike(page, 'KeyA');
	assert.equal(output(page), 'm');
});

test('a key of this computer alone is shown under the board too, marked as such', async () => {
	const page = await openSource(SOURCE, { host: { platform: 'linux' } });
	assert.deepEqual(drawn(page, 'KeyC'), [
		'le-platform',
		'c (Linux only): row 4, key 5',
		'KeyC: c (Linux only)',
		'text class=keyviz-legend keyviz-slot-single keyviz-kind-text keyviz-size-single "c"'
	]);
	assert.deepEqual(texts(page, '.le-media [data-code="AudioVolumeMute"]'), [
		'♪× Mute q (Linux only)'
	]);
});

test('from « Every OS », a key some systems map otherwise is marked and says which', async () => {
	const page = await openSource(SOURCE);
	const mark = (code) => {
		const badge = page.$(`#le-board [data-code="${code}"] .keyviz-badge`);
		return badge && badge.textContent;
	};
	const notes = (where) => texts(page, `${where} .le-differs`);
	assert.deepEqual([mark('KeyA'), mark('KeyB'), mark('KeyC')], ['≠', null, '≠']);
	assert.deepEqual(notes('.le-board-wrap'), ['≠ different on macOS, Linux']);
	await page.selectKey('KeyB');
	assert.deepEqual(notes('#le-inspector'), []);
	await page.selectKey('KeyC');
	assert.deepEqual(notes('#le-inspector'), ['≠ different on Linux']);
	const table = page.get('#le-board-table');
	table.open = true;
	page.fire(table, 'toggle');
	await page.settle();
	const cells = texts(page, '#le-board-table td');
	assert.ok(cells.includes('a (different on macOS, Linux)'));
	assert.ok(cells.includes('(different on Linux)'), 'a key only another system maps');
	page.choose('#le-scope', 'macos');
	assert.deepEqual(
		[mark('KeyA'), notes('#layout-editor')],
		[null, []],
		'one system: no comparison'
	);
});

test('the key names follow the system edited, else this computer’s', async () => {
	const named = async (platform, scope) => {
		const page = await openSource(SOURCE, { host: { platform } });
		if (scope) page.choose('#le-scope', scope);
		return button(page, 'MetaLeft').getAttribute('aria-label').split(',')[0];
	};
	assert.deepEqual(
		[
			await named(undefined),
			await named('macos'),
			await named('windows'),
			await named('windows', 'macos')
		],
		['Win / ⌘ / Super: row 5', '⌘: row 5', 'Win: row 5', '⌘: row 5']
	);
});

test('a dead key clicked is chosen for editing, not entered', async () => {
	const page = await openSource(SOURCE);
	await page.selectKey('KeyB');
	assert.equal(page.get('#le-kind').value, 'dead_key');
	assert.equal(page.get('#le-board .keyviz-dead-panel').hasAttribute('hidden'), true);
	assert.equal(drawn(page, 'KeyA')[2], 'a: a (different on macOS, Linux)');
});

test('a key chosen without the focus is where the Tab key enters the board', async () => {
	const page = await openSource(SOURCE);
	// As Safari does: a click does not focus a button.
	page.fire(button(page, 'KeyD'), 'click');
	const stops = page.$$('#le-board [data-code]').filter((group) => {
		const inside = group.querySelector('.keyviz-button');
		return inside && inside.getAttribute('tabindex') === '0';
	});
	assert.deepEqual(
		stops.map((group) => group.getAttribute('data-code')),
		['KeyD']
	);
});

test('a kept import offers only the tools that read it, and no key does anything', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await page.openTool('layers');
	await page.openFile('k.keylayout', file.bytes);
	assert.deepEqual(texts(page, '.le-tool-tab'), [
		'Layout details',
		'Versions',
		'Navigation layer',
		'Export and downloads',
		'Stickers',
		'Help'
	]);
	assert.equal(page.get('.le-tool-tab.active').textContent, 'Layout details');
	assert.ok(page.$('#le-meta'));
	assert.deepEqual(drawn(page, 'KeyA'), ['', 'row 3, key 2', 'KeyA']);
	key(page, 'keydown', 'KeyA');
	page.editor.render();
	assert.equal(output(page), '');
});

test('a board without its drawing or image scripts says so or leaves the buttons out', async () => {
	const page = await openSource(SOURCE);
	page.run('window.LAYOUT_BOARD_IMAGE = undefined;');
	page.editor.render();
	assert.equal(page.$('.la-image-buttons'), null);
	page.run('window.LAYOUT_KEYVIZ = undefined;');
	assert.throws(() => page.editor.render(), {
		message: 'layout editor: keyviz_board.js is not loaded'
	});
});
