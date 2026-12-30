// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-physical.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Remap, Shortcuts and Tap-Hold
 * DESCRIPTION:
 * The three editors of what a physical key does beside the characters it types:
 * acting as another key, sending another chord, and holding for a layer or a
 * modifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { onKey, undoStep, texts, choices } = require('../lib/mutation-layout-editor-keys.cjs');

const boardKey = (page, code) => page.get(`#le-board [data-code="${code}"]`);
const classes = (page, code) => boardKey(page, code).getAttribute('class').split(' ');

// ===============================
// ======= 1/ Remapping ==========
// ===============================

test('a key is remapped, disabled, then given back', async () => {
	const page = await onKey('CapsLock');
	assert.equal(page.get('#le-remap').value, '__none');
	const offered = choices(page, '#le-remap');
	assert.deepEqual(offered.slice(0, 3), [
		['__none', 'Not remapped'],
		['', 'Disabled key'],
		['Escape', 'Esc']
	]);
	assert.equal(
		offered.some(([code]) => code === 'CapsLock'),
		false
	);
	page.click('#le-group-remap summary');
	page.choose('#le-remap', 'Escape');
	assert.deepEqual(page.doc().remap, { CapsLock: 'Escape' });
	assert.equal(undoStep(page), 'remap key Caps Lock');
	assert.equal(page.get('#le-remap').value, 'Escape');
	assert.equal(classes(page, 'CapsLock').includes('le-remapped'), true);
	assert.equal(classes(page, 'Tab').includes('le-remapped'), false);
	page.choose('#le-remap', '');
	assert.deepEqual(page.doc().remap, { CapsLock: '' });
	assert.equal(page.get('#le-remap').value, '');
	page.choose('#le-remap', '__none');
	assert.equal(page.doc().remap, undefined);
});

// ===============================
// ======= 2/ Tap and hold =======
// ===============================

async function tapHoldOf(code) {
	const page = await onKey(code);
	page.click('#le-group-tap_hold summary');
	return page;
}

test('a new tap-hold offers each layer and modifier, with empty fields', async () => {
	const page = await tapHoldOf('CapsLock');
	const offered = choices(page, '#le-hold');
	assert.deepEqual(offered[2], ['layer:shift', 'the layer shift']);
	assert.deepEqual(offered.at(-1), ['modifier:kana', 'the modifier kana']);
	assert.equal(offered.length, 13);
	assert.equal(page.get('#le-tap-text').value, '');
	assert.equal(page.get('#le-threshold').value, '');
	assert.equal(page.get('#le-threshold').getAttribute('min'), '1');
	assert.equal(page.get('#le-threshold').getAttribute('max'), '10000');
	assert.equal(page.get('#le-threshold').getAttribute('step'), '10');
	assert.equal(page.$('#le-tap-hold-remove'), null);
});

test('a tap-hold taps the key itself and holds a layer', async () => {
	const page = await tapHoldOf('CapsLock');
	page.choose('#le-hold', 'layer:shift');
	page.type('#le-threshold', '200');
	page.click('#le-tap-hold-apply');
	assert.deepEqual(page.doc().tap_holds, [
		{ key: 'CapsLock', tap: { key: 'CapsLock' }, threshold_ms: 200, hold_layer: 'shift' }
	]);
	assert.equal(undoStep(page), 'change the tap-hold of key Caps Lock');
	assert.equal(page.get('#le-hold').value, 'layer:shift');
	assert.equal(page.get('#le-tap-text').value, '');
	assert.equal(page.get('#le-threshold').value, '200');
});

test('a tap-hold taps a text and holds a modifier, then is removed', async () => {
	const page = await tapHoldOf('CapsLock');
	page.choose('#le-hold', 'modifier:control');
	page.type('#le-tap-text', 'é');
	page.type('#le-threshold', '150');
	page.click('#le-tap-hold-apply');
	assert.deepEqual(page.doc().tap_holds, [
		{ key: 'CapsLock', tap: { text: 'é' }, threshold_ms: 150, hold_modifier: 'control' }
	]);
	assert.equal(page.get('#le-hold').value, 'modifier:control');
	assert.equal(page.get('#le-tap-text').value, 'é');
	page.click('#le-tap-hold-remove');
	assert.equal(page.doc().tap_holds, undefined);
	assert.equal(undoStep(page), 'change the tap-hold of key Caps Lock');
});

test('a tap-hold without a valid threshold is refused with its range', async () => {
	const page = await tapHoldOf('CapsLock');
	page.click('#le-tap-hold-apply');
	assert.equal(page.message().kind, 'error');
	assert.match(page.message().text, /10/);
	assert.equal(page.doc().tap_holds, undefined);
});

// ===============================
// ======= 3/ Shortcuts ==========
// ===============================

