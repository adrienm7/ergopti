// tools/test/test-mutation-action-picker-list.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Catalogue
 * DESCRIPTION:
 * What the user sees once the host sends the catalogue: the window's words, the
 * headings, the list boxes, each row with its indent, state and reason, and the
 * confirm or cancel a click sends.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert');
const { loadPage, payload, ITEMS, PARAMETER_STRINGS } = require('./support/action-picker-page.cjs');

const text = (page, id) => page.el(id).textContent;

// ============================================================
// 1/ The window
// ============================================================

test('the page tells the host it is ready', () => {
	assert.deepStrictEqual(loadPage().sent(), [{ action: 'ready' }]);
});

test('the host words name the window, the search field and the buttons', () => {
	const page = loadPage().init();
	assert.strictEqual(text(page, 'title'), 'Pick an action');
	assert.strictEqual(text(page, 'param-title'), 'Pick an action');
	assert.strictEqual(page.document.title, 'Pick an action');
	assert.strictEqual(text(page, 'subtitle'), 'Right click');
	assert.strictEqual(page.el('search').placeholder, 'Search an action');
	assert.strictEqual(text(page, 'btn-cancel'), 'Cancel');
	assert.strictEqual(text(page, 'param-back'), 'Back');
	assert.strictEqual(text(page, 'param-save'), 'Save');
	assert.strictEqual(text(page, 'param-profile-label'), 'Profile');
	assert.strictEqual(text(page, 'param-count-label'), 'Predictions');
	assert.strictEqual(text(page, 'param-vision-provider-label'), 'Backend');
	assert.strictEqual(text(page, 'param-vision-model-label'), 'Model');
	assert.strictEqual(text(page, 'param-program-executable-label'), 'Program');
	assert.strictEqual(text(page, 'param-program-arguments-label'), 'Arguments');
	assert.strictEqual(text(page, 'param-program-add'), 'Add argument');
});

test('words the host leaves out are empty, never a placeholder word', () => {
	const page = loadPage().init({
		title: undefined,
		label: undefined,
		searchPlaceholder: undefined,
		nativeLabel: undefined,
		noneLabel: undefined,
		allowNative: true,
		parameterStrings: {},
		current: 'none',
		editCurrentLabel: undefined
	});
	for (const id of ['title', 'param-title', 'subtitle']) assert.strictEqual(text(page, id), '', id);
	assert.strictEqual(page.document.title, '');
	assert.strictEqual(page.el('search').placeholder, '');
	assert.strictEqual(page.el('list').children[0].attributes['aria-label'], '');
	assert.deepStrictEqual(page.labels().slice(0, 2), ['', '']);
	for (const id of [
		'param-back',
		'param-save',
		'param-profile-label',
		'param-count-label',
		'param-vision-provider-label',
		'param-vision-model-label',
		'param-program-executable-label',
		'param-program-arguments-label',
		'param-program-add',
		'btn-edit-current'
	])
		assert.strictEqual(text(page, id), '', id);
});

test('a second init of the same document changes nothing', () => {
	const page = loadPage().init();
	page.init({ title: 'Other', items: [] });
	assert.strictEqual(text(page, 'title'), 'Pick an action');
	assert.strictEqual(page.rows().length, 7);
});

test('an init without a translated Cancel is refused by name', () => {
	for (const cancelLabel of [undefined, '', 12]) {
		const page = loadPage();
		assert.throws(() => page.context.init(payload({ cancelLabel })), {
			message: 'action picker init needs the translated cancelLabel'
		});
		assert.strictEqual(page.rows().length, 0);
	}
});

test('an editing host must name its path syntax and primary modifier', () => {
	for (const missing of [{ executableSyntax: undefined }, { commandIsPrimary: 1 }]) {
		const page = loadPage();
		assert.throws(() => page.context.init(payload(missing)), /name executableSyntax/);
	}
});

// ============================================================
// 2/ Headings, list boxes and rows
// ============================================================

