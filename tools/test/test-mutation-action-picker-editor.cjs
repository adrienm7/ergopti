// tools/test/test-mutation-action-picker-editor.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Text, Key and Shortcut Editor
 * DESCRIPTION:
 * The editor the page opens for a typed text, a captured key or a captured
 * shortcut: what it shows, which keys it captures, which value it sends and
 * which value it refuses with its message.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage, PARAMETER_STRINGS } = require('./support/action-picker-page.cjs');

const action = (parameter, value) => ({
	type: 'action',
	id: parameter,
	label: 'Edit ' + parameter,
	parameter,
	parameterValue: value,
	hint: 'About ' + parameter
});

/** A page with the editor of one parameter kind open. */
function editor(parameter, { value, ...overrides } = {}) {
	const page = loadPage().init({ items: [action(parameter, value)], ...overrides });
	page.edit(parameter);
	page.sent();
	return page;
}

const input = (page) => page.el('param-input');
const error = (page) => (page.el('param-error').hidden ? null : page.el('param-error').textContent);
const save = (page) => page.el('param-save').click();
const confirmed = (parameter, value) => [{ action: 'confirm', id: parameter, parameter: value }];

/** The value a typed entry saves, or null when the editor refuses it. */
function saved(parameter, typed, overrides) {
	const page = editor(parameter, overrides);
	input(page).type(typed);
	save(page);
	const messages = page.sent();
	if (messages.length === 0) {
		assert.strictEqual(error(page), PARAMETER_STRINGS.errors[parameter]);
		return null;
	}
	assert.strictEqual(error(page), null);
	return messages[0].parameter;
}

// ============================================================
// 1/ What the editor shows
// ============================================================

test('the editor takes the place of the list, named by the action', () => {
	const page = editor('text', { value: 'salut' });
	assert.strictEqual(page.el('param').hidden, false);
	assert.strictEqual(page.el('list').hidden, true);
	assert.strictEqual(page.el('search-bar').hidden, true);
	assert.strictEqual(page.el('param-title').textContent, 'Edit text');
	assert.strictEqual(page.el('param-prompt').textContent, 'Text to type');
	assert.strictEqual(page.el('param-hint').textContent, '');
	assert.strictEqual(error(page), null);
	assert.strictEqual(input(page).hidden, false);
	for (const id of ['param-choice', 'param-vision', 'param-language', 'param-program'])
		assert.strictEqual(page.el(id).hidden, true, id);
});

test('the current value is focused and selected, ready to be replaced', () => {
	const page = editor('text', { value: 'salut' });
	assert.strictEqual(page.document.activeElement, input(page));
	assert.strictEqual(input(page).value, 'salut');
	assert.deepStrictEqual([input(page).selectionStart, input(page).selectionEnd], [0, 5]);
	assert.strictEqual(input(editor('text')).value, '');
});

test('a key and a shortcut say what to press', () => {
	const key = editor('key');
	assert.strictEqual(key.el('param-prompt').textContent, 'Key to press');
	assert.strictEqual(key.el('param-hint').textContent, 'Press a key');
	const chord = editor('shortcut');
	assert.strictEqual(chord.el('param-hint').textContent, 'Press a shortcut');
});

test('an editor without prompts or messages shows none', () => {
	const parameterStrings = { ...PARAMETER_STRINGS, prompts: undefined, errors: undefined };
	const page = editor('text', { parameterStrings });
	assert.strictEqual(page.el('param-prompt').textContent, '');
	save(page);
	assert.strictEqual(page.el('param-error').hidden, false);
	assert.strictEqual(page.el('param-error').textContent, '');
	const partial = editor('text', {
		parameterStrings: { ...PARAMETER_STRINGS, prompts: {}, errors: {} }
	});
	assert.strictEqual(partial.el('param-prompt').textContent, '');
	save(partial);
	assert.strictEqual(partial.el('param-error').textContent, '');
});

