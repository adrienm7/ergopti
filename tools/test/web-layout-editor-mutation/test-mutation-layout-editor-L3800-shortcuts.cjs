// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-L3800-shortcuts.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Shortcuts of a Key
 * DESCRIPTION:
 * The « Shortcuts » group of the key panel: the key every other combination
 * acts as, the overrides listed with Edit and Remove, the form adding one, and
 * the choices kept over a redraw. Also the « acts as » list of the key itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot, plain } = require('../lib/mutation-layout-editor-page.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { outline, onKey, choices, undoStep } = require('../lib/mutation-l3800-panels.cjs');

const GROUP = '#le-group-shortcuts';
const MODIFIERS = [
	['shift', 'Shift'],
	['control', 'Ctrl'],
	['alt', 'Alt'],
	['meta', 'Win / ⌘ / Super'],
	['caps_lock', 'Caps Lock'],
	['kana', 'kana']
];

/** A key panel with its shortcuts group unfolded. */
async function shortcuts(code = 'KeyC', options) {
	const page = await onKey(code, options);
	unfold(page);
	return page;
}

function unfold(page) {
	if (!page.get(GROUP).open) page.click(`${GROUP} > summary`);
}

const box = (group, id) => `[data-group="${group}"][value="${id}"]`;
const checked = (page, group) =>
	page
		.$$(`[data-group="${group}"]`)
		.filter((input) => input.checked)
		.map((input) => input.value);
const written = (page) => plain(page.doc().shortcuts || []);
const rows = (page) =>
	page
		.$$('#le-shortcuts li')
		.map((li) => [li.getAttribute('data-chord'), li.firstChild.textContent]);

/** Adds an override through the form. */
function add(page, from, send, to = []) {
	for (const id of from) page.check(box('from', id), true);
	for (const id of to) page.check(box('to', id), true);
	page.choose('#le-shortcut-send', send);
	page.click('#le-shortcut-add');
}

const checks = (group) =>
	MODIFIERS.map(([id, label]) => [
		`label class=le-check title=${id}`,
		[`input type=checkbox value=${id} data-group=${group}`],
		label
	]);

/** The group of a key with no override, its two long key lists shortened. */
const emptyForm = (code) => [
	[
		'div class=le-act-as id=le-act-as',
		'ACT',
		'PICK',
		[
			'p class=le-note',
			'Ctrl, Alt, Win or Cmd and their mixes; Base, Shift, AltGr and Shift + AltGr keep ' +
				'typing their characters.'
		]
	],
	['h4 class=le-advanced', 'Per combination (advanced)'],
	[
		'p class=le-note id=le-shortcut-none',
		'No override: every combination of modifiers acts as on the base key.'
	],
	['ul class=le-list le-shortcut-list id=le-shortcuts'],
	['p class=le-note id=le-shortcut-from-label', 'When held with:'],
	[
		'p class=le-checks id=le-shortcut-from role=group aria-labelledby=le-shortcut-from-label',
		...checks('from')
	],
	['p class=le-note id=le-shortcut-to-label', 'sends:'],
	`SEND ${code}`,
	[
		'p class=le-checks id=le-shortcut-to role=group aria-labelledby=le-shortcut-to-label',
		...checks('to')
	],
	['button type=button id=le-shortcut-add class=primary', 'Add']
];

/** The group's outline, the parts holding every key replaced by a mark. */
function formOf(page) {
	const [, , ...parts] = outline(page.get(GROUP));
	return parts.map((part) => {
		if (part[0].startsWith('div class=le-act-as')) return [part[0], 'ACT', 'PICK', part[3]];
		if (part[0].startsWith('select')) return `SEND ${page.get('#le-shortcut-send').value}`;
		return part;
	});
}

// ============================
// ======= 1/ The group =======
// ============================

test('the group of a key shows the simple choice, then the form of one override', async () => {
	const page = await shortcuts();
	const [name, summary] = outline(page.get(GROUP));
	assert.equal(name, 'details class=le-group id=le-group-shortcuts open=');
	assert.deepEqual(summary, ['summary', 'Shortcuts']);
	assert.deepEqual(formOf(page), emptyForm('KeyC'));
});

test('the two parts of « act as » and their words', async () => {
	const page = await shortcuts();
	const [, label, pick] = outline(page.get('#le-act-as'));
	assert.deepEqual(label.slice(0, 2), [
		'label class=le-field',
		'For every other modifier, act as the key:'
	]);
	assert.deepEqual(label[2], [
		'select id=le-shortcut-key holds:',
		['option value= selected=', 'same as the base key'],
		['option value=Escape', 'Esc'],
		'… 111 in all',
		['option value=AudioVolumeUp', 'Volume +']
	]);
	assert.deepEqual(pick, [
		'button type=button id=le-shortcut-key-pick aria-pressed=false',
		'Pick on the keyboard'
	]);
});

test('every physical key but this one can be acted as, a letter by its capital', async () => {
	const page = await shortcuts();
	const act = choices(page, '#le-shortcut-key');
	const values = act.map(([value]) => value);
	assert.equal(values.includes('KeyC'), false);
	assert.equal(values.includes('MouseLeft'), false);
	assert.deepEqual(
		act.find(([value]) => value === 'KeyA'),
		['KeyA', 'A']
	);
	const send = choices(page, '#le-shortcut-send');
	assert.equal(send.length, 111);
	assert.equal(
		send.some(([value]) => value === 'MouseLeft'),
		false
	);
	assert.deepEqual(send[0], ['Escape', 'Esc']);
	assert.deepEqual(
		send.find(([value]) => value === 'KeyA'),
		['KeyA', 'a']
	);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyC');
});

test('in the shortcut view the group is a section of its own, never folded', async () => {
	const page = await boot();
	page.click('#le-shortcut-view');
	await page.selectKey('KeyC');
	const [name, title, ...rest] = outline(page.get(GROUP));
	assert.equal(name, 'section class=le-group id=le-group-shortcuts');
	assert.deepEqual(title, ['h3', 'Shortcuts']);
	assert.equal(rest.length, emptyForm('KeyC').length);
});

// ====================================
// ======= 2/ Acting as a key =========
// ====================================

test('« act as » writes the key, and « same as the base key » takes it back', async () => {
	const page = await shortcuts();
	page.choose('#le-shortcut-key', 'KeyV');
	assert.deepEqual(plain(page.doc().keys), { KeyC: { shortcut_key: 'KeyV' } });
	assert.equal(page.get('#le-shortcut-key').value, 'KeyV');
	assert.equal(undoStep(page), 'change the shortcuts of key j');
	page.choose('#le-shortcut-key', '');
	assert.equal(page.doc().keys, undefined);
	assert.equal(undoStep(page), 'change the shortcuts of key j');
});

test('« Pick on the keyboard » arms and disarms', async () => {
	const page = await shortcuts();
	const pick = () => outline(page.get('#le-shortcut-key-pick'));
	page.click('#le-shortcut-key-pick');
	assert.deepEqual(pick(), [
		'button type=button id=le-shortcut-key-pick class=primary aria-pressed=true',
		'Click the key to act as…'
	]);
	page.click('#le-shortcut-key-pick');
	assert.deepEqual(pick(), [
		'button type=button id=le-shortcut-key-pick aria-pressed=false',
		'Pick on the keyboard'
	]);
});

// =====================================
// ======= 3/ The overrides ============
// =====================================

test('the form keeps its choices over a redraw, and forgets them on another key', async () => {
	const page = await shortcuts();
	page.check(box('from', 'shift'), true);
	page.check(box('from', 'control'), true);
	page.check(box('from', 'shift'), false);
	page.check(box('to', 'alt'), true);
	page.choose('#le-shortcut-send', 'KeyV');
	page.click('#le-shortcut-key-pick');
	page.click('#le-shortcut-key-pick');
	assert.deepEqual(checked(page, 'from'), ['control']);
	assert.deepEqual(checked(page, 'to'), ['alt']);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyV');
	await page.selectKey('KeyA');
	unfold(page);
	assert.deepEqual(checked(page, 'from'), []);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyA');
});

test('an override is added with what was chosen, listed, and the form emptied', async () => {
	const page = await shortcuts();
	for (const id of ['shift', 'control', 'alt']) page.check(box('from', id), true);
	page.check(box('from', 'alt'), false);
	page.check(box('to', 'meta'), true);
	page.check(box('to', 'meta'), false);
	add(page, [], 'KeyV', ['control']);
	assert.deepEqual(written(page), [
		{ key: 'KeyC', modifiers: ['shift', 'control'], send_key: 'KeyV', send_modifiers: ['control'] }
	]);
	assert.deepEqual(rows(page), [['control+shift', 'Shift + Ctrl + j → Ctrl + , ']]);
	assert.equal(page.$('#le-shortcut-none'), null);
	assert.equal(undoStep(page), 'change the shortcuts of key j');
	assert.deepEqual(checked(page, 'from'), []);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyC');
	assert.deepEqual(outline(page.get('#le-shortcuts li')).slice(2), [
		['button type=button class=le-shortcut-edit', 'Edit'],
		['button type=button class=danger le-shortcut-remove', 'Remove']
	]);
});

test('an override without a modifier is refused', async () => {
	const page = await shortcuts();
	const before = page.source();
	page.click('#le-shortcut-add');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'Choose at least one modifier for the combination.'
	});
	assert.equal(page.source(), before);
});

