// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-keys-mapping.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — What a Key Types
 * DESCRIPTION:
 * The key panel of the editor page: each kind of mapping as it is written in
 * the document, the fields a key opens on, the case filled on the Shift layer,
 * and one operating system's own mapping.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	onKey,
	mapping,
	applyMapping,
	undoStep,
	texts,
	choices
} = require('../lib/mutation-layout-editor-keys.cjs');

// ===============================
// ======= 1/ The panel ==========
// ===============================

test('the panel names the key, its layer and every kind it can take', async () => {
	const page = await onKey('KeyA');
	assert.equal(page.text('#le-inspector h2'), 'a');
	assert.equal(page.text('#le-inspector h3'), 'On the layer base (Every OS)');
	assert.deepEqual(choices(page, '#le-kind'), [
		['none', 'Nothing (system behavior)'],
		['text', 'Types text'],
		['dead_key', 'Dead key'],
		['action', 'Action'],
		['key', 'Sends another key'],
		['disabled', 'Disabled'],
		['repeat', 'Repeat key'],
		['magic', 'Magic key of the layout']
	]);
	assert.equal(page.get('#le-kind').value, 'text');
	assert.equal(page.get('#le-text').value, 'a');
	assert.equal(page.$('#le-action'), null);
});

test('a key nothing maps opens on « Nothing » with no field', async () => {
	const page = await onKey('KeyA');
	await page.selectKey('Tab');
	assert.equal(page.get('#le-kind').value, 'none');
	for (const id of ['le-text', 'le-dead', 'le-action', 'le-send-key', 'le-repeat'])
		assert.equal(page.$(`#${id}`), null, id);
	page.choose('#le-kind', 'text');
	assert.equal(page.get('#le-text').value, '');
});

test('each kind shows its own fields and no other', async () => {
	const page = await onKey('KeyA');
	const shown = (kind) => {
		page.choose('#le-kind', kind);
		return page.$$('.le-mapping-fields [id]').map((node) => node.id);
	};
	assert.deepEqual(shown('action'), ['le-action']);
	assert.deepEqual(shown('key'), ['le-send-key']);
	assert.deepEqual(shown('dead_key'), ['le-dead']);
	assert.deepEqual(shown('repeat'), ['le-repeat', 'le-repeat-own-text']);
	assert.deepEqual(shown('disabled'), []);
	assert.deepEqual(shown('none'), []);
	page.choose('#le-kind', 'key');
	assert.deepEqual(texts(page, '.le-mapping-fields label'), [
		'shift',
		'control',
		'alt',
		'meta',
		'caps_lock',
		'kana'
	]);
});

// ===============================
// ======= 2/ Applying ===========
// ===============================

test('« Apply » writes each kind of mapping as chosen', async () => {
	const page = await onKey('Tab');
	applyMapping(page, 'text', { '#le-text': 'ab' });
	assert.deepEqual(mapping(page, 'Tab'), { text: 'ab' });
	applyMapping(page, 'disabled');
	assert.deepEqual(mapping(page, 'Tab'), { disabled: true });
	applyMapping(page, 'dead_key', { '#le-dead': 's2_currency' });
	assert.deepEqual(mapping(page, 'Tab'), { dead_key: 's2_currency' });
	applyMapping(page, 'action', { '#le-action': 'arrow_down' });
	assert.deepEqual(mapping(page, 'Tab'), { action: 'arrow_down' });
	applyMapping(page, 'key', { '#le-send-key': 'F1' });
	assert.deepEqual(mapping(page, 'Tab'), { key: 'F1' });
	applyMapping(page, 'none');
	assert.equal(mapping(page, 'Tab'), undefined);
	assert.equal(page.message(), null);
});