/** A key's shortcut editor, unfolded. */
async function shortcutsOf(code) {
	const page = await onKey(code);
	page.click('#le-group-shortcuts summary');
	return page;
}

const modifierBox = (page, side, id) => page.get(`#le-shortcut-${side} input[value="${id}"]`);
const chords = (page) => page.$$('#le-shortcuts li').map((li) => li.getAttribute('data-chord'));

function addChord(page, modifiers, sendKey, sent = []) {
	for (const id of modifiers) page.check(modifierBox(page, 'from', id), true);
	if (sendKey) page.choose('#le-shortcut-send', sendKey);
	for (const id of sent) page.check(modifierBox(page, 'to', id), true);
	page.click('#le-shortcut-add');
}

test('a key with no override says so, and offers to act as another', async () => {
	const page = await shortcutsOf('KeyB');
	assert.equal(
		page.text('#le-shortcut-none'),
		'No override: every combination of modifiers acts as on the base key.'
	);
	assert.equal(page.get('#le-shortcut-key').value, '');
	const offered = choices(page, '#le-shortcut-key');
	assert.deepEqual(offered[0], ['', 'same as the base key']);
	assert.equal(
		offered.some(([code]) => code === 'KeyB'),
		false
	);
	assert.deepEqual(
		offered.find(([code]) => code === 'KeyC'),
		['KeyC', 'J']
	);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyB');
	assert.deepEqual(texts(page, '#le-shortcut-from label'), [
		'Shift',
		'Ctrl',
		'Alt',
		'Win / ⌘ / Super',
		'Caps Lock',
		'kana'
	]);
	assert.equal(page.text('#le-shortcut-add'), 'Add');
	assert.equal(page.$('#le-shortcut-cancel'), null);
});

test('« act as » a key is written for every other combination, then cleared', async () => {
	const page = await shortcutsOf('KeyB');
	page.choose('#le-shortcut-key', 'KeyC');
	assert.deepEqual(page.doc().keys, { KeyB: { shortcut_key: 'KeyC' } });
	assert.equal(undoStep(page), 'change the shortcuts of key k');
	assert.equal(page.get('#le-shortcut-key').value, 'KeyC');
	page.choose('#le-shortcut-key', '');
	assert.equal(page.doc().keys, undefined);
});

test('« Pick on the keyboard » takes the next key clicked', async () => {
	const page = await shortcutsOf('KeyB');
	const pick = () => page.get('#le-shortcut-key-pick');
	assert.equal(pick().getAttribute('aria-pressed'), 'false');
	assert.equal(pick().getAttribute('class'), null);
	page.click(pick());
	assert.equal(pick().textContent, 'Click the key to act as…');
	assert.equal(pick().getAttribute('aria-pressed'), 'true');
	assert.equal(pick().getAttribute('class'), 'primary');
	assert.equal(classes(page, 'KeyC').includes('le-pickable'), true);
	assert.equal(classes(page, 'KeyB').includes('le-pickable'), false);
	await page.selectKey('KeyC');
	assert.deepEqual(page.doc().keys, { KeyB: { shortcut_key: 'KeyC' } });
	assert.equal(page.text('#le-inspector h2'), 'k');
	assert.equal(undoStep(page), 'change the shortcuts of key k');
	assert.equal(classes(page, 'KeyC').includes('le-pickable'), false);
});

test('picking is given up by the same button, or by the key itself', async () => {
	const page = await shortcutsOf('KeyB');
	page.click('#le-shortcut-key-pick');
	page.click('#le-shortcut-key-pick');
	assert.equal(page.text('#le-shortcut-key-pick'), 'Pick on the keyboard');
	await page.selectKey('KeyC');
	assert.equal(page.text('#le-inspector h2'), 'j');
	assert.equal(page.doc().keys, undefined);
	await page.selectKey('KeyB');
	page.click('#le-shortcut-key-pick');
	await page.selectKey('KeyB');
	assert.equal(page.text('#le-shortcut-key-pick'), 'Pick on the keyboard');
	assert.equal(page.doc().keys, undefined);
});

test('an override sends a chord on the combination ticked', async () => {
	const page = await shortcutsOf('KeyB');
	addChord(page, ['control', 'shift'], 'KeyC', ['alt']);
	assert.deepEqual(page.doc().shortcuts, [
		{ key: 'KeyB', modifiers: ['control', 'shift'], send_key: 'KeyC', send_modifiers: ['alt'] }
	]);
	assert.deepEqual(chords(page), ['control+shift']);
	assert.match(page.text('#le-shortcuts li'), /^Ctrl \+ Shift \+ k → Alt \+ j /);
	assert.equal(page.$('#le-shortcut-none'), null);
	assert.equal(undoStep(page), 'change the shortcuts of key k');
	assert.equal(modifierBox(page, 'from', 'control').checked, false);
});

