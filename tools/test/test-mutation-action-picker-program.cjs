// tools/test/test-mutation-action-picker-program.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Program Editor
 * DESCRIPTION:
 * The editor of a program to run: its executable and literal arguments, the
 * discovered scripts the host offers, the read-only automation names, and what
 * a pick or a refusal shows.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage } = require('./support/action-picker-page.cjs');

const WORDS = {
	manual: 'By hand',
	label: 'Script',
	hint: 'Discovered scripts',
	unavailable: 'Not available',
	truncated: 'List cut',
	empty: 'No script',
	changed: 'It changed',
	unavailableBinding: 'Read only'
};
const PROVIDERS = {
	choices: [
		{ key: 'k1', label: 'First' },
		{ key: 'k2', label: 'Second' }
	]
};

const encoded = (executable, args) => JSON.stringify({ version: 1, executable, arguments: args });

/** A page with the program editor open. */
function editor(parameterValue, overrides = {}) {
	const items = [
		{ type: 'action', id: 'run', label: 'Run', parameter: 'program', parameterValue, hint: 'Tool' }
	];
	const page = loadPage().init({ items, programProviderStrings: WORDS, ...overrides });
	page.edit('run');
	page.sent();
	return page;
}

const args = (page) => page.el('param-program-arguments').querySelectorAll('textarea');
const text = (page, id) => page.el(id).textContent;
const save = (page) => page.el('param-save').click();
const select = (page) => page.el('param-program-provider-select');
const choose = (page, key) => {
	select(page).value = key;
	select(page).dispatch('change', {});
};

// ============================================================
// 1/ Executable and arguments
// ============================================================

test('the program editor shows the current executable and arguments', () => {
	const page = editor(encoded('/bin/echo', ['a', 'b c']));
	assert.strictEqual(page.el('param-program').hidden, false);
	assert.strictEqual(page.el('param-input').hidden, true);
	assert.strictEqual(page.el('param-choice').hidden, true);
	assert.strictEqual(page.el('param-vision').hidden, true);
	assert.strictEqual(text(page, 'param-hint'), 'Tool');
	assert.strictEqual(page.el('param-program-executable').value, '/bin/echo');
	assert.strictEqual(page.document.activeElement, page.el('param-program-executable'));
	assert.deepStrictEqual(
		args(page).map((input) => input.value),
		['a', 'b c']
	);
});

test('each argument has a named field and its remove button', () => {
	const page = editor(encoded('/bin/echo', ['a', 'b']));
	const rows = page.el('param-program-arguments').children;
	const [field, remove] = rows[0].children;
	assert.deepStrictEqual([rows[0].tagName, rows[0].className], ['LI', 'program-argument']);
	assert.deepStrictEqual([field.tagName, field.spellcheck], ['TEXTAREA', false]);
	assert.strictEqual(field.getAttribute('aria-label'), 'Arguments');
	assert.deepStrictEqual(
		[remove.tagName, remove.type, remove.textContent],
		['BUTTON', 'button', 'Remove']
	);
	remove.click();
	assert.deepStrictEqual(
		args(page).map((input) => input.value),
		['b']
	);
});

test('an argument added by the button takes the focus and is saved', () => {
	const page = editor(encoded('/bin/echo', ['a']));
	page.el('param-program-add').click();
	const added = args(page)[1];
	assert.strictEqual(added.value, '');
	assert.strictEqual(page.document.activeElement, added);
	added.value = 'z';
	save(page);
	assert.deepStrictEqual(page.sent(), [
		{ action: 'confirm', id: 'run', parameter: encoded('/bin/echo', ['a', 'z']) }
	]);
});

test('unnamed argument words stay empty', () => {
	const page = editor(encoded('/bin/echo', ['a']), {
		parameterStrings: { errors: {} }
	});
	const [field, remove] = page.el('param-program-arguments').children[0].children;
	assert.strictEqual(field.getAttribute('aria-label'), '');
	assert.strictEqual(remove.textContent, '');
});

test('an unset or unreadable program starts empty', () => {
	for (const stored of [undefined, '', 'junk']) {
		const page = editor(stored);
		assert.strictEqual(page.el('param-program-executable').value, '', String(stored));
		assert.strictEqual(args(page).length, 0);
	}
});

test('an editor reopened on another program replaces the arguments', () => {
	const page = editor(encoded('/bin/echo', ['a']));
	page.el('param-back').click();
	page.edit('run');
	assert.strictEqual(args(page).length, 1);
});