test('headings sit under the window h1 by level, each with a fold button', () => {
	const page = loadPage().init({
		items: [
			{ type: 'heading', level: 1, text: 'One' },
			{ type: 'heading', level: 2, text: 'Two' },
			{ type: 'heading', level: 4, text: 'Four' },
			{ type: 'heading', level: 7, text: 'Seven' },
			{ type: 'heading', text: undefined }
		]
	});
	const headings = page.headings();
	assert.deepStrictEqual(
		headings.map((h) => h.tagName),
		['H2', 'H3', 'H5', 'H5', 'H2']
	);
	assert.deepStrictEqual(
		headings.map((h) => h.className),
		['heading-row', 'heading-row', 'heading-row', 'heading-row', 'heading-row']
	);
	const faces = headings.map((h) => h.children[0]);
	assert.deepStrictEqual(
		faces.map((f) => [f.tagName, f.type, f.className, f.style.paddingInlineStart]),
		[
			['BUTTON', 'button', 'heading lvl1', '8px'],
			['BUTTON', 'button', 'heading lvl2', '24px'],
			['BUTTON', 'button', 'heading lvl4', '56px'],
			['BUTTON', 'button', 'heading lvl4', '56px'],
			['BUTTON', 'button', 'heading lvl1', '8px']
		]
	);
	assert.deepStrictEqual(
		faces.map((f) => [f.children[0].tagName, f.children[0].className, f.textContent]),
		['One', 'Two', 'Four', 'Seven', ''].map((word) => ['BDI', 'heading-text', word])
	);
	assert.deepStrictEqual(
		faces.map((f) => f.getAttribute('aria-expanded')),
		['true', 'true', 'true', 'true', 'true']
	);
});

test('each run of actions is a list box named by its heading', () => {
	const page = loadPage().init();
	const boxes = page.el('list').children.filter((node) => node.tagName === 'UL');
	assert.deepStrictEqual(
		boxes.map((b) => [b.className, b.id, b.getAttribute('role'), b.getAttribute('aria-label')]),
		['Pick an action', 'Typing', 'Keys', 'Chords', 'System'].map((label, index) => [
			'options',
			'ap-listbox-' + index,
			'listbox',
			label
		])
	);
	assert.strictEqual(
		page.el('search').getAttribute('aria-controls'),
		'ap-listbox-0 ap-listbox-1 ap-listbox-2 ap-listbox-3 ap-listbox-4'
	);
});

test('rows carry their label, indent, state and reason', () => {
	const page = loadPage().init();
	assert.deepStrictEqual(page.labels(), [
		'Nothing',
		'Type a text',
		'Erase',
		'Press a key',
		'Press a chord',
		'Lock screen',
		'Sleep'
	]);
	const rows = page.rows();
	assert.deepStrictEqual(
		rows.map((r) => r.tagName + ' ' + r.id),
		[0, 1, 2, 3, 4, 5, 6].map((n) => 'LI ap-option-' + n)
	);
	assert.deepStrictEqual(
		rows.map((r) => r.style.paddingInlineStart),
		['12px', '28px', '44px', '44px', '44px', '28px', '28px']
	);
	assert.deepStrictEqual(
		rows.map((r) => r.className),
		['row special', 'row', 'row', 'row', 'row', 'row current active', 'row disabled']
	);
	assert.deepStrictEqual(
		rows.map((r) => r.getAttribute('aria-selected')),
		['false', 'false', 'false', 'false', 'false', 'true', 'false']
	);
	const sleep = page.row('sleep');
	assert.strictEqual(sleep.getAttribute('aria-disabled'), 'true');
	assert.strictEqual(sleep.title, 'Missing tool');
	const hint = sleep.querySelector('.row-hint');
	assert.deepStrictEqual([hint.tagName, hint.textContent], ['SMALL', 'Missing tool']);
	const lock = page.row('lock');
	assert.strictEqual(lock.getAttribute('aria-disabled'), null);
	assert.strictEqual(lock.title, '');
	assert.strictEqual(lock.querySelector('.row-hint'), null);
	assert.strictEqual(lock.querySelector('.row-label').tagName, 'BDI');
});

test('the current action says so to a screen reader in the page words', () => {
	const page = loadPage();
	page.context._i18n_strings = { 'dialog.action_picker.current': 'current action' };
	page.init();
	const marks = (row) => row.children.filter((c) => c.className === 'theme-sr-only');
	const [mark] = marks(page.row('lock'));
	assert.deepStrictEqual([mark.tagName, mark.textContent], ['SMALL', 'current action']);
	assert.strictEqual(marks(page.row('type_text')).length, 0);
});

