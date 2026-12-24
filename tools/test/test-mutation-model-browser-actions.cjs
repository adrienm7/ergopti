// tools/test/test-mutation-model-browser-actions.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Interaction Tests
 * DESCRIPTION:
 * What the mouse and the keyboard do on the shared model selector page: opening
 * groups, header tools, row actions, selection and the messages they post.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { loadPage, event } = require('./support/mutation-model-browser-page.cjs');

const OLLAMA = { id: 'ollama', brand: 'Ollama', emoji: '🦙', kind: 'local', available: true };
const MLX = { id: 'mlx', brand: 'MLX', emoji: '🍎', kind: 'local', available: true };
const API = { id: 'api', brand: 'API', emoji: '☁', kind: 'remote', available: true };

/** Loads a page, injects one payload and forgets the ready message. */
function pageWith(payload, options) {
	const page = loadPage(options);
	page.inject({ backend: 'ollama', models: [], backends: [OLLAMA, MLX, API], ...payload });
	page.take();
	return page;
}

const expanded = (toggle) => toggle.getAttribute('aria-expanded') === 'true';
const open = (page, id) => expanded(page.toggle(id));

test('a header toggles by click, Enter and Space, and keeps the focus', () => {
	const page = pageWith({ models: [{ name: 'a', backend: 'ollama' }] });
	const click = event();
	page.toggle('ollama').onclick(click);
	assert.equal(click.stopped, 1);
	assert.equal(open(page, 'ollama'), true);
	assert.equal(page.document.activeElement, page.toggle('ollama'));
	page.toggle('ollama').onclick();
	assert.equal(open(page, 'ollama'), false);
	page.toggle('ollama').onclick({});
	assert.equal(open(page, 'ollama'), true);
	for (const [key, expected] of [
		['Enter', false],
		[' ', true]
	]) {
		const press = event({ key });
		page.toggle('ollama').onkeydown(press);
		assert.equal(press.prevented, 1);
		assert.equal(open(page, 'ollama'), expected);
	}
	const other = event({ key: 'a' });
	page.toggle('ollama').onkeydown(other);
	assert.equal(other.prevented, 0);
	assert.equal(open(page, 'ollama'), true);
});

test('a click on the header toggles, except on a real control', () => {
	const page = pageWith({ models: [{ name: 'a', backend: 'ollama' }] });
	for (const tag of ['button', 'input', 'select', 'textarea', 'a', 'label']) {
		const control = page.document.createElement(tag);
		const inner = control.appendChild(page.document.createElement('b'));
		page.cell('ollama').onclick({ target: control });
		assert.equal(open(page, 'ollama'), false, tag);
		page.cell('ollama').onclick({ target: inner });
		assert.equal(open(page, 'ollama'), false, tag);
	}
	let expected = false;
	for (const ev of [undefined, {}, { target: {} }, { target: page.document.createElement('p') }]) {
		page.cell('ollama').onclick(ev);
		expected = !expected;
		assert.equal(open(page, 'ollama'), expected);
	}
});

test('toggling what the last render did not draw is harmless', () => {
	const page = pageWith({ models: [{ name: 'a', backend: 'ollama' }] });
	page.context.toggleGroup('nothing', false);
	const bare = pageWith(
		{ models: [{ name: 'a', backend: 'ollama' }] },
		{
			decorate: (el) => {
				if (el.tagName === 'BUTTON') el.focus = undefined;
			}
		}
	);
	bare.toggle('ollama').onclick();
	assert.equal(open(bare, 'ollama'), true);
});

test('a narrowing opens what matches, until closed under that same narrowing', () => {
	const page = pageWith({
		models: [
			{ name: 'aa', backend: 'ollama' },
			{ name: 'ab', backend: 'mlx' }
		]
	});
	page.search('a');
	assert.deepEqual([open(page, 'ollama'), open(page, 'mlx')], [true, true]);
	page.toggle('ollama').onclick();
	assert.equal(open(page, 'ollama'), false);
	page.context.render();
	assert.equal(open(page, 'ollama'), false);
	page.toggle('ollama').onclick();
	assert.equal(open(page, 'ollama'), true);
	page.toggle('ollama').onclick();
	page.search('aa');
	assert.equal(open(page, 'ollama'), true);
	page.search('');
	assert.equal(open(page, 'ollama'), false);
	page.filterTo('ollama');
	assert.equal(open(page, 'ollama'), true);
});

