// tools/test/ui-pages/pages/model-browser-selection.test.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Drafts, Rows And Keys
 * DESCRIPTION:
 * The field being typed in across renders, the selected row, the row actions,
 * the keys and what a replaced catalogue may no longer do.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	API,
	MLX,
	OLLAMA,
	event,
	loadPage,
	quietPage,
	expanded,
	open,
	sectionPage
} = require('../support/mutation-model-browser-page.cjs');

/** Two add fields, with selection calls of every input recorded. */
function draftingPage(selectable = true) {
	const calls = [];
	const page = loadPage({
		decorate: (el) => {
			if (el.tagName === 'INPUT' && selectable) {
				el.setSelectionRange = (...args) => calls.push([el, ...args]);
			}
		}
	});
	const backends = [
		{ ...OLLAMA, add_model: true },
		{ ...MLX, add_model: true }
	];
	const payload = { models: [], backends, session: 1 };
	page.inject(payload);
	const inputs = () => page.table.querySelectorAll('input.add-input');
	return { page, inputs, calls, payload };
}

test('a render gives the field being typed in its focus and selection back', () => {
	const { page, inputs, calls } = draftingPage();
	const [mlx] = inputs();
	mlx.focus();
	Object.assign(mlx, { selectionStart: 0, selectionEnd: 3, selectionDirection: 'backward' });
	page.context.render();
	const [newMlx, newOllama] = inputs();
	assert.equal(page.document.activeElement, newMlx);
	assert.equal(newOllama.focusCount, 0);
	assert.deepEqual(calls, [[newMlx, 0, 3, 'backward']]);
});

test('a selection is restored only when both its ends are known', () => {
	for (const ends of [
		{ selectionStart: null, selectionEnd: 3 },
		{ selectionStart: 1, selectionEnd: null }
	]) {
		const { page, inputs, calls } = draftingPage();
		Object.assign(inputs()[0], ends);
		inputs()[0].focus();
		page.context.render();
		assert.equal(page.document.activeElement, inputs()[0]);
		assert.deepEqual(calls, []);
	}
	const plainPage = draftingPage(false);
	Object.assign(plainPage.inputs()[0], { selectionStart: 1, selectionEnd: 2 });
	plainPage.inputs()[0].focus();
	plainPage.page.context.render();
	assert.equal(plainPage.page.document.activeElement, plainPage.inputs()[0]);
});

test('no focus is taken back across catalogues or without a table query', () => {
	const stale = draftingPage();
	stale.inputs()[0].focus();
	stale.page.inject(stale.payload);
	assert.equal(stale.inputs()[0].focusCount, 0);
	const blind = draftingPage();
	blind.inputs()[0].focus();
	blind.page.table.querySelectorAll = undefined;
	blind.page.context.render();
	assert.equal(blind.calls.length, 0);
});

const ROWS = [
	{ name: 'cur', backend: 'ollama', installed: true },
	{ name: 'ready', backend: 'ollama', installed: true },
	{ name: 'missing', backend: 'ollama', url: 'u' },
	{ name: 'mine', backend: 'ollama', custom: true },
	{ name: 'kept', backend: 'ollama', installed: true, deletable: false }
];

/** The Ollama group opened over rows of every kind. */
function rowPage(extra = {}) {
	const page = quietPage({
		active: 'cur',
		models: ROWS,
		capabilities: { disable: true },
		...extra
	});
	page.toggle('ollama').onclick();
	const use = () => page.byId['btn-use'].disabled;
	const selected = () =>
		page.rows().filter((tr) => tr.getAttribute('aria-selected') === 'true').length;
	return { page, use, selected };
}

test('selection follows one row and arms the use button only when it can act', () => {
	const { page, use, selected } = rowPage();
	assert.equal(use(), true);
	page.row('ready').onclick();
	assert.equal(use(), false);
	assert.equal(selected(), 1);
	assert.equal(page.row('ready').getAttribute('aria-selected'), 'true');
	assert.equal(page.row('ready').className, 'selected');
	page.row('missing').onclick({ target: {} });
	assert.equal(use(), true);
	assert.equal(page.row('ready').getAttribute('aria-selected'), 'false');
	assert.equal(page.row('ready').className, '');
	assert.equal(page.row('missing').className, 'missing selected');
	page.row('cur').onclick({});
	assert.equal(use(), true);
	page.row('ready').onfocus();
	assert.equal(use(), false);
	page.context.selectRow('nope');
	assert.equal(selected(), 0);
	assert.equal(use(), true);
	assert.deepEqual(page.take(), []);
});

test('the footer buttons use the selection and disable the AI', () => {
	const { page } = rowPage();
	const click = (id) => page.byId[id].dispatch('click');
	click('btn-use');
	page.row('missing').onclick();
	click('btn-use');
	assert.deepEqual(page.take(), []);
	page.row('ready').onclick();
	click('btn-use');
	assert.deepEqual(page.take(), [{ action: 'select_model', name: 'ready', backend: 'ollama' }]);
	click('btn-disable');
	assert.deepEqual(page.take(), [{ action: 'disable_model' }]);
	const off = rowPage({ capabilities: { disable: false } });
	off.page.byId['btn-disable'].dispatch('click');
	assert.deepEqual(off.page.take(), []);
});

