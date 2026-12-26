// tools/test/test-mutation-action-picker-edges.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Unusual Inputs
 * DESCRIPTION:
 * What the page does with less common catalogues, stored values and keyboards:
 * actions above any heading, values that look like nothing, a letter key a
 * layout turns into a modifier, and where the focus goes on the way.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage, PARAMETER_STRINGS } = require('./support/action-picker-page.cjs');

const action = (id, extra = {}) => ({ type: 'action', id, label: id, ...extra });

/** A page with the editor of one parameter kind open. */
function editor(parameter, parameterValue, overrides = {}) {
	const page = loadPage().init({
		items: [action(parameter, { parameter, parameterValue })],
		...overrides
	});
	page.edit(parameter);
	page.sent();
	return page;
}

const saved = (page) => {
	page.el('param-save').click();
	return page.sent().map((message) => message.parameter);
};

// ============================================================
// 1/ Catalogues
// ============================================================

test('actions above any heading are not indented', () => {
	const page = loadPage().init({ items: [action('a'), action('b')] });
	assert.deepStrictEqual(
		page.rows().map((row) => row.style.paddingInlineStart),
		['12px', '12px', '12px']
	);
});

test('rows under a very deep heading stop at the fourth indent', () => {
	const page = loadPage().init({
		items: [{ type: 'heading', level: 7, text: 'Deep' }, action('a')]
	});
	assert.strictEqual(page.row('a').style.paddingInlineStart, '76px');
});

test('an action listed twice is highlighted where it comes first', () => {
	const page = loadPage().init({ current: 'none', items: [action('a'), action('none')] });
	assert.strictEqual(page.active()[0].id, 'ap-option-0');
});

test('the workflow editor row offers nothing to edit even when current', () => {
	const page = loadPage().init({
		current: '__new_workflow__',
		items: [{ type: 'new_workflow', label: 'New' }]
	});
	assert.strictEqual(page.el('btn-edit-current').hidden, true);
});

test('a stored value that is not text opens an empty field', () => {
	const page = editor('text', 5);
	assert.strictEqual(page.el('param-input').value, '');
});

test('the search field stops naming a row once nothing can be picked', () => {
	const page = loadPage().init();
	page.typeInto('search', 'lock');
	assert.strictEqual(page.el('search').getAttribute('aria-activedescendant'), 'ap-option-0');
	page.typeInto('search', 'zzz');
	assert.strictEqual(page.el('search').getAttribute('aria-activedescendant'), '');
});

test('a contents entry moves the focus straight to its heading', () => {
	const page = loadPage().init();
	page.el('toc-btn').click();
	const entry = page.el('toc-inner').findAll((node) => node.textContent === 'Keys')[1];
	page.document.focused.length = 0;
	entry.click();
	assert.deepStrictEqual(page.document.focused, [page.foldButton('Keys')]);
});

// ============================================================
// 2/ Editors
// ============================================================

test('an AI choice shows no typed-value prompt', () => {
	const parameterStrings = {
		...PARAMETER_STRINGS,
		prompts: { llm_prompt: 'no', llm_vision: 'no' }
	};
	for (const parameter of ['llm_prompt', 'llm_vision']) {
		const page = editor(parameter, undefined, {
			parameterStrings,
			promptChoices: [{ value: 'basic', label: 'Basic' }],
			defaultCount: 1,
			visionChoices: [{ value: 'local', label: 'Local', defaultModel: 'm' }]
		});
		assert.strictEqual(page.el('param-prompt').textContent, '', parameter);
		assert.strictEqual(page.el('param-language').hidden, true, parameter);
	}
});

test('a single vision backend is still offered', () => {
	const visionChoices = [{ value: 'local', label: 'Local', defaultModel: 'm' }];
	const page = editor('llm_vision', undefined, { visionChoices });
	assert.strictEqual(page.el('param-vision').hidden, false);
});

test('a custom prompt or backend is not picked for an unset binding', () => {
	const promptChoices = [
		{ value: 'basic', label: 'Basic' },
		{ value: 'mutated', label: 'Mine' }
	];
	const prompt = editor('llm_prompt', undefined, { promptChoices, defaultCount: 1 });
	assert.strictEqual(prompt.el('param-profile').value, 'basic');
	const visionChoices = [
		{ value: 'local', label: 'Local', defaultModel: 'm' },
		{ value: 'mutated', label: 'Mine', defaultModel: 'm' }
	];
	const vision = editor('llm_vision', undefined, { visionChoices });
	assert.strictEqual(vision.el('param-vision-provider').value, 'local');
});

test('a custom prompt and translation target named like any word are kept', () => {
	const promptChoices = [
		{ value: 'translate', label: 'Translate' },
		{ value: 'mutated', label: 'Mine' }
	];
	const named = editor('llm_prompt', 'mutated', { promptChoices, defaultCount: 1 });
	assert.deepStrictEqual(saved(named), ['mutated']);
	const target = editor('llm_prompt', 'translate|1|mutated', { promptChoices, defaultCount: 1 });
	assert.deepStrictEqual(saved(target), ['translate|1|mutated']);
});

test('a program without a hint shows none', () => {
	const page = editor('program');
	assert.strictEqual(page.el('param-hint').textContent, '');
});

test('Enter in the program editor never saves the text left in the hidden field', () => {
	const page = loadPage().init({
		items: [
			action('text', { parameter: 'text', parameterValue: 'left over' }),
			action('program', { parameter: 'program' })
		]
	});
	page.edit('text');
	page.el('param-back').click();
	page.edit('program');
	page.sent();
	assert.strictEqual(page.press('Enter').defaultPrevented, false);
	assert.strictEqual(page.el('param-error').hidden, true);
	assert.deepStrictEqual(page.sent(), []);
});

// ============================================================
// 3/ Keyboards
// ============================================================

test('a letter key the layout turns into a modifier captures nothing', () => {
	for (const key of ['Shift', 'Control', 'Alt', 'Meta', 'AltGraph', 'OS', 'CapsLock']) {
		const page = editor('shortcut');
		const event = page.press(key, { code: 'KeyS', ctrlKey: true });
		assert.strictEqual(page.el('param-input').value, '', key);
		assert.strictEqual(event.defaultPrevented, false, key);
		assert.strictEqual(page.context.captureShortcut({ key, code: 'KeyS', ctrlKey: true }), null);
	}
});

test('a key with no modifier held is no shortcut', () => {
	const page = editor('shortcut');
	assert.strictEqual(page.context.captureShortcut({ key: 'a', code: 'KeyA' }), null);
});

test('Shift types over a word the user began', () => {
	const page = editor('shortcut');
	page.el('param-input').type('mutated');
	assert.strictEqual(page.press('+', { shiftKey: true }).defaultPrevented, false);
	assert.strictEqual(page.el('param-input').value, 'mutated');
});