test('a search and a filter of the same text are different narrowings', () => {
	const page = pageWith({ models: [{ name: 'mlx-model', backend: 'mlx' }] });
	page.search('mlx');
	page.toggle('mlx').onclick();
	assert.equal(open(page, 'mlx'), false);
	page.byId.search.value = '';
	page.filterTo('mlx');
	assert.equal(open(page, 'mlx'), true);
});

/** A local backend with two provider sections, opened. */
function sectionPage(payload = {}) {
	const page = pageWith({
		models: [
			{ name: 'a1', backend: 'ollama', provider: 'a', installed: true },
			{ name: 'b1', backend: 'ollama', provider: 'b', installed: true }
		],
		...payload
	});
	page.toggle('ollama').onclick();
	const a = () => page.sectionToggle('ollama\u0000a');
	const b = () => page.sectionToggle('ollama\u0000b');
	return { page, a, b };
}

test('a section opens for the current or selected model, then as the user left it', () => {
	const { page, a, b } = sectionPage({ active: 'a1' });
	assert.deepEqual([expanded(a()), expanded(b())], [true, false]);
	// Open by default with no record of it: one click still closes it.
	a().onclick();
	assert.equal(expanded(a()), false);
	assert.equal(page.document.activeElement, a());
	b().onclick();
	assert.equal(expanded(b()), true);
	b().onclick();
	assert.equal(expanded(b()), false);
	page.context.selectRow('ollama\u0000b1');
	page.context.render();
	assert.deepEqual([expanded(a()), expanded(b())], [false, false]);
	const fresh = sectionPage();
	fresh.page.context.selectRow('ollama\u0000b1');
	fresh.page.context.render();
	assert.deepEqual([expanded(fresh.a()), expanded(fresh.b())], [false, true]);
});

test('a search opens every matching section, closable under that search', () => {
	const { page, a } = sectionPage();
	page.search('1');
	assert.equal(expanded(a()), true);
	a().onclick();
	assert.equal(expanded(a()), false);
	a().onclick();
	assert.equal(expanded(a()), true);
	page.search('');
	assert.equal(expanded(a()), false);
});

test('a section toggle moves focus with the arrows and opens with Enter', () => {
	const { page, a, b } = sectionPage({ active: 'a1' });
	const down = event({ key: 'ArrowDown' });
	a().onkeydown(down);
	assert.equal(down.prevented, 1);
	assert.equal(page.document.activeElement, page.row('a1'));
	page.row('a1').onkeydown(event({ key: 'ArrowDown', target: page.row('a1') }));
	assert.equal(page.document.activeElement, b());
	const up = event({ key: 'ArrowUp' });
	b().onkeydown(up);
	assert.equal(up.prevented, 1);
	assert.equal(page.document.activeElement, page.row('a1'));
	const enter = event({ key: 'Enter' });
	b().onkeydown(enter);
	assert.equal(enter.prevented, 1);
	assert.equal(expanded(b()), true);
});

test('focus stops at the ends and on what cannot take it', () => {
	const { page, a, b } = sectionPage();
	b().focus();
	page.context.moveFocus(b(), 1);
	assert.equal(page.document.activeElement, b());
	page.context.moveFocus(b(), -1);
	assert.equal(page.document.activeElement, a());
	b().focus = undefined;
	page.context.moveFocus(a(), 1);
	assert.equal(page.document.activeElement, a());
});

/** The tools and adders of the Ollama header. */
function header(backend, payload, options) {
	const page = pageWith(
		{ backends: [{ ...OLLAMA, ...backend }], models: [{ name: 'x', backend: 'ollama' }], ...payload },
		options
	);
	const tools = () => page.paragraph('ollama', 'group-tools');
	const adders = () => page.paragraph('ollama', 'group-add');
	return { page, tools, adders };
}