test('« Edit » fills the form, and a new combination replaces the old one', async () => {
	const page = await shortcuts();
	add(page, ['control'], 'KeyV', ['shift']);
	page.click('.le-shortcut-edit');
	assert.deepEqual(checked(page, 'from'), ['control']);
	assert.deepEqual(checked(page, 'to'), ['shift']);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyV');
	assert.deepEqual(outline(page.get('#le-shortcut-add')), [
		'button type=button id=le-shortcut-add class=primary',
		'Apply'
	]);
	assert.deepEqual(outline(page.get('#le-shortcut-cancel')), [
		'button type=button id=le-shortcut-cancel',
		'Cancel'
	]);
	page.check(box('from', 'control'), false);
	add(page, ['alt'], 'KeyB');
	assert.deepEqual(written(page), [
		{ key: 'KeyC', modifiers: ['alt'], send_key: 'KeyB', send_modifiers: ['shift'] }
	]);
	assert.equal(page.$('#le-shortcut-cancel'), null);
	assert.equal(page.text('#le-shortcut-add'), 'Add');
});

test('an edit keeping the combination keeps one override', async () => {
	const page = await shortcuts();
	add(page, ['control', 'shift'], 'KeyV');
	page.click('.le-shortcut-edit');
	add(page, [], 'KeyB');
	assert.deepEqual(written(page), [
		{ key: 'KeyC', modifiers: ['control', 'shift'], send_key: 'KeyB', send_modifiers: [] }
	]);
});