test('the current action words arrive with the page strings', () => {
	const page = loadPage().init();
	const mark = () => page.row('lock').querySelector('.theme-sr-only').textContent;
	assert.strictEqual(mark(), '');
	page.context._i18n_strings = { 'dialog.action_picker.current': 'action actuelle' };
	page.document.dispatch('i18n:applied', {});
	assert.strictEqual(mark(), 'action actuelle');
	page.context._i18n_strings = { 'dialog.action_picker.current': 7 };
	page.document.dispatch('i18n:applied', {});
	assert.strictEqual(mark(), '');
});

test('the page strings draw nothing before the host init', () => {
	const page = loadPage();
	page.document.dispatch('i18n:applied', {});
	assert.strictEqual(text(page, 'empty'), '');
	assert.strictEqual(page.el('empty').hidden, true);
});

test('a search typed before the catalogue arrives says nothing matches', () => {
	const page = loadPage();
	page.typeInto('search', 'x');
	assert.strictEqual(page.el('empty').hidden, false);
	assert.strictEqual(text(page, 'empty'), 'No matching action');
});

test('the count and the empty line follow what can be picked', () => {
	const page = loadPage();
	page.context._i18n_strings = { 'common.search_results': 'Results: {1}' };
	page.init();
	page.settle();
	assert.strictEqual(text(page, 'count'), 'Results: 6');
	assert.strictEqual(page.el('empty').hidden, true);
	assert.strictEqual(text(page, 'empty'), '');
	page.typeInto('search', 'zzz');
	page.settle();
	assert.strictEqual(text(page, 'count'), 'Results: 0');
	assert.strictEqual(page.el('empty').hidden, false);
	assert.strictEqual(text(page, 'empty'), 'Nothing matches');
	assert.strictEqual(page.el('search').getAttribute('aria-controls'), '');
	assert.strictEqual(page.el('search').getAttribute('aria-activedescendant'), '');
});

test('a host that names no empty words gets the default ones', () => {
	const page = loadPage().init({ noResults: undefined });
	page.typeInto('search', 'zzz');
	assert.strictEqual(text(page, 'empty'), 'No matching action');
});

// ============================================================
// 3/ Special, preset and workflow rows
// ============================================================

test('a host that allows the native action lists it first and can select it', () => {
	for (const current of ['', undefined, null]) {
		const page = loadPage().init({ allowNative: true, current });
		assert.deepStrictEqual(page.labels().slice(0, 2), ['Native', 'Nothing']);
		assert.strictEqual(page.row('__native__').className, 'row special current active');
		page.row('__native__').click();
		assert.deepStrictEqual(page.sent().pop(), { action: 'confirm', id: '__native__' });
	}
});

test('without the native action an unset binding is on Nothing', () => {
	for (const current of ['', undefined, null]) {
		const page = loadPage().init({ current });
		assert.strictEqual(page.row('__native__'), undefined);
		assert.strictEqual(page.row('none').className, 'row special current active');
		page.row('none').click();
		assert.deepStrictEqual(page.sent().pop(), { action: 'confirm', id: 'none' });
	}
});

test('a click confirms a plain row once and Cancel cancels', () => {
	const page = loadPage().init();
	page.sent();
	page.row('lock').querySelector('.row-label').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'lock' }]);
	page.el('btn-cancel').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'cancel' }]);
});

test('a grayed row and the space around the rows send nothing', () => {
	const page = loadPage().init();
	page.sent();
	page.row('sleep').click();
	page.el('list').click();
	page.headings()[0].click();
	page.context.doConfirm('sleep');
	page.context.doConfirm('unknown');
	page.context.doConfirm('');
	page.context.doConfirm(undefined);
	page.context.doConfirm(null);
	assert.deepStrictEqual(page.sent(), []);
});

test('a row without an id can never be confirmed', () => {
	for (const id of ['', undefined, null]) {
		const page = loadPage().init({ items: [{ type: 'action', id, label: 'Broken' }] });
		page.sent();
		page.context.doConfirm(id);
		assert.deepStrictEqual(page.sent(), []);
	}
});