/** Clicks one action button of a row, as the browser reports it. */
function press(page, name, act) {
	const button = page
		.row(name)
		.querySelectorAll('button')
		.find((b) => b.getAttribute('data-act') === act);
	const ev = event({ target: button });
	page.row(name).onclick(ev);
	return ev;
}

test('each row button posts its action and does not select', () => {
	const { page, selected } = rowPage();
	const message = (action, name) => ({ action, name, backend: 'ollama' });
	assert.equal(press(page, 'ready', 'use').stopped, 1);
	press(page, 'missing', 'download');
	press(page, 'ready', 'delete');
	press(page, 'mine', 'remove');
	press(page, 'missing', 'source');
	assert.deepEqual(page.take(), [
		message('select_model', 'ready'),
		message('download_model', 'missing'),
		message('delete_model', 'ready'),
		message('remove_custom_model', 'mine'),
		{ action: 'open_url', url: 'u' }
	]);
	assert.equal(selected(), 0);
});

test('a row action is refused when the row no longer allows it', () => {
	const { page } = rowPage();
	const { runAction } = page.context;
	const off = { name: 'n', backend: 'ollama', available: false, installed: true };
	for (const act of ['use', 'download', 'delete', 'remove', 'unknown']) runAction(off, act);
	runAction({ name: 'n', backend: 'ollama', installed: true }, 'download');
	runAction({ name: 'n', backend: 'ollama' }, 'delete');
	runAction({ name: 'n', backend: 'ollama' }, 'use');
	assert.deepEqual(page.take(), []);
	runAction({ name: 'n', installed: true }, 'use');
	assert.deepEqual(page.take(), [{ action: 'select_model', name: 'n' }]);
	runAction({ name: 'n', url: 'fallback' }, 'source', null);
	assert.deepEqual(page.take(), [{ action: 'open_url', url: 'fallback' }]);
});

test('a backend row action posts its id while the backend can run', () => {
	const model = {
		name: 'r',
		backend: 'ollama',
		actions: [{ id: 'one' }, { id: 'two', text: 'Two' }]
	};
	const { page } = rowPage({ models: [model] });
	const button = page
		.row('r')
		.querySelectorAll('button')
		.filter((b) => b.getAttribute('data-act') === 'row')[1];
	page.row('r').onclick(event({ target: button }));
	assert.deepEqual(page.take(), [
		{ action: 'row_action', id: 'two', name: 'r', backend: 'ollama' }
	]);
	const { runAction } = page.context;
	runAction({ name: 'l', actions: [{ id: 'z' }] }, 'row', null, '0');
	assert.deepEqual(page.take(), [{ action: 'row_action', id: 'z', name: 'l' }]);
	runAction(model, 'row', null, '2');
	runAction({ name: 'r' }, 'row', null, '0');
	runAction({ name: 'r', actions: 'x' }, 'row', null, '0');
	runAction({ ...model, pending: 'download' }, 'row', null, '0');
	page.inject({ backends: [{ ...OLLAMA, available: false }], models: [] });
	runAction(model, 'row', null, '0');
	assert.deepEqual(page.take(), []);
});

test('a click that is not on an action button selects the row', () => {
	const { page, selected } = rowPage();
	const tr = page.row('ready');
	tr.onclick(event({ target: tr }));
	assert.equal(selected(), 1);
	const bare = event({ target: page.row('cur') });
	delete bare.stopPropagation;
	page.row('cur').onclick(bare);
	const button = page.row('ready').querySelectorAll('button')[0];
	page.row('ready').onclick({ target: button });
	assert.equal(page.take().length, 1);
});

test('a double click uses the row when it can be used', () => {
	const { page, selected } = rowPage();
	page.row('missing').ondblclick();
	assert.deepEqual(page.take(), []);
	page.row('ready').ondblclick();
	assert.deepEqual(page.take(), [{ action: 'select_model', name: 'ready', backend: 'ollama' }]);
	assert.equal(selected(), 1);
});

test('row keys: Enter uses, Space selects, Delete and Backspace remove', () => {
	const { page, selected } = rowPage();
	const key = (name, value) => {
		const ev = event({ key: value, target: page.row(name) });
		page.row(name).onkeydown(ev);
		return ev.prevented;
	};
	assert.equal(key('ready', ' '), 1);
	assert.equal(selected(), 1);
	assert.deepEqual(page.take(), []);
	page.context.selectRow('nope');
	assert.equal(key('ready', 'Enter'), 1);
	assert.equal(selected(), 1);
	assert.deepEqual(page.take(), [{ action: 'select_model', name: 'ready', backend: 'ollama' }]);
	for (const value of ['Delete', 'Backspace']) {
		assert.equal(key('ready', value), 1);
		assert.equal(key('mine', value), 1);
		assert.equal(key('kept', value), 1);
		assert.equal(key('missing', value), 1);
		assert.deepEqual(page.take(), [
			{ action: 'delete_model', name: 'ready', backend: 'ollama' },
			{ action: 'remove_custom_model', name: 'mine', backend: 'ollama' }
		]);
	}
	assert.equal(key('ready', 'x'), 0);
	assert.deepEqual(page.take(), []);
});