test('the install button captions each state', () => {
	const cases = [
		[{ state: 'available' }, 'Install Ollama', false, undefined],
		[{ state: 'available', reason_key: 'reason.arch' }, 'Install Ollama', false, undefined],
		[{ state: 'running', percent: 0 }, 'Installing Ollama 0%', true, undefined],
		[{ state: 'running', percent: null }, 'Installing Ollama', true, undefined],
		[{ state: 'installed' }, 'model', true, 'Installed <Ollama>'],
		[{ state: 'checking' }, 'Checking Ollama', true, undefined],
		[{ state: 'unsupported', reason_key: 'reason.arch' }, 'Install Ollama', true, 'No Ollama on this machine'],
		[{ state: 'unsupported' }, 'Install Ollama', true, undefined]
	];
	for (const [install, text, disabled, title] of cases) {
		const button = header({ install }).tools().children[0];
		assert.equal(button.tagName, 'BUTTON');
		assert.equal(button.type, 'button');
		assert.equal(button.className, 'act install');
		assert.equal(button.textContent, install.state === 'installed' ? 'Installed <{name}>' : text);
		assert.equal(button.disabled, disabled, install.state);
		assert.equal(button.title, title);
		assert.equal(button.getAttribute('aria-description'), title === undefined ? null : title);
	}
	const unnamed = header({ brand: '', install: { state: 'available' } });
	assert.equal(unnamed.tools().children[0].textContent, 'Install ollama');
	assert.throws(() => header({ install: { state: 'odd' } }), {
		message: 'Unknown install state for backend ollama'
	});
});

test('install notes say why it refuses or did not start', () => {
	const notes = (backend) =>
		header(backend)
			.tools()
			.children.filter((c) => c.className === 'install-note')
			.map((c) => [c.tagName, c.getAttribute('role'), c.textContent]);
	const note = (text) => ['OUTPUT', 'alert', text];
	const install = { state: 'unsupported', reason_key: 'reason.arch' };
	assert.deepEqual(notes({ install }), [note('No Ollama on this machine')]);
	assert.deepEqual(notes({ brand: undefined, install }), [note('No ollama on this machine')]);
	assert.deepEqual(notes({ install, reason_key: 'reason.arch' }), []);
	assert.deepEqual(notes({ install: { state: 'installed', reason_key: 'reason.arch' } }), []);
	assert.deepEqual(notes({ install: { state: 'available', failed_key: 'reason.failed' } }), [
		note('Ollama failed')
	]);
	assert.deepEqual(
		notes({ brand: undefined, install: { state: 'available', failed_key: 'reason.failed' } }),
		[note('ollama failed')]
	);
});

test('installing shows running at once and asks the driver once', () => {
	const { page, tools } = header({ install: { state: 'available' } });
	const button = tools().children[0];
	button.onclick();
	assert.deepEqual(page.take(), [{ action: 'group_action', backend: 'ollama', id: 'install' }]);
	assert.equal(tools().children[0].textContent, 'Installing Ollama');
	assert.equal(tools().children[0].disabled, true);
	tools().children[0].onclick();
	assert.deepEqual(page.take(), []);
	// The button of the replaced catalogue no longer acts.
	const stale = header({ install: { state: 'available' } });
	const old = stale.tools().children[0];
	stale.page.inject({ models: [], backends: [] });
	old.onclick();
	assert.deepEqual(stale.page.take(), []);
});

test('backend actions post their id unless disabled or stale', () => {
	const actions = [{ id: 'port', text: 'Port' }, { id: 'token', disabled: true }, { id: 'odd', disabled: 1 }];
	const { page, tools } = header({ actions });
	const [port, token, odd] = tools().children;
	assert.deepEqual(
		[port, token, odd].map((b) => [b.type, b.className, b.textContent, b.disabled]),
		[
			['button', 'act', 'Port', false],
			['button', 'act', '', true],
			['button', 'act', '', false]
		]
	);
	port.onclick();
	token.onclick();
	assert.deepEqual(page.take(), [{ action: 'group_action', backend: 'ollama', id: 'port' }]);
	page.inject({ models: [], backends: [] });
	port.onclick();
	assert.deepEqual(page.take(), []);
	assert.equal(header({ actions: 'x' }).tools().children.length, 0);
});