test('a preset row confirms its action with its value', () => {
	const page = loadPage().init({
		current: 'preset:run:b',
		items: [
			{ type: 'preset', action: 'run', value: 'a', label: 'Flow A', hint: 'first' },
			{ type: 'preset', action: 'run', value: 'b', label: 'Flow B' },
			{ type: 'preset', action: 'run', value: 'c', label: 'Flow C', disabled: true },
			{ type: 'separator', id: 'ignored', label: 'ignored' }
		]
	});
	assert.deepStrictEqual(page.labels(), ['Nothing', 'Flow A', 'Flow B', 'Flow C']);
	assert.deepStrictEqual(
		page.rows().map((r) => r.dataset.id),
		['none', 'preset:run:a', 'preset:run:b', 'preset:run:c']
	);
	assert.strictEqual(page.row('preset:run:a').title, 'first');
	assert.strictEqual(page.row('preset:run:a').className, 'row');
	assert.strictEqual(page.row('preset:run:b').title, '');
	assert.strictEqual(page.row('preset:run:c').className, 'row disabled');
	assert.strictEqual(page.el('btn-edit-current').hidden, true);
	page.sent();
	page.row('preset:run:b').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'run', parameter: 'b' }]);
});

test('a preset without its action or value is refused by name', () => {
	for (const broken of [{ value: 'a' }, { action: 'run' }, { action: 1, value: 'a' }]) {
		const page = loadPage();
		const items = [{ type: 'preset', label: 'Flow', ...broken }];
		assert.throws(() => page.context.init(payload({ items })), {
			message: 'action picker preset needs its action and value'
		});
	}
});

test('the new workflow row asks the host for the workflow editor', () => {
	const page = loadPage().init({ items: [{ type: 'new_workflow', label: 'New workflow' }] });
	const row = page.row('__new_workflow__');
	assert.strictEqual(row.textContent, 'New workflow');
	assert.strictEqual(row.className, 'row');
	page.sent();
	row.click();
	assert.deepStrictEqual(page.sent(), [{ action: 'new_workflow' }]);
});

test('an init with no items still offers Nothing', () => {
	const page = loadPage().init({ items: undefined, current: 'none' });
	assert.deepStrictEqual(page.labels(), ['Nothing']);
});

// ============================================================
// 4/ The current action's edit button
// ============================================================

test('the edit button shows only for a current action that takes a parameter', () => {
	const shown = (overrides) => !loadPage().init(overrides).el('btn-edit-current').hidden;
	assert.strictEqual(shown({ current: 'type_text' }), true);
	assert.strictEqual(shown({ current: 'lock' }), false);
	assert.strictEqual(shown({ current: 'none' }), false);
	assert.strictEqual(shown({ current: 'gone' }), false);
	assert.strictEqual(shown({ current: 'type_text', editCurrentLabel: '' }), false);
	assert.strictEqual(shown({ current: 'type_text', editCurrentLabel: undefined }), false);
	const grayed = ITEMS.map((it) => ({ ...it, disabled: true }));
	assert.strictEqual(shown({ current: 'type_text', items: grayed }), false);
});

test('the edit button reopens the editor on the current value', () => {
	const items = [
		{ type: 'action', id: 'type_text', label: 'Type', parameter: 'text', parameterValue: 'hi' }
	];
	const page = loadPage().init({ current: 'type_text', items });
	assert.strictEqual(page.el('btn-edit-current').textContent, 'Edit');
	page.sent();
	page.el('btn-edit-current').click();
	assert.strictEqual(page.el('param').hidden, false);
	assert.strictEqual(page.el('param-input').value, 'hi');
	assert.deepStrictEqual(page.sent(), []);
});

test('the edit button asks the host again for a kind the page does not edit', () => {
	const items = [{ type: 'action', id: 'open_url', label: 'Open', parameter: 'url' }];
	const page = loadPage().init({ current: 'open_url', items });
	page.sent();
	page.el('btn-edit-current').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'open_url' }]);
	assert.strictEqual(page.el('param').hidden, true);
});

test('the edit button does nothing once the current action has no parameter', () => {
	const page = loadPage().init({ current: 'lock' });
	page.sent();
	page.el('btn-edit-current').click();
	assert.deepStrictEqual(page.sent(), []);
});

test('without the editor strings a parameter action is left to the host', () => {
	const page = loadPage().init({ parameterStrings: undefined });
	page.sent();
	page.row('type_text').click();
	assert.deepStrictEqual(page.sent(), [{ action: 'confirm', id: 'type_text' }]);
	assert.strictEqual(page.el('param').hidden, true);
	assert.strictEqual(PARAMETER_STRINGS.save, 'Save');
});