test('« Cancel » and another key drop the override being edited', async () => {
	const page = await shortcuts();
	add(page, ['control'], 'KeyV');
	page.click('.le-shortcut-edit');
	const before = page.source();
	page.click('#le-shortcut-cancel');
	assert.equal(page.$('#le-shortcut-cancel'), null);
	assert.deepEqual(checked(page, 'from'), []);
	assert.equal(page.source(), before);
	page.click('.le-shortcut-edit');
	await page.selectKey('KeyA');
	unfold(page);
	assert.equal(page.$('#le-shortcut-cancel'), null);
	assert.deepEqual(checked(page, 'from'), []);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyA');
});

test('« Remove » takes the override back, as one step', async () => {
	const page = await shortcuts();
	add(page, ['control'], 'KeyV');
	add(page, ['alt'], 'KeyB');
	page.click('.le-shortcut-remove');
	assert.deepEqual(rows(page), [['alt', 'Alt + j → k ']]);
	assert.equal(undoStep(page), 'change the shortcuts of key j');
});

// A custom modifier may be named as two built-in ones read once joined.
const JOINED = `
[[modifiers]]
id = "controlshift"
mode = "held"
keys = ["ScrollLock"]
`;

test('a combination is not confused with a modifier named like it', async () => {
	const tables = layer('base', [], 'KeyC = { text = "c" }') + JOINED;
	for (const [first, second] of [
		[['control', 'shift'], ['controlshift']],
		[['controlshift'], ['control', 'shift']]
	]) {
		const page = await openSource(tables);
		await page.selectKey('KeyC');
		unfold(page);
		add(page, first, 'KeyV');
		page.click('.le-shortcut-edit');
		for (const id of first) page.check(box('from', id), false);
		add(page, second, 'KeyV');
		assert.deepEqual(
			written(page).map((entry) => entry.modifiers.slice().sort()),
			[second]
		);
	}
});

// ===================================
// ======= 4/ « Acts as » ============
// ===================================

test('the key itself can be made another one, or nothing, and taken back', async () => {
	const page = await onKey('KeyC');
	page.click('#le-group-remap > summary');
	page.choose('#le-remap', 'KeyV');
	assert.deepEqual(plain(page.doc().remap), { KeyC: 'KeyV' });
	assert.equal(undoStep(page), 'remap key j');
	page.choose('#le-remap', '__none');
	assert.equal(page.doc().remap, undefined);
});