test('row arrows move one stop, and keys from a button inside are left alone', () => {
	const { page } = rowPage();
	const names = page.names();
	const row = () => page.row(names[1]);
	const down = event({ key: 'ArrowDown', target: row() });
	row().onkeydown(down);
	assert.equal(down.prevented, 1);
	assert.equal(page.document.activeElement, page.row(names[2]));
	const up = event({ key: 'ArrowUp', target: row() });
	row().onkeydown(up);
	assert.equal(up.prevented, 1);
	assert.equal(page.document.activeElement, page.row(names[0]));
	const inner = event({ key: 'Enter', target: {} });
	row().onkeydown(inner);
	assert.equal(inner.prevented, 0);
});

test('rows of a replaced catalogue no longer act', () => {
	const { page, selected } = rowPage();
	const old = page.row('ready');
	page.inject({ backend: 'ollama', models: ROWS, backends: [OLLAMA] });
	old.onclick();
	old.ondblclick();
	old.onkeydown(event({ key: 'Delete', target: old }));
	old.onfocus();
	assert.equal(selected(), 0);
	assert.deepEqual(page.take(), []);
});

test('headers of a replaced catalogue no longer toggle', () => {
	const { page, a } = sectionPage();
	const group = page.toggle('ollama');
	const section = a();
	page.inject({ backends: [OLLAMA], models: [{ name: 'a1', backend: 'ollama', provider: 'a' }] });
	group.onclick();
	section.onclick();
	assert.equal(open(page, 'ollama'), true);
	assert.equal(expanded(a()), false);
});

test('Escape closes the window unless something else owns the key', () => {
	const page = quietPage({});
	const key = (properties) => {
		const ev = event(properties);
		page.fire('keydown', ev);
		return [ev.prevented, page.take()];
	};
	assert.deepEqual(key({ key: 'Escape' }), [1, [{ action: 'close' }]]);
	assert.deepEqual(key({ key: 'Enter' }), [0, []]);
	assert.deepEqual(key({ key: 'Escape', isComposing: true }), [0, []]);
	assert.deepEqual(key({ key: 'Escape', keyCode: 229 }), [0, []]);
	assert.deepEqual(key({ key: 'Escape', defaultPrevented: true }), [0, []]);
});

test('the footer is set at load, before any payload', () => {
	const page = loadPage({ strings: null });
	assert.equal(page.byId['btn-use'].disabled, true);
	assert.equal(page.byId['btn-disable'].hidden, true);
});

test('headers and tools are built from the elements a browser expects', () => {
	const { page } = sectionPage({
		backends: [
			{ ...OLLAMA, add_model: true, actions: [{ id: 'p' }], providers: [{ id: 'q' }] },
			API
		]
	});
	const tags = (elements) => elements.map((el) => el.tagName);
	assert.equal(page.headRow('ollama').tagName, 'TR');
	assert.equal(page.sectionToggle('ollama\u0000a').tagName, 'BUTTON');
	assert.equal(page.sectionToggle('ollama\u0000a').parentNode.parentNode.parentNode.tagName, 'TR');
	assert.equal(page.toggle('ollama').tagName, 'BUTTON');
	assert.deepEqual(tags(page.cell('ollama').children), ['H2', 'P', 'P']);
	assert.deepEqual(tags(page.paragraph('ollama', 'group-tools').children), ['BUTTON']);
	assert.deepEqual(tags(page.paragraph('ollama', 'group-add').children), [
		'LABEL',
		'BUTTON',
		'OUTPUT',
		'LABEL',
		'BUTTON'
	]);
	assert.equal(page.paragraph('ollama', 'group-add').children[0].children[0].tagName, 'INPUT');
});

test('the source button opens the link it was drawn with', () => {
	const model = { name: 's', backend: 'ollama', url: 'shown' };
	const { page } = rowPage({ models: [model] });
	model.url = 'later';
	press(page, 's', 'source');
	assert.deepEqual(page.take(), [{ action: 'open_url', url: 'shown' }]);
});

test('a row without a backend sends a message without one', () => {
	const page = quietPage({});
	const sent = [];
	page.window.webkit.messageHandlers.model_browser_bridge.postMessage = (message) =>
		sent.push(Object.keys(message));
	page.context.runAction({ name: 'l', installed: true }, 'use');
	page.context.runAction({ name: 'l', actions: [{ id: 'z' }] }, 'row', null, '0');
	assert.deepEqual(sent, [
		['action', 'name'],
		['action', 'id', 'name']
	]);
});

test('changing the filter under the same search is a new narrowing', () => {
	const page = quietPage({ models: [{ name: 'ab', backend: 'mlx' }] });
	page.search('a');
	page.filterTo('mlx');
	page.toggle('mlx').onclick();
	assert.equal(open(page, 'mlx'), false);
	page.filterTo('');
	assert.equal(open(page, 'mlx'), true);
});