test('Back returns to the list and the search field', () => {
	const page = editor('text');
	page.el('param-back').click();
	assert.strictEqual(page.el('param').hidden, true);
	assert.strictEqual(page.el('list').hidden, false);
	assert.strictEqual(page.el('search-bar').hidden, false);
	assert.strictEqual(page.document.activeElement, page.el('search'));
	assert.deepStrictEqual(page.sent(), []);
	save(page);
	page.context.saveParameter();
	assert.deepStrictEqual(page.sent(), []);
});

test('the list keys are not heard while the editor is open', () => {
	const page = editor('text');
	const event = page.press('ArrowDown');
	assert.strictEqual(event.defaultPrevented, false);
	assert.deepStrictEqual(page.sent(), []);
});

test('a key with no editor kind is left to the host', () => {
	for (const parameter of ['url', 'llm_language']) {
		const page = loadPage().init({ items: [action(parameter)], languageChoices: [] });
		page.sent();
		page.edit(parameter);
		assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: parameter }]);
	}
	const page = loadPage().init({ items: [action('text')], sendVocabulary: undefined });
	page.sent();
	page.edit('text');
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'text' }]);
});

// ============================================================
// 2/ A typed text
// ============================================================

test('Enter saves a typed text and Escape goes back', () => {
	const page = editor('text');
	input(page).type('bonjour');
	const enter = page.press('Enter');
	assert.strictEqual(enter.defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), confirmed('text', 'bonjour'));
	const escape = page.press('Escape');
	assert.strictEqual(escape.defaultPrevented, true);
	assert.strictEqual(page.el('param').hidden, true);
	assert.deepStrictEqual(page.sent(), []);
});

test('Enter on an empty field saves nothing and another key types', () => {
	const page = editor('text');
	assert.strictEqual(page.press('Enter').defaultPrevented, false);
	assert.strictEqual(error(page), null);
	input(page).type('x');
	assert.strictEqual(page.press('a').defaultPrevented, false);
	assert.strictEqual(page.el('param').hidden, false);
	assert.deepStrictEqual(page.sent(), []);
});

test('a text is refused when empty, too long or holding a control character', () => {
	const vocabulary = { text_max_code_points: 3, keys: [], modifiers: [] };
	const typed = (value) => saved('text', value, { sendVocabulary: vocabulary });
	assert.strictEqual(typed(''), null);
	assert.strictEqual(typed('abc'), 'abc');
	assert.strictEqual(typed('abcd'), null);
	assert.strictEqual(typed('\u{1f600}ab'), '\u{1f600}ab');
	for (const code of [0, 0x09, 0x1f, 0x7f, 0x80, 0x9f])
		assert.strictEqual(typed('a' + String.fromCharCode(code)), null, String(code));
	for (const code of [0x20, 0x7e, 0xa0])
		assert.strictEqual(typed(String.fromCharCode(code)), String.fromCharCode(code), String(code));
});

test('a new attempt hides the earlier refusal once a key is captured', () => {
	const page = editor('key');
	input(page).type('nonsense');
	save(page);
	assert.strictEqual(error(page), 'Bad key');
	input(page).type('');
	page.press('Tab');
	assert.strictEqual(error(page), null);
});

// ============================================================
// 3/ A captured key
// ============================================================

test('every named key is captured into an empty field', () => {
	const names = {
		Enter: 'enter',
		Tab: 'tab',
		Escape: 'escape',
		Backspace: 'backspace',
		Delete: 'delete',
		Insert: 'insert',
		' ': 'space',
		ArrowUp: 'up',
		ArrowDown: 'down',
		ArrowLeft: 'left',
		ArrowRight: 'right',
		Home: 'home',
		End: 'end',
		PageUp: 'page_up',
		PageDown: 'page_down',
		F1: 'f1',
		F9: 'f9',
		F13: 'f13',
		F20: 'f20'
	};
	for (const [key, name] of Object.entries(names)) {
		const page = editor('key');
		const event = page.press(key);
		assert.strictEqual(input(page).value, name, key);
		assert.strictEqual(event.defaultPrevented, true, key);
		assert.deepStrictEqual(
			[input(page).selectionStart, input(page).selectionEnd],
			[0, name.length]
		);
		save(page);
		assert.deepStrictEqual(page.sent(), confirmed('key', name), key);
	}
});