test('a relative executable is refused', () => {
	const page = editor(encoded('/bin/echo', []));
	page.el('param-program-executable').value = 'echo';
	save(page);
	assert.deepStrictEqual(page.sent(), []);
	assert.strictEqual(text(page, 'param-error'), 'Bad program');
	assert.strictEqual(page.el('param-error').hidden, false);
});

test('Escape leaves the program editor, any other key types', () => {
	const page = editor(encoded('/bin/echo', []));
	assert.strictEqual(page.press('Enter').defaultPrevented, false);
	assert.deepStrictEqual(page.sent(), []);
	assert.strictEqual(page.press('Escape').defaultPrevented, true);
	assert.strictEqual(page.el('param').hidden, true);
	assert.deepStrictEqual(page.sent(), []);
});

// ============================================================
// 2/ Discovered scripts
// ============================================================

test('without discovery the script selector stays hidden', () => {
	const page = editor();
	assert.strictEqual(page.el('param-program-provider').hidden, true);
	assert.strictEqual(page.el('param-program-executable').hidden, false);
	assert.strictEqual(page.el('param-program-executable-label').hidden, false);
	assert.strictEqual(select(page).children.length, 0);
});

test('the discovered scripts are offered after the manual entry', () => {
	const choices = PROVIDERS.choices.concat({ key: 3, label: 'x' }, { key: 'x', label: 3 });
	const page = editor(undefined, { programProviders: { choices } });
	assert.strictEqual(page.el('param-program-provider').hidden, false);
	assert.deepStrictEqual(
		select(page).children.map((o) => [o.tagName, o.value, o.textContent]),
		[
			['OPTION', '', 'By hand'],
			['OPTION', 'k1', 'First'],
			['OPTION', 'k2', 'Second']
		]
	);
	assert.strictEqual(select(page).value, '');
	assert.strictEqual(text(page, 'param-program-provider-label'), 'Script');
	assert.strictEqual(text(page, 'param-program-provider-hint'), 'Discovered scripts');
	assert.strictEqual(text(page, 'param-program-provider-status'), '');
});

test('the discovery status says why the list is short', () => {
	const status = (programProviders) =>
		text(editor(undefined, { programProviders }), 'param-program-provider-status');
	assert.strictEqual(status({ ...PROVIDERS, unavailable: true, truncated: true }), 'Not available');
	assert.strictEqual(status({ ...PROVIDERS, truncated: true }), 'List cut');
	assert.strictEqual(status({ choices: [] }), 'No script');
	assert.strictEqual(status({ choices: 'nope' }), 'No script');
	assert.strictEqual(status({ choices: [{ key: 'k', label: 'L' }] }), '');
});

test('discovery without its words shows none', () => {
	const bare = (programProviders) =>
		editor(undefined, { programProviders, programProviderStrings: undefined });
	const page = bare({ choices: [] });
	for (const id of ['label', 'hint', 'status'])
		assert.strictEqual(text(page, 'param-program-provider-' + id), '', id);
	assert.strictEqual(select(page).children[0].textContent, '');
	for (const flags of [{ unavailable: true }, { truncated: true }])
		assert.strictEqual(text(bare({ choices: [], ...flags }), 'param-program-provider-status'), '');
});

test('choosing a script hides the manual executable and clears a refusal', () => {
	const page = editor(undefined, { programProviders: PROVIDERS });
	save(page);
	assert.strictEqual(page.el('param-error').hidden, false);
	choose(page, 'k1');
	assert.strictEqual(page.el('param-program-executable').hidden, true);
	assert.strictEqual(page.el('param-program-executable-label').hidden, true);
	assert.strictEqual(page.el('param-error').hidden, true);
	choose(page, '');
	assert.strictEqual(page.el('param-program-executable').hidden, false);
	assert.strictEqual(page.el('param-program-executable-label').hidden, false);
});

test('a chosen script is saved by its key with the arguments', () => {
	const page = editor(encoded('/bin/echo', ['a']), { programProviders: PROVIDERS });
	choose(page, 'k2');
	save(page);
	assert.deepStrictEqual(page.sent(), [
		{ action: 'confirm', id: 'run', providerKey: 'k2', programArguments: ['a'] }
	]);
	choose(page, '');
	save(page);
	assert.deepStrictEqual(page.sent(), [
		{ action: 'confirm', id: 'run', parameter: encoded('/bin/echo', ['a']) }
	]);
});