test('adding a model: a labelled field that validates before posting', () => {
	const { page, adders } = header({ add_model: true });
	const [label, button, error] = adders().children;
	const input = label.children[0];
	assert.equal(label.tagName, 'LABEL');
	assert.equal(label.className, 'add-label');
	assert.equal(label.textContent, 'Ollama id');
	assert.equal(input.type, 'text');
	assert.equal(input.className, 'add-input');
	assert.equal(input.value, '');
	assert.equal(input.getAttribute('spellcheck'), 'false');
	assert.equal(input.getAttribute('autocomplete'), 'off');
	assert.equal(button.type, 'button');
	assert.equal(button.className, 'act');
	assert.equal(button.textContent, 'Add model');
	assert.equal(error.tagName, 'OUTPUT');
	assert.equal(error.className, 'add-error');
	assert.equal(error.getAttribute('role'), 'alert');
	button.onclick();
	assert.equal(error.textContent, 'Bad Ollama id');
	assert.equal(input.getAttribute('aria-invalid'), 'true');
	assert.deepEqual(page.take(), []);
	input.value = '  qwen3:4b ';
	button.onclick();
	assert.equal(error.textContent, '');
	assert.equal(input.getAttribute('aria-invalid'), 'false');
	const message = { action: 'add_model', backend: 'ollama', name: 'qwen3:4b' };
	assert.deepEqual(page.take(), [message]);
	const other = event({ key: 'a' });
	input.onkeydown(other);
	assert.equal(other.prevented, 0);
	assert.deepEqual(page.take(), []);
	const enter = event({ key: 'Enter' });
	input.onkeydown(enter);
	assert.equal(enter.prevented, 1);
	assert.deepEqual(page.take(), [message]);
	page.inject({ models: [], backends: [] });
	input.value = 'bad id';
	error.textContent = 'kept';
	button.onclick();
	input.dispatch('input');
	assert.equal(error.textContent, 'kept');
	assert.deepEqual(page.take(), []);
});

test('a draft typed in a replaced field is not kept', () => {
	const backends = [{ ...OLLAMA, add_model: true }];
	const page = loadPage();
	const input = () => page.table.querySelectorAll('input.add-input')[0];
	page.inject({ models: [], backends, session: 1 });
	const old = input();
	page.inject({ models: [], backends, session: 1 });
	old.value = 'stale';
	old.dispatch('input');
	page.context.render();
	assert.equal(input().value, '');
});

test('the MLX field has its own texts; an unknown local backend is refused', () => {
	const page = pageWith({ backends: [{ ...MLX, add_model: true }] });
	const [label, button, error] = page.paragraph('mlx', 'group-add').children;
	assert.equal(label.textContent, 'MLX id');
	button.onclick();
	assert.equal(error.textContent, 'Bad MLX id');
	assert.throws(() => pageWith({ backends: [{ id: 'new', add_model: true }] }), {
		message: 'No add-model text for backend new'
	});
});

test('adding a provider posts the chosen one, the first by default', () => {
	const providers = [{ id: 'a"', label: 'A<' }, { id: 'b' }];
	const { page, adders } = header({ providers });
	const [label, button] = adders().children;
	const select = label.children[0];
	assert.equal(label.tagName, 'LABEL');
	assert.equal(label.className, 'add-label');
	assert.equal(label.textContent, 'Provider');
	assert.equal(select.tagName, 'SELECT');
	assert.equal(select.className, 'provider-select');
	assert.equal(
		select.innerHTML,
		'<option value="a&quot;">A&lt;</option><option value="b">b</option>'
	);
	assert.equal(select.value, 'a"');
	assert.equal(button.type, 'button');
	assert.equal(button.className, 'act');
	assert.equal(button.textContent, 'Add provider');
	const post = (provider) => [{ action: 'add_provider', backend: 'ollama', provider }];
	select.value = 'b';
	button.onclick();
	assert.deepEqual(page.take(), post('b'));
	select.value = '';
	button.onclick();
	assert.deepEqual(page.take(), post('a"'));
	page.inject({ models: [], backends: [] });
	button.onclick();
	assert.deepEqual(page.take(), []);
	assert.equal(header({ providers: [] }).adders().children.length, 0);
	assert.equal(header({ providers: 'ab' }).adders().children.length, 0);
});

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
	const page = pageWith({ active: 'cur', models: ROWS, capabilities: { disable: true }, ...extra });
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
	const button = page.row(name).querySelectorAll('button').find((b) => b.getAttribute('data-act') === act);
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
	const model = { name: 'r', backend: 'ollama', actions: [{ id: 'one' }, { id: 'two', text: 'Two' }] };
	const { page } = rowPage({ models: [model] });
	const button = page.row('r').querySelectorAll('button').filter((b) => b.getAttribute('data-act') === 'row')[1];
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
	const page = pageWith({});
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
	const page = pageWith({});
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
	const page = pageWith({ models: [{ name: 'ab', backend: 'mlx' }] });
	page.search('a');
	page.filterTo('mlx');
	page.toggle('mlx').onclick();
	assert.equal(open(page, 'mlx'), false);
	page.filterTo('');
	assert.equal(open(page, 'mlx'), true);
});