test('a character, or a key with no name, types itself', () => {
	for (const key of ['a', 'F21', 'F0', 'Shift', 'xF1', 'F1x']) {
		const page = editor('key');
		assert.strictEqual(page.press(key).defaultPrevented, false, key);
		assert.strictEqual(input(page).value, '', key);
	}
});

test('a chord is not captured, an AltGr key is', () => {
	for (const extra of [{ ctrlKey: true }, { metaKey: true }]) {
		const page = editor('key');
		assert.strictEqual(page.press('Tab', extra).defaultPrevented, false);
		assert.strictEqual(input(page).value, '');
	}
	const page = editor('key');
	page.press('Tab', { ctrlKey: true, getModifierState: (name) => name === 'AltGraph' });
	assert.strictEqual(input(page).value, 'tab');
	const plain = editor('key');
	plain.press('Tab', { ctrlKey: true, getModifierState: () => false });
	assert.strictEqual(input(plain).value, '');
});

test('in a filled field the editing keys edit and Enter saves', () => {
	for (const key of ['Backspace', 'Delete', 'ArrowLeft', 'ArrowRight', 'Home', 'End']) {
		const page = editor('key');
		input(page).type('tab');
		assert.strictEqual(page.press(key).defaultPrevented, false, key);
		assert.strictEqual(input(page).value, 'tab', key);
	}
	const page = editor('key');
	input(page).type('tab');
	assert.strictEqual(page.press('Enter').defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), confirmed('key', 'tab'));
	page.press('Escape');
	assert.strictEqual(input(page).value, 'escape');
});

test('a typed key is a name, an alias or one character, without its spaces', () => {
	assert.strictEqual(saved('key', ' TAB '), ' TAB ');
	assert.strictEqual(saved('key', 'é'), 'é');
	assert.strictEqual(saved('key', 'ab'), null);
	assert.strictEqual(saved('key', '   '), null);
	assert.strictEqual(saved('key', '\u0007'), null);
});

// ============================================================
// 4/ A captured shortcut
// ============================================================

/** The text in the field after a keydown on an empty shortcut field. */
function captured(key, extra, overrides) {
	const page = editor('shortcut', overrides);
	const event = page.press(key, extra);
	assert.strictEqual(event.defaultPrevented, input(page).value !== '');
	return input(page).value;
}

test('a chord is captured in the drivers order', () => {
	const all = { ctrlKey: true, altKey: true, shiftKey: true, metaKey: true };
	assert.strictEqual(captured('a', { code: 'KeyA', ...all }), 'primary+alt+shift+super+a');
	assert.strictEqual(
		captured('a', { code: 'KeyA', ...all }, { commandIsPrimary: true }),
		'primary+ctrl+alt+shift+a'
	);
	assert.strictEqual(captured('a', { metaKey: true }, { commandIsPrimary: true }), 'primary+a');
	assert.strictEqual(captured('a', { ctrlKey: true }, { commandIsPrimary: true }), 'ctrl+a');
	assert.strictEqual(captured('a', { altKey: true }), 'alt+a');
	assert.strictEqual(captured('a', { metaKey: true }), 'super+a');
});

test('letters and digits come from the physical key', () => {
	assert.strictEqual(captured('A', { code: 'KeyQ', ctrlKey: true }), 'primary+q');
	assert.strictEqual(captured('!', { code: 'Digit1', ctrlKey: true }), 'primary+1');
	assert.strictEqual(captured('!', { code: 'Numpad1', ctrlKey: true }), 'primary+!');
	assert.strictEqual(captured('%', { code: 'XDigit5', ctrlKey: true }), 'primary+%');
	assert.strictEqual(captured('%', { code: 'Digit55', ctrlKey: true }), 'primary+%');
	assert.strictEqual(captured('%', { code: 'XKeyA', ctrlKey: true }), 'primary+%');
	assert.strictEqual(captured('%', { code: 'KeyAB', ctrlKey: true }), 'primary+%');
	assert.strictEqual(captured('Tab', { code: 'Tab', ctrlKey: true }), 'primary+tab');
});