test('a refusal from the host is shown in the open program editor', () => {
	const page = editor(undefined, { programProviders: PROVIDERS });
	page.context.programProviderRefused('Gone');
	assert.strictEqual(text(page, 'param-error'), 'Gone');
	assert.strictEqual(page.el('param-error').hidden, false);
	for (const reason of ['', undefined, 4]) {
		page.context.programProviderRefused(reason);
		assert.strictEqual(text(page, 'param-error'), 'It changed');
	}
});

test('a refusal without words shows an empty message', () => {
	const page = editor(undefined, { programProviderStrings: undefined });
	page.context.programProviderRefused();
	assert.strictEqual(text(page, 'param-error'), '');
});

test('a late refusal reaches neither the list nor another editor', () => {
	const closed = editor();
	closed.el('param-back').click();
	closed.context.programProviderRefused('Gone');
	assert.strictEqual(text(closed, 'param-error'), '');
	const other = loadPage().init({
		items: [{ type: 'action', id: 't', label: 'T', parameter: 'text' }]
	});
	other.edit('t');
	other.context.programProviderRefused('Gone');
	assert.strictEqual(other.el('param-error').hidden, true);
});

// ============================================================
// 3/ Automation names
// ============================================================

const AUTOMATIONS = { title: 'Shortcuts', choices: [{ label: 'Morning' }, { label: 2 }] };
const names = (page) => page.el('param-program-automation-list').children;

test('automation names are listed read only', () => {
	const page = editor(undefined, { automationProviders: AUTOMATIONS });
	assert.strictEqual(page.el('param-program-automation').hidden, false);
	assert.strictEqual(text(page, 'param-program-automation-title'), 'Shortcuts');
	assert.strictEqual(text(page, 'param-program-automation-reason'), 'Read only');
	assert.deepStrictEqual(
		names(page).map((item) => [item.tagName, item.textContent]),
		[['LI', 'Morning']]
	);
});

test('a cut automation list ends with an ellipsis', () => {
	const page = editor(undefined, {
		automationProviders: { truncated: true, choices: [{ label: 'A' }] },
		programProviderStrings: undefined
	});
	assert.deepStrictEqual(
		names(page).map((item) => [item.tagName, item.textContent]),
		[
			['LI', 'A'],
			['LI', '…']
		]
	);
	assert.strictEqual(text(page, 'param-program-automation-title'), '');
	assert.strictEqual(text(page, 'param-program-automation-reason'), '');
	const loose = editor(undefined, { automationProviders: { truncated: 'yes', choices: 7 } });
	assert.strictEqual(names(loose).length, 0);
});

test('without automations the region stays hidden', () => {
	assert.strictEqual(editor().el('param-program-automation').hidden, true);
});

test('a later inventory replaces the names in the open editor', () => {
	const page = editor(undefined, { automationProviders: AUTOMATIONS });
	page.context.updateAutomationProviders({ title: 'New', choices: [{ label: 'Night' }] });
	assert.strictEqual(text(page, 'param-program-automation-title'), 'New');
	assert.deepStrictEqual(
		names(page).map((item) => item.textContent),
		['Night']
	);
	for (const junk of [null, undefined, 'x', 0]) {
		page.context.updateAutomationProviders(junk);
		assert.strictEqual(names(page).length, 1);
		assert.strictEqual(text(page, 'param-program-automation-title'), 'New');
	}
});

test('an inventory arriving first is shown when the editor opens', () => {
	const page = loadPage().init({
		items: [
			{ type: 'action', id: 'run', label: 'Run', parameter: 'program' },
			{ type: 'action', id: 't', label: 'T', parameter: 'text' }
		]
	});
	page.context.updateAutomationProviders(AUTOMATIONS);
	assert.strictEqual(page.el('param-program-automation').hidden, true);
	page.edit('t');
	page.context.updateAutomationProviders(AUTOMATIONS);
	assert.strictEqual(page.el('param-program-automation').hidden, true);
	page.el('param-back').click();
	page.edit('run');
	assert.strictEqual(page.el('param-program-automation').hidden, false);
	assert.strictEqual(names(page).length, 1);
});

test('without the program reader the host asks for the program', () => {
	const page = loadPage();
	page.context.ProgramParameter = undefined;
	page.init({ items: [{ type: 'action', id: 'run', label: 'Run', parameter: 'program' }] });
	page.sent();
	page.edit('run');
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'run' }]);
});
