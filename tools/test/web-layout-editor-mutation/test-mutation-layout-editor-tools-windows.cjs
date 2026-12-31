// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-windows.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Windows Options and Modifiers
 * DESCRIPTION:
 * The « Windows options » tool (.klc identification, layout flags, NLS special
 * functions) and the « Modifiers » tool: what each button writes in the
 * layout, what they list and what Undo then calls the step.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

async function opened(tool) {
	const page = await boot();
	await page.openTool(tool);
	return page;
}

const items = (page, list) => page.$$(`${list} li`).map((item) => item.textContent);
const values = (page, ids) => ids.map((id) => page.get(id).value);
const KLC = ['#le-win-locale', '#le-win-layout-id', '#le-win-dll-name'];
const undo = (page) => page.get('#le-undo').title;

// ==============================
// ======= 1/ The .klc ==========
// ==============================

test('the .klc identification is written and shown again, spaces trimmed', async () => {
	const page = await opened('windows');
	assert.deepEqual(values(page, KLC), ['', '', '']);
	assert.deepEqual(
		KLC.map((id) => page.get(id).getAttribute('placeholder')),
		['fr-FR', '0000040c', 'kbdmine']
	);
	page.type(KLC[0], ' fr-FR ');
	page.type(KLC[1], '0000040c');
	page.type(KLC[2], 'kbdmine ');
	page.click('#le-win-klc-apply');
	assert.equal(page.message(), null);
	assert.deepEqual(page.doc().exports.windows, {
		locale: 'fr-FR',
		layout_id: '0000040c',
		dll_name: 'kbdmine'
	});
	assert.deepEqual(values(page, KLC), ['fr-FR', '0000040c', 'kbdmine']);
	assert.match(undo(page), /export/i);
});

test('three empty fields take the identification away; a partial one is refused', async () => {
	const page = await opened('windows');
	const fill = (entries) => {
		entries.forEach((value, index) => page.type(KLC[index], value));
		page.click('#le-win-klc-apply');
	};
	fill(['fr-FR', '0000040c', 'kbdmine']);
	fill(['fr-FR', '', '']);
	assert.equal(page.message().kind, 'error');
	assert.equal(page.doc().exports.windows.dll_name, 'kbdmine');
	fill(['', '', '  ']);
	assert.equal(page.doc().exports.windows, undefined);
});

// ====================================
// ======= 2/ Flags and NLS ===========
// ====================================

test('the flags are split on commas and spaces', async () => {
	const page = await opened('windows');
	const flags = () => page.get('#le-win-flags');
	assert.equal(flags().value, '');
	assert.equal(flags().getAttribute('placeholder'), 'kllf_altgr');
	page.type('#le-win-flags', ' kllf_altgr,, shiftlock  ');
	page.click('#le-win-flags-apply');
	assert.deepEqual(page.doc().windows.flags, ['kllf_altgr', 'shiftlock']);
	assert.equal(flags().value, 'kllf_altgr, shiftlock');
	assert.match(undo(page), /export/i);
});

test('the key lists name every character key, the parameter with « None » first', async () => {
	const page = await opened('windows');
	const names = (id) => Array.from(page.get(id).options, (o) => [o.value, o.textContent]);
	const keys = names('#le-nls-key');
	assert.deepEqual(keys.slice(0, 2), [
		['Escape', 'Esc'],
		['F1', 'F1']
	]);
	assert.deepEqual(names('#le-nls-parameter'), [['', 'None'], ...keys]);
	assert.equal(page.get('#le-nls-parameter').value, '');
	assert.deepEqual(
		page.$$('#le-windows input[type="checkbox"]').map((box) => box.value),
		['shift', 'control', 'alt', 'meta', 'caps_lock', 'kana']
	);
});