test('a key with no name and no single character captures nothing', () => {
	assert.strictEqual(captured('Dead', { ctrlKey: true }), '');
	assert.strictEqual(captured(undefined, { ctrlKey: true }), '');
	assert.strictEqual(captured('é', { ctrlKey: true }), 'primary+é');
});

test('a modifier pressed alone captures nothing and is left to the page', () => {
	for (const key of ['Shift', 'Control', 'Alt', 'Meta', 'AltGraph', 'OS', 'CapsLock']) {
		const page = editor('shortcut');
		input(page).type('ctrl+a');
		const event = page.press(key, { ctrlKey: true });
		assert.strictEqual(event.defaultPrevented, false, key);
		assert.strictEqual(input(page).value, 'ctrl+a', key);
		assert.strictEqual(page.context.captureShortcut({ key, ctrlKey: true }), null, key);
	}
});

test('Shift with a named key is captured, with a character only when it replaces', () => {
	const page = editor('shortcut');
	input(page).type('ctrl+a');
	page.press('Tab', { shiftKey: true });
	assert.strictEqual(input(page).value, 'shift+tab');
	input(page).type('ctrl+a');
	assert.strictEqual(page.press('+', { shiftKey: true }).defaultPrevented, false);
	assert.strictEqual(input(page).value, 'ctrl+a');
	for (const [start, end] of [
		[1, 6],
		[0, 5]
	]) {
		input(page).selectionStart = start;
		input(page).selectionEnd = end;
		page.press('B', { code: 'KeyB', shiftKey: true });
		assert.strictEqual(input(page).value, 'ctrl+a');
	}
	input(page).select();
	page.press('B', { code: 'KeyB', shiftKey: true });
	assert.strictEqual(input(page).value, 'shift+b');
	assert.strictEqual(captured('B', { code: 'KeyB', shiftKey: true }), 'shift+b');
});

test('AltGr types its character', () => {
	const page = editor('shortcut');
	const altGr = { ctrlKey: true, altKey: true, getModifierState: () => true };
	assert.strictEqual(page.press('@', altGr).defaultPrevented, false);
	assert.strictEqual(input(page).value, '');
});

test('without a chord Enter saves and Escape returns', () => {
	const page = editor('shortcut');
	assert.strictEqual(page.press('Enter').defaultPrevented, false);
	input(page).type('ctrl+a');
	assert.strictEqual(page.press('Enter').defaultPrevented, true);
	assert.deepStrictEqual(page.sent(), confirmed('shortcut', 'ctrl+a'));
	page.press('Escape');
	assert.strictEqual(page.el('param').hidden, true);
});

test('a typed shortcut needs modifiers, once each, and a key', () => {
	assert.strictEqual(saved('shortcut', 'Ctrl + Shift + A'), 'Ctrl + Shift + A');
	assert.strictEqual(saved('shortcut', 'ctrl++'), 'ctrl++');
	for (const bad of ['', '  ', 'a', '++', '+', 'ctrl+ctrl+a', 'nope+a', 'ctrl+', 'ctrl+ab'])
		assert.strictEqual(saved('shortcut', bad), null, bad);
});

test('a host may send an empty alias list as an object', () => {
	const sendVocabulary = {
		text_max_code_points: 10,
		keys: [{ id: 'tab', aliases: {} }],
		modifiers: [{ id: 'ctrl', aliases: ['control'] }]
	};
	assert.strictEqual(saved('shortcut', 'control+tab', { sendVocabulary }), 'control+tab');
});