test('a sent key carries the modifiers ticked, and the panel reopens on them', async () => {
	const page = await onKey('Tab');
	page.choose('#le-kind', 'key');
	page.choose('#le-send-key', 'KeyC');
	const [shift, control] = page.$$('.le-mapping-fields input[type="checkbox"]');
	page.check(control, true);
	page.check(shift, true);
	page.click('#le-apply');
	assert.deepEqual(mapping(page, 'Tab'), { key: 'KeyC', modifiers: ['shift', 'control'] });
	await page.selectKey('KeyB');
	await page.selectKey('Tab');
	assert.equal(page.get('#le-kind').value, 'key');
	assert.equal(page.get('#le-send-key').value, 'KeyC');
	assert.deepEqual(
		page.$$('.le-mapping-fields input[type="checkbox"]').map((box) => box.checked),
		[true, true, false, false, false, false]
	);
});

test('a key reopens on its dead key, its action and its own character', async () => {
	const page = await onKey('Tab');
	applyMapping(page, 'dead_key', { '#le-dead': 's3_diaeresis' });
	await page.selectKey('Tab');
	assert.equal(page.get('#le-dead').value, 's3_diaeresis');
	applyMapping(page, 'action', { '#le-action': 'arrow_left' });
	await page.selectKey('Tab');
	assert.equal(page.get('#le-action').value, 'arrow_left');
});

test('the edit is named after the key, and the message of a refusal is shown', async () => {
	const page = await onKey('KeyB');
	applyMapping(page, 'text', { '#le-text': 'é' });
	assert.equal(undoStep(page), 'change key k');
	applyMapping(page, 'magic', { '#le-magic-table': '' });
	assert.deepEqual(page.message(), {
		kind: 'error',
		text: 'A value is missing or not valid. (magic[0].id)'
	});
	assert.deepEqual(mapping(page, 'KeyB'), { text: 'é' });
});

// ===============================
// ======= 3/ Case and OS ========
// ===============================

test('a letter fills its capital on the Shift layer, without replacing one', async () => {
	const page = await onKey('Tab');
	applyMapping(page, 'text', { '#le-text': 'ç' });
	assert.deepEqual(mapping(page, 'Tab', 'shift'), { text: 'Ç' });
	applyMapping(page, 'text', { '#le-text': 'ñ' });
	assert.deepEqual(mapping(page, 'Tab', 'shift'), { text: 'Ç' });
	assert.equal(page.get('#le-case-overwrite').checked, false);
	page.check('#le-case-overwrite', true);
	applyMapping(page, 'text', { '#le-text': 'ñ' });
	assert.deepEqual(mapping(page, 'Tab', 'shift'), { text: 'Ñ' });
});

test('with the other case unchecked, only the chosen layer changes', async () => {
	const page = await onKey('Tab');
	assert.equal(page.get('#le-auto-case').checked, true);
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': 'ç' });
	assert.deepEqual(mapping(page, 'Tab'), { text: 'ç' });
	assert.equal(mapping(page, 'Tab', 'shift'), undefined);
});

test('a mapping made for one system leaves the shared one alone', async () => {
	const page = await onKey('KeyB');
	page.choose('#le-scope', 'windows');
	assert.equal(page.text('#le-inspector h3'), 'On the layer base (Windows only)');
	assert.equal(page.get('#le-text').value, 'k');
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': 'w' });
	assert.deepEqual(mapping(page, 'KeyB'), { text: 'k' });
	assert.deepEqual(mapping(page, 'KeyB', 'base', 'windows'), { text: 'w' });
	page.check('#le-auto-case', true);
	applyMapping(page, 'text', { '#le-text': 'z' });
	assert.deepEqual(mapping(page, 'KeyB', 'base', 'windows'), { text: 'z' });
	assert.deepEqual(mapping(page, 'KeyB', 'shift', 'windows'), { text: 'Z' });
});

test('the panel edits the layer shown', async () => {
	const page = await onKey('Tab');
	page.click('#le-layerbar [data-layer="alt"]');
	assert.equal(page.text('#le-inspector h3'), 'On the layer alt (Every OS)');
	page.check('#le-auto-case', false);
	applyMapping(page, 'text', { '#le-text': '€' });
	assert.deepEqual(mapping(page, 'Tab', 'alt'), { text: '€' });
	assert.equal(mapping(page, 'Tab'), undefined);
});

