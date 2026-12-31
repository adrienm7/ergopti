// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-systems.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Held Keys, Systems, Labels and Focus
 * DESCRIPTION:
 * What the preview types with a modifier held before it had the focus and for
 * the system edited or for every one, how a key without a character is named, and
 * where the focus and the tool tabs go.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	layer,
	openSource,
	key,
	strike,
	output
} = require('../lib/mutation-layout-editor-tools.cjs');
const { applyMapping, choices } = require('../lib/mutation-layout-editor-keys.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }, KeyB = { text = "b" }');
// A layer a modifier of the user's reaches: the preview emulates it for one system.
const SYSTEMS =
	BASE +
	'[[modifiers]]\nid = "nav"\nmode = "held"\nkeys = ["CapsLock"]\n' +
	layer('nav', ['nav'], 'KeyA = { text = "n" }') +
	'[layers.platform_keys]\nmacos = { KeyA = { text = "m" } }\nlinux = { KeyA = { text = "l" } }\n';

/** Records what a method of every element is called with, until the test ends. */
function recorded(t, page, name, usual) {
	const proto = Object.getPrototypeOf(page.get('#le-undo'));
	const before = proto[name];
	const calls = [];
	t.after(() => (proto[name] = before));
	proto[name] = function call(options) {
		calls.push({ id: this.id, options: JSON.stringify(options) });
		return usual ? before.call(this, options) : undefined;
	};
	return calls;
}

// ===============================
// ======= 1/ The preview ========
// ===============================

for (const [flag, id] of [
	['ctrlKey', 'control'],
	['metaKey', 'meta'],
	['altKey', 'alt']
]) {
	test(`a ${id} key pressed before the field had focus reaches its layer`, async () => {
		const page = await openSource(BASE + layer('held', [id], 'KeyA = { text = "h" }'));
		key(page, 'keydown', 'KeyA', { [flag]: true });
		key(page, 'keyup', 'KeyA');
		strike(page, 'KeyA');
		assert.equal(output(page), 'ha');
	});
}

test('the preview types for the system edited, else what every system shares first', async () => {
	const page = await openSource(SYSTEMS, { host: { platform: 'linux' } });
	const typed = () => {
		page.click('#le-preview-clear');
		key(page, 'keydown', 'CapsLock');
		strike(page, 'KeyA');
		key(page, 'keyup', 'CapsLock');
		return output(page);
	};
	assert.equal(typed(), 'n', 'as drawn: the shared mapping, not this system’s own');
	page.choose('#le-scope', 'linux');
	assert.equal(typed(), 'l');
	page.choose('#le-scope', 'macos');
	assert.equal(typed(), 'm');
	page.choose('#le-scope', 'windows');
	assert.equal(typed(), 'n');
});

test('a modifier on a key no driver sees holds nothing in the preview either', async () => {
	const page = await openSource(SYSTEMS.replace('CapsLock', 'ScrollLock'));
	key(page, 'keydown', 'ScrollLock');
	strike(page, 'KeyA');
	assert.equal(output(page), 'a');
});

// ===============================
// ======= 2/ Names ==============
// ===============================

test('a key acting as a letter shows it in capitals, or its place when it has none', async () => {
	const page = await openSource(
		layer('base', [], 'KeyB = { text = "j" }') +
			'[keys.KeyD]\nshortcut_key = "KeyB"\n[keys.KeyE]\nshortcut_key = "KeyC"\n'
	);
	page.click('#le-shortcut-view');
	assert.equal(page.keyText('KeyD').endsWith('J'), true);
	assert.equal(page.keyText('KeyE').endsWith('C'), true);
	assert.equal(page.keyText('KeyE').includes('KeyC'), false);
});

test('a dead key is offered by its name', async () => {
	const page = await openSource(
		BASE +
			'[[dead_keys]]\nid = "acute"\nname = "Acute accent"\nterminator = "´"\n' +
			'rules = [{ input = "a", text = "á" }]\n' +
			'[[dead_keys]]\nid = "grave"\nterminator = "`"\nrules = [{ input = "a", text = "à" }]\n'
	);
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'dead_key');
	assert.deepEqual(choices(page, '#le-dead'), [
		['acute', 'Acute accent'],
		['grave', 'grave']
	]);
});

test('a magic key shows its own table, not the first of the layout', async () => {
	const page = await openSource(BASE);
	await page.selectKey('KeyA');
	applyMapping(page, 'magic', { '#le-magic-table': 'one' });
	await page.selectKey('KeyB');
	applyMapping(page, 'magic', { '#le-magic-table': 'two' });
	assert.equal(page.get('#le-magic-table').value, 'two');
	assert.equal(page.text('#le-magic-title'), 'Rules of the table two');
});

test('a key given nothing to do is left without a mapping', async () => {
	const page = await openSource(BASE);
	await page.selectKey('KeyC');
	assert.equal(page.get('#le-kind').value, 'none');
	page.click('#le-apply');
	assert.equal(page.doc().layers[0].keys.KeyC, undefined);
});

test('a version is dated in the language of the page', async () => {
	const page = await boot();
	page.document.documentElement.lang = 'de';
	await page.openTool('versions');
	page.click('#le-version-save');
	assert.match(page.text('#le-versions-table time'), /^15\.01\.2026, 13:00$/);
});

test('the version compared and the one the layout comes from are each marked', async () => {
	const page = await openSource(BASE);
	await page.openTool('versions');
	page.click('#le-version-save');
	page.click('#le-version-diff-0');
	assert.equal(
		page.get('#le-versions-table tbody tr').getAttribute('class'),
		'le-version-shown le-version-base'
	);
});

// ===============================
// ======= 3/ Focus and view =====
// ===============================

test('« Manage layers… » brings the tab of the layers into view', async (t) => {
	const page = await openSource(BASE);
	const calls = recorded(t, page, 'scrollIntoView');
	page.click('#le-manage-layers');
	assert.deepEqual(calls, [{ id: 'le-tool-tab-layers', options: '{"block":"nearest"}' }]);
});

test('a render gives the focus back without scrolling the page', async (t) => {
	const page = await openSource(BASE);
	page.get('#le-save').focus();
	const calls = recorded(t, page, 'focus', true);
	page.editor.render();
	assert.deepEqual(calls, [{ id: 'le-save', options: '{"preventScroll":true}' }]);
	assert.equal(page.active, page.get('#le-save'));
});

test('a control of the side panel without a name of its own keeps the focus', async () => {
	const page = await openSource(BASE);
	const button = page.document.createElement('button');
	page.get('#le-side-slot').append(button);
	button.focus();
	page.editor.render();
	assert.equal(page.active, button);
});