test('an NLS function is added with its ticked modifiers, and removed', async () => {
	const page = await opened('windows');
	const tick = (value) => page.check(`#le-windows input[value="${value}"]`, true);
	page.choose('#le-nls-key', 'KeyA');
	tick('shift');
	tick('alt');
	page.type('#le-nls-function', '  kana_toggle ');
	page.click('#le-nls-add');
	assert.deepEqual(page.doc().windows.nls, [
		{ key: 'KeyA', modifiers: ['shift', 'alt'], function: 'kana_toggle' }
	]);
	assert.deepEqual(items(page, '#le-nls-list'), ['shift+alt+a → kana_toggle Remove']);
	assert.equal(page.get('#le-nls-list button').getAttribute('class'), 'danger');
	page.choose('#le-nls-key', 'KeyB');
	page.choose('#le-nls-parameter', 'KeyC');
	page.type('#le-nls-function', 'other');
	page.click('#le-nls-add');
	assert.deepEqual(page.doc().windows.nls[1], {
		key: 'KeyB',
		modifiers: [],
		function: 'other',
		parameter_key: 'KeyC'
	});
	assert.equal(items(page, '#le-nls-list')[1], 'k → other Remove');
	page.click('#le-nls-list button');
	assert.deepEqual(
		page.doc().windows.nls.map((entry) => entry.key),
		['KeyB']
	);
	assert.match(undo(page), /export/i);
});

test('the Windows tool says what it is for', async () => {
	const page = await opened('windows');
	assert.equal(page.text('#le-windows h2'), 'Windows options');
	assert.deepEqual(
		page.$$('#le-windows .le-note').map((note) => note.textContent),
		[
			'The Windows .klc needs a language tag, a language LCID and a DLL name.',
			'Layout flags and NLS special functions only apply to the Windows layout.'
		]
	);
	assert.equal(page.get('#le-nls-function').getAttribute('placeholder'), 'kana_toggle');
});

// ==============================
// ======= 3/ Modifiers =========
// ==============================

test('a modifier of one’s own is added with its mode and keys, listed and removed', async () => {
	const page = await opened('modifiers');
	assert.deepEqual(items(page, '#le-modifiers'), []);
	assert.deepEqual(
		Array.from(page.get('#le-mod-mode').options, (o) => [o.value, o.textContent]),
		[
			['held', 'held'],
			['locked', 'locked']
		]
	);
	assert.equal(page.get('#le-mod-mode').value, 'held');
	page.type('#le-mod-id', ' roya ');
	page.type('#le-mod-keys', ' ScrollLock,, F13 ');
	page.click('#le-mod-add');
	assert.deepEqual(page.doc().modifiers, [
		{ id: 'roya', mode: 'held', keys: ['ScrollLock', 'F13'] }
	]);
	assert.deepEqual(items(page, '#le-modifiers'), ['roya (held): ScrollLock, F13 Remove']);
	assert.match(undo(page), /modifier roya/);
	page.type('#le-mod-id', 'loya');
	page.choose('#le-mod-mode', 'locked');
	page.type('#le-mod-keys', 'F14');
	page.click('#le-mod-add');
	assert.equal(items(page, '#le-modifiers')[1], 'loya (locked): F14 Remove');
	assert.match(undo(page), /modifier loya/);
	const [remove] = page.$$('#le-modifiers li button');
	assert.equal(remove.getAttribute('class'), 'danger');
	page.click(remove);
	assert.deepEqual(
		page.doc().modifiers.map((entry) => entry.id),
		['loya']
	);
	assert.match(undo(page), /modifier roya/);
});

test('the modifier form names its fields', async () => {
	const page = await opened('modifiers');
	assert.equal(page.text('#le-modifiers h2'), 'Modifiers');
	assert.equal(
		page.text('#le-modifiers .le-note'),
		'Add your own modifiers (Kana, Roya, Loya…), held or locked, then layers that use them.'
	);
	assert.equal(page.get('#le-mod-id').getAttribute('placeholder'), 'modifier identifier');
	assert.equal(page.get('#le-mod-keys').getAttribute('placeholder'), 'IntlBackslash');
	assert.equal(page.text('#le-mod-add'), 'Add');
});