// ===============================
// ======= 4/ Copy and paste =====
// ===============================

test('« Copy » then « Paste » puts a key on another and says so', async () => {
	const page = await onKey('KeyB');
	assert.equal(page.get('#le-paste').disabled, true);
	page.click('#le-copy');
	assert.deepEqual(page.message(), { kind: 'ok', text: 'What k does is copied.' });
	assert.equal(page.get('#le-paste').disabled, false);
	await page.selectKey('Tab');
	page.click('#le-paste');
	assert.deepEqual(mapping(page, 'Tab'), { text: 'k' });
	assert.equal(undoStep(page), 'change key Tab');
});

test('copying an empty key empties the key it is pasted on', async () => {
	const page = await onKey('Tab');
	page.click('#le-copy');
	assert.deepEqual(page.message(), {
		kind: 'ok',
		text: 'Tab does nothing on this layer: pasting clears the target key.'
	});
	page.press(page.key('KeyB'), 'v', { ctrl: true });
	assert.equal(mapping(page, 'KeyB'), undefined);
});

test('Ctrl or Cmd with C and V copy and paste the focused key', async () => {
	for (const mods of [{ ctrl: true }, { meta: true }]) {
		const page = await onKey('KeyB');
		assert.equal(page.press(page.key('KeyB'), 'c', mods).defaultPrevented, true);
		assert.equal(page.message().text, 'What k does is copied.');
		assert.equal(page.press(page.key('Tab'), 'v', mods).defaultPrevented, true);
		assert.deepEqual(mapping(page, 'Tab'), { text: 'k' });
	}
});

test('the letters alone, or another chord, leave the keys as they are', async () => {
	const page = await onKey('KeyB');
	for (const [key, mods] of [
		['c', {}],
		['v', {}],
		['x', { ctrl: true }]
	]) {
		assert.equal(page.press(page.key('KeyB'), key, mods).defaultPrevented, false, key);
		assert.equal(page.message(), null, key);
	}
	assert.equal(page.get('#le-paste').disabled, true);
});

// ===============================
// ======= 5/ Swap and drag ======
// ===============================

test('« Swap » exchanges two keys and names both characters', async () => {
	const page = await onKey('KeyB');
	const offered = choices(page, '#le-swap-target').map(([value]) => value);
	assert.equal(offered.includes('KeyB'), false);
	assert.equal(offered.includes('KeyC'), true);
	page.choose('#le-swap-target', 'KeyC');
	page.click('#le-swap');
	assert.deepEqual(mapping(page, 'KeyB'), { text: 'j' });
	assert.deepEqual(mapping(page, 'KeyC'), { text: 'k' });
	assert.equal(undoStep(page), 'move k ↔ j');
});

test('a character dragged from the palette is typed by the key it lands on', async () => {
	const page = await onKey('KeyB');
	const transfer = {
		types: ['application/x-ergopti-character'],
		getData: (type) => (type === 'application/x-ergopti-character' ? '€' : '')
	};
	const button = page.get('#le-board [data-code="Tab"] .keyviz-button');
	const event = { dataTransfer: transfer, target: button, defaultPrevented: false };
	event.preventDefault = () => (event.defaultPrevented = true);
	button.ondragover(event);
	assert.equal(event.defaultPrevented, true);
	event.defaultPrevented = false;
	button.ondrop(event);
	assert.equal(event.defaultPrevented, true);
	assert.deepEqual(mapping(page, 'Tab'), { text: '€' });
	assert.equal(undoStep(page), 'change key Tab');
});

test('a drag of anything else is refused by the key', async () => {
	const page = await onKey('KeyB');
	const button = page.get('#le-board [data-code="Tab"] .keyviz-button');
	const event = {
		dataTransfer: { types: ['text/plain'], getData: () => '' },
		target: button,
		preventDefault: () => assert.fail('the key took a foreign drag')
	};
	button.ondragover(event);
	button.ondrop(event);
	assert.equal(mapping(page, 'Tab'), undefined);
});
