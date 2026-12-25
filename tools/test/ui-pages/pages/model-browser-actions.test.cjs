// tools/test/ui-pages/pages/model-browser-actions.test.cjs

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
const {
	MLX,
	OLLAMA,
	event,
	loadPage,
	quietPage,
	expanded,
	open,
	sectionPage
} = require('../support/mutation-model-browser-page.cjs');

test('a header toggles by click, Enter and Space, and keeps the focus', () => {
	const page = quietPage({ models: [{ name: 'a', backend: 'ollama' }] });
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
	const page = quietPage({ models: [{ name: 'a', backend: 'ollama' }] });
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
	const page = quietPage({ models: [{ name: 'a', backend: 'ollama' }] });
	page.context.toggleGroup('nothing', false);
	const bare = quietPage(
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
	const page = quietPage({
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
	const page = quietPage({ models: [{ name: 'mlx-model', backend: 'mlx' }] });
	page.search('mlx');
	page.toggle('mlx').onclick();
	assert.equal(open(page, 'mlx'), false);
	page.byId.search.value = '';
	page.filterTo('mlx');
	assert.equal(open(page, 'mlx'), true);
});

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
	const page = quietPage(
		{
			backends: [{ ...OLLAMA, ...backend }],
			models: [{ name: 'x', backend: 'ollama' }],
			...payload
		},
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
		[
			{ state: 'unsupported', reason_key: 'reason.arch' },
			'Install Ollama',
			true,
			'No Ollama on this machine'
		],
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
	const actions = [
		{ id: 'port', text: 'Port' },
		{ id: 'token', disabled: true },
		{ id: 'odd', disabled: 1 }
	];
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
	const page = quietPage({ backends: [{ ...MLX, add_model: true }] });
	const [label, button, error] = page.paragraph('mlx', 'group-add').children;
	assert.equal(label.textContent, 'MLX id');
	button.onclick();
	assert.equal(error.textContent, 'Bad MLX id');
	assert.throws(() => quietPage({ backends: [{ id: 'new', add_model: true }] }), {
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