test('an override without a modifier is refused', async () => {
	const page = await shortcutsOf('KeyB');
	page.click('#le-shortcut-add');
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'Choose at least one modifier for the combination.'
	});
	assert.equal(page.doc().shortcuts, undefined);
});

test('the choices survive a redraw before « Add », and not another key', async () => {
	const page = await shortcutsOf('KeyB');
	page.check(modifierBox(page, 'from', 'alt'), true);
	page.check(modifierBox(page, 'from', 'meta'), true);
	page.check(modifierBox(page, 'from', 'meta'), false);
	page.check(modifierBox(page, 'to', 'shift'), true);
	page.choose('#le-shortcut-send', 'KeyC');
	page.choose('#le-scope', 'linux');
	assert.equal(modifierBox(page, 'from', 'alt').checked, true);
	assert.equal(modifierBox(page, 'from', 'meta').checked, false);
	assert.equal(modifierBox(page, 'to', 'shift').checked, true);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyC');
	await page.selectKey('KeyC');
	assert.equal(modifierBox(page, 'from', 'alt').checked, false);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyC');
	assert.equal(modifierBox(page, 'to', 'shift').checked, false);
});

test('« Edit » loads an override, and a new combination replaces it', async () => {
	const page = await shortcutsOf('KeyB');
	addChord(page, ['control'], 'KeyC', ['alt']);
	page.click('.le-shortcut-edit');
	assert.equal(page.text('#le-shortcut-add'), 'Apply');
	assert.equal(modifierBox(page, 'from', 'control').checked, true);
	assert.equal(modifierBox(page, 'to', 'alt').checked, true);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyC');
	page.check(modifierBox(page, 'from', 'control'), false);
	addChord(page, ['meta']);
	assert.deepEqual(page.doc().shortcuts, [
		{ key: 'KeyB', modifiers: ['meta'], send_key: 'KeyC', send_modifiers: ['alt'] }
	]);
	assert.equal(page.text('#le-shortcut-add'), 'Add');
});

test('« Edit » then « Apply » on the same combination keeps one override', async () => {
	const page = await shortcutsOf('KeyB');
	addChord(page, ['control'], 'KeyC');
	addChord(page, ['alt'], 'KeyC');
	page.click('#le-shortcuts li[data-chord="control"] .le-shortcut-edit');
	page.choose('#le-shortcut-send', 'F1');
	page.click('#le-shortcut-add');
	assert.deepEqual(
		page.doc().shortcuts.map((entry) => [entry.modifiers, entry.send_key]),
		[
			[['alt'], 'KeyC'],
			[['control'], 'F1']
		]
	);
});

test('« Cancel » empties the form, and « Remove » takes an override away', async () => {
	const page = await shortcutsOf('KeyB');
	addChord(page, ['control'], 'KeyC');
	page.click('.le-shortcut-edit');
	page.click('#le-shortcut-cancel');
	assert.equal(page.$('#le-shortcut-cancel'), null);
	assert.equal(modifierBox(page, 'from', 'control').checked, false);
	assert.equal(page.get('#le-shortcut-send').value, 'KeyB');
	page.click('.le-shortcut-remove');
	assert.equal(page.doc().shortcuts, undefined);
	assert.equal(undoStep(page), 'change the shortcuts of key k');
});

test('the shortcut view draws what each key acts as and sends', async () => {
	const page = await shortcutsOf('KeyB');
	addChord(page, ['control'], 'KeyC');
	await page.selectKey('KeyC');
	page.choose('#le-shortcut-key', 'KeyB');
	await page.selectKey('KeyD');
	page.choose('#le-shortcut-key', 'KeyB');
	addChord(page, ['alt'], 'F1');
	page.click('#le-shortcut-view');
	const drawn = (code) => boardKey(page, code).querySelector('.keyviz-legend').textContent;
	assert.equal(drawn('KeyB'), '→ j');
	assert.equal(drawn('KeyC'), 'K');
	assert.equal(drawn('KeyD'), 'K +1');
	assert.equal(drawn('KeyF'), '=');
	const title = (code) => boardKey(page, code).querySelector('title').textContent;
	assert.equal(title('KeyB'), 'Ctrl + k → j');
	assert.equal(title('KeyD'), 'e: For every other modifier, act as the key: K\nAlt + e → F1');
	assert.equal(title('KeyF'), 'u: same as the base key');
	assert.equal(classes(page, 'KeyB').includes('le-overridden'), true);
	assert.equal(classes(page, 'KeyC').includes('le-overridden'), true);
	assert.equal(classes(page, 'KeyF').includes('le-same'), true);
	assert.equal(page.$$('#le-group-shortcuts').length, 1);
	assert.equal(page.get('#le-group-shortcuts').localName, 'section');
});
