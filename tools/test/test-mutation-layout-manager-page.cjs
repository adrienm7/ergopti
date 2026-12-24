// tools/test/test-mutation-layout-manager-page.cjs

/**
 * ==============================================================================
 * MODULE: Layout Manager Rendering And Bridge
 * DESCRIPTION:
 * Pins what the layout manager page draws, which control takes the focus after
 * a redraw, every message it posts and how it builds the Windows DLL images of
 * a layout source.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	STRINGS,
	button,
	buttons,
	entry,
	findAll,
	loadLayoutManager,
	picture,
	plain,
	raw,
	rowItem,
	state,
	tr
} = require('./support/mutation-layout-manager-page.cjs');

/** A page with its strings and one state, its ready message consumed. */
function open(over, options) {
	const page = loadLayoutManager(options);
	page.context.initData({ strings: STRINGS, state: state(over) });
	page.flush();
	page.messages.length = 0;
	return page;
}

/** What the page posted since the last call, once its timers ran. */
function posted(page) {
	page.flush();
	return page.messages.splice(0);
}

/** Every element of the list carrying a class. */
function withClass(root, name) {
	return findAll(root, (el) => el.className === name);
}

// =====================================
// ===== 1/ Load and host protocol =====
// =====================================

{
	const page = loadLayoutManager({ locale: 'de' });
	assert.deepEqual(page.locales, ['de']);
	assert.deepEqual(page.errors, []);
	assert.deepEqual(page.messages, [], 'ready waits for its timer');
	assert.deepEqual(posted(page), [{ action: 'ready' }]);
}
for (const locale of ['', undefined, 5]) {
	const page = loadLayoutManager({ locale });
	assert.deepEqual(page.locales, []);
	assert.deepEqual(page.errors, [
		['layout manager: no window._i18n_locale seeded; the page language stays fr']
	]);
}

{
	const page = loadLayoutManager();
	posted(page);
	for (const action of [
		'ready',
		'refresh',
		'install',
		'update',
		'uninstall',
		'select',
		'install_system',
		'add_source',
		'open_homepage',
		'close',
		'open_editor'
	]) {
		page.context.send(action);
		assert.deepEqual(posted(page), [{ action }]);
	}
	page.context.send('install', 'a', { dll: 'kb' });
	assert.deepEqual(posted(page), [{ action: 'install', id: 'a', dll: 'kb' }]);
	for (const action of ['', 'delete'])
		assert.throws(() => page.context.send(action), {
			message: 'layout manager: unknown action ' + action
		});
	for (const [id, action] of [
		['btn-refresh', 'refresh'],
		['btn-editor', 'open_editor'],
		['btn-close', 'close']
	]) {
		page.byId.get(id).click();
		assert.deepEqual(posted(page), [{ action }]);
	}
	const enter = page.document.dispatch('keydown', { key: 'Enter' });
	const taken = page.document.dispatch('keydown', { key: 'Escape', defaultPrevented: true });
	assert.equal(enter.defaultPrevented, false);
	assert.deepEqual(posted(page), []);
	assert.equal(taken.defaultPrevented, true);
	const escape = page.document.dispatch('keydown', { key: 'Escape' });
	assert.equal(escape.defaultPrevented, true);
	assert.deepEqual(posted(page), [{ action: 'close' }]);
}

// Strings: translated marks, the window title, missing keys left alone.
{
	const page = loadLayoutManager();
	const status = page.byId.get('catalogue-status');
	const heading = page.document.querySelectorAll('[data-i18n]');
	const title = heading.find((el) => el.tagName === 'TITLE');
	const close = page.byId.get('btn-close');
	const refresh = page.byId.get('btn-refresh');
	refresh.textContent = 'kept';
	for (const data of [null, undefined, 'x', 7]) {
		page.context.initData(data);
		assert.equal(status.textContent, '', 'junk initData draws nothing');
	}
	page.context.initData({
		strings: {
			'layout_manager.window_title': 'Title',
			'layout_manager.btn_close': 'Shut',
			'layout_manager.source_none': ''
		}
	});
	assert.equal(page.document.title, 'Title');
	assert.equal(title.textContent, '', 'the title goes to document.title only');
	assert.equal(close.textContent, 'Shut');
	assert.equal(refresh.textContent, 'kept');
	assert.equal(status.textContent, '', 'a present empty string wins over the key');
	for (const strings of ['abc', null, undefined]) {
		page.context.initData({ strings });
		assert.equal(status.textContent, '');
		assert.equal(close.textContent, 'Shut');
	}
	assert.equal(page.context._t('missing.key'), 'missing.key');
	assert.equal(page.context._t('layout_manager.btn_close'), 'Shut');
}
{
	const page = loadLayoutManager();
	page.context.initData({ strings: { k: '%s-%s-%s' } });
	assert.equal(page.context._fmt('k', 'a'), 'a--');
	assert.equal(page.context._fmt('k', 'a', 2), 'a-2-');
}

// The editor button and the state.
{
	const page = loadLayoutManager();
	const editor = page.byId.get('btn-editor');
	assert.equal(editor.hidden, true);
	page.context.initData({ source_editor: true });
	assert.equal(editor.hidden, false);
	for (const value of [false, 'true', undefined]) {
		page.context.initData({ source_editor: value });
		assert.equal(editor.hidden, true);
	}
	const status = page.byId.get('catalogue-status');
	const functionState = Object.assign(() => {}, { source: 'network' });
	for (const value of [null, undefined, 'x', functionState]) {
		page.context.updateState(value);
		assert.equal(status.textContent, 'layout_manager.source_none');
		assert.equal(page.byId.get('empty').hidden, false);
	}
}

// =====================================
// ===== 2/ Page chrome ================
// =====================================

{
	const page = open({ source: 'network', error: { code: 'odd' } });
	const status = page.byId.get('catalogue-status');
	const result = page.byId.get('result');
	const refresh = page.byId.get('btn-refresh');
	const empty = page.byId.get('empty');
	assert.equal(
		status.textContent,
		raw('layout_manager.source_network') + ' ' + tr('layout_manager.error_generic', 'odd')
	);
	assert.equal(status.classList.contains('is-error'), true);
	assert.equal(result.hidden, true);
	assert.equal(refresh.disabled, false);
	assert.equal(empty.hidden, false);

	page.context.updateState(
		state({
			index: { layouts: [entry('a')] },
			busy: { id: 'a', action: 'install' },
			result: { id: 'a', ok: false, detail: 'why' }
		})
	);
	assert.equal(status.classList.contains('is-error'), false);
	assert.equal(refresh.disabled, true);
	assert.equal(empty.hidden, true);
	assert.equal(result.hidden, false);
	assert.equal(
		result.textContent,
		tr('layout_manager.result_failed', 'a', raw('layout_manager.failure_other'))
	);
	assert.equal(result.title, 'why');
	assert.equal(result.classList.contains('is-error'), true);
	page.context.updateState(state({ result: { id: 'a', ok: true }, busy: { id: 4 } }));
	assert.equal(result.classList.contains('is-error'), false);
	assert.equal(result.title, '');
	assert.equal(refresh.disabled, false);
	assert.equal(page.byId.get('layout-list').children.length, 0, 'old rows are removed');
}

// =====================================
// ===== 3/ One card ===================
// =====================================

const span = (tag, attributes, content) => [tag, attributes, content];
const btn = (action, label, disabled = false, extra = {}) =>
	span(
		'button',
		{ ...extra, type: 'button', disabled, action },
		raw('layout_manager.btn_' + label)
	);

{
	const card = entry('a b.c/é_-9', {
		name: 'Full',
		author: 'Ann',
		licence: 'MIT',
		version: '2',
		homepage: 'https://e.org',
		extension: { files: [{ path: 'hotstrings/x.toml' }, { path: 'menu/shortcuts.lua' }] }
	});
	const page = open({
		index: { layouts: [card] },
		installed: { [card.id]: { id: card.id, sha256: 'old', version: '1' } },
		active: card.id,
		capabilities: {
			install_system: { scope: 'none', reason: 'layout_manager.reason_sys' },
			add_source: { scope: 'all' }
		}
	});
	const noteId = 'reason-install_system-a_b_c___-9';
	assert.deepEqual(picture(rowItem(page, card.id)), [
		'li',
		{ class: 'layout layout-update', id: card.id },
		[
			span('article', { class: 'layout-card' }, [
				span('header', { class: 'layout-header' }, [
					span('h2', { class: 'layout-name', tabindex: '-1' }, 'Full'),
					span('ul', { class: 'layout-badges' }, [
						span('li', { class: 'badge badge-update' }, raw('layout_manager.status_update')),
						span('li', { class: 'badge badge-active' }, raw('layout_manager.status_active'))
					])
				]),
				span('ul', { class: 'layout-meta' }, [
					span('li', {}, tr('layout_manager.meta_author', 'Ann')),
					span('li', {}, tr('layout_manager.meta_licence', 'MIT')),
					span('li', {}, tr('layout_manager.meta_version', '2')),
					span('li', {}, tr('layout_manager.meta_installed_version', '1'))
				]),
				span('p', { class: 'layout-content' }, tr('layout_manager.extension_content', 1, 1)),
				span(
					'p',
					{ class: 'layout-content layout-content-note' },
					raw('layout_manager.extension_opt_in')
				),
				span('footer', { class: 'layout-actions' }, [
					btn('open_homepage', 'homepage', false, { class: 'link' }),
					btn('update', 'update'),
					btn('uninstall', 'uninstall', false, { class: 'danger' }),
					btn('install_system', 'install_system', true, { 'aria-describedby': noteId }),
					span('p', { class: 'action-reason', id: noteId }, 'layout_manager.reason_sys'),
					btn('add_source', 'add_source')
				])
			])
		]
	]);
}

// A card with nothing optional.
{
	const page = open({ index: { layouts: [entry('a')] } });
	assert.deepEqual(picture(rowItem(page, 'a')), [
		'li',
		{ class: 'layout layout-available', id: 'a' },
		[
			span('article', { class: 'layout-card' }, [
				span('header', { class: 'layout-header' }, [
					span('h2', { class: 'layout-name', tabindex: '-1' }, 'a'),
					span('ul', { class: 'layout-badges' }, [
						span('li', { class: 'badge badge-available' }, raw('layout_manager.status_available'))
					])
				]),
				span('ul', { class: 'layout-meta' }, ''),
				span('footer', { class: 'layout-actions' }, [
					btn('install', 'install'),
					btn('install_system', 'install_system')
				])
			])
		]
	]);
	assert.equal(button(page, 'a', 'install').attributes.class, undefined);
}

// Partial extension content and versions.
{
	const only = (path) => entry('a', { version: '1', extension: { files: [{ path }] } });
	for (const [path, counts] of [
		['hotstrings/x.toml', [1, 0]],
		['menu/shortcuts.lua', [0, 1]]
	]) {
		const page = open({
			index: { layouts: [only(path)] },
			installed: { a: { sha256: 's-a', version: '1' } }
		});
		assert.deepEqual(
			withClass(rowItem(page, 'a'), 'layout-content').map((el) => el.textContent),
			[tr('layout_manager.extension_content', ...counts)]
		);
		assert.deepEqual(
			withClass(rowItem(page, 'a'), 'layout-meta')[0].children.map((el) => el.textContent),
			[tr('layout_manager.meta_version', '1')]
		);
	}
	const page = open({ native: [{ dll: 'kb', name: 'K' }] });
	const item = rowItem(page, 'native:kb');
	assert.deepEqual(withClass(item, 'layout-meta')[0].children.map(picture), [
		['li', {}, tr('layout_manager.meta_dll', 'kb')]
	]);
	button(page, 'native:kb', 'uninstall').click();
	assert.deepEqual(posted(page), [{ action: 'uninstall', dll: 'kb' }]);
}

// Each button posts its action for its row.
{
	const page = open({
		index: { layouts: [entry('a', { homepage: 'https://e.org' })] },
		installed: { a: { sha256: 'old' } }
	});
	for (const [action, label] of [
		['open_homepage', 'homepage'],
		['update', 'update'],
		['select', 'select'],
		['uninstall', 'uninstall'],
		['add_source', 'add_source']
	]) {
		assert.equal(button(page, 'a', action).textContent, raw('layout_manager.btn_' + label));
		button(page, 'a', action).click();
		assert.deepEqual(posted(page), [{ action, id: 'a' }]);
		assert.ok(
			buttons(page, 'a').every((el) => !el.disabled),
			action + ' leaves the row enabled'
		);
	}
}

// The busy line: on the busy row only, silent for select and add_source.
{
	const layouts = [entry('a'), entry('b')];
	for (const [action, key] of [
		['install', 'layout_manager.busy_install'],
		['update', 'layout_manager.busy_install'],
		['uninstall', 'layout_manager.busy_uninstall'],
		['select', null],
		['add_source', null]
	]) {
		const page = open({ index: { layouts }, busy: { id: 'b', action } });
		assert.deepEqual(
			withClass(rowItem(page, 'b'), 'busy').map((el) => [el.tagName, el.textContent]),
			key ? [['P', raw(key)]] : [],
			action
		);
		assert.deepEqual(withClass(rowItem(page, 'a'), 'busy'), []);
		assert.ok([...buttons(page, 'a'), ...buttons(page, 'b')].every((el) => el.disabled));
	}
}

// « Install for all users » holds the rows until the next state.
{
	const page = open({ index: { layouts: [entry('a'), entry('b')] } });
	button(page, 'a', 'install_system').click();
	assert.deepEqual(posted(page), [{ action: 'install_system', id: 'a' }]);
	assert.ok([...buttons(page, 'a'), ...buttons(page, 'b')].every((el) => el.disabled));
	assert.equal(page.byId.get('btn-refresh').disabled, false);
	assert.deepEqual(
		withClass(rowItem(page, 'a'), 'busy').map((el) => el.textContent),
		[raw('layout_manager.busy_install')]
	);
	assert.deepEqual(withClass(rowItem(page, 'b'), 'busy'), []);
	page.context.updateState(state({ index: { layouts: [entry('a')] } }));
	assert.ok(buttons(page, 'a').every((el) => !el.disabled));
	assert.deepEqual(withClass(rowItem(page, 'a'), 'busy'), []);
}

// =====================================
// ===== 4/ Focus after a redraw =======
// =====================================

const two = (over) =>
	state({
		index: { layouts: [entry('a'), entry('b')] },
		...over
	});
const headingOf = (page, id) => findAll(rowItem(page, id), (el) => el.tagName === 'H2')[0];
const focusedAfter = (pick, next) => {
	const page = open(two());
	pick(page).focus();
	page.context.updateState(next);
	return page;
};

{
	const page = focusedAfter((p) => button(p, 'b', 'install_system'), two());
	assert.equal(page.document.activeElement, button(page, 'b', 'install_system'));
}
{
	const page = focusedAfter(
		(p) => button(p, 'b', 'install'),
		two({ busy: { id: 'a', action: 'install' } })
	);
	assert.equal(page.document.activeElement, headingOf(page, 'b'), 'disabled: the heading');
}
{
	const page = focusedAfter(
		(p) => button(p, 'b', 'install'),
		two({ installed: { b: { sha256: 's-b' } } })
	);
	assert.equal(page.document.activeElement, headingOf(page, 'b'), 'gone: the heading');
}
{
	const page = focusedAfter((p) => headingOf(p, 'b'), two());
	assert.equal(page.document.activeElement, headingOf(page, 'b'));
}
{
	const page = focusedAfter((p) => button(p, 'b', 'install'), state());
	assert.equal(page.document.activeElement, page.byId.get('btn-refresh'));
}
{
	const page = focusedAfter(
		(p) => button(p, 'b', 'install'),
		state({ result: { id: 'b', ok: true } })
	);
	assert.equal(page.document.activeElement, page.byId.get('result'));
}
{
	const page = focusedAfter((p) => p.byId.get('btn-close'), two());
	assert.equal(page.document.activeElement, page.byId.get('btn-close'), 'focus is not stolen');
	page.document.activeElement = page.document.body;
	page.context.updateState(two());
	assert.equal(page.document.activeElement, page.document.body);
}

// =====================================
// ===== 5/ Windows DLL images =========
// =====================================

/** A compiler standing for the layout editor's, which this page only calls. */
function compiler({ parsed = { ok: true, doc: 'DOC' }, build } = {}) {
	const calls = [];
	return {
		calls,
		parse: (text) => {
			calls.push(['parse', text]);
			return parsed;
		},
		windowsImages: (doc) => {
			calls.push(['build', doc]);
			return build ? build() : { dll_name: 'kb', dlls: { x64: 'AA==' } };
		}
	};
}

{
	const io = compiler();
	const page = open({}, { globals: { LayoutSourceIO: io } });
	page.context.compileSystemLayout({ id: 'a', source: 'toml' });
	assert.deepEqual(io.calls, [
		['parse', 'toml'],
		['build', 'DOC']
	]);
	assert.deepEqual(posted(page), [
		{ action: 'install_system', id: 'a', dll_name: 'kb', dlls: { x64: 'AA==' } }
	]);
	assert.equal(page.byId.get('result').hidden, true);
	for (const data of [null, undefined, {}, { id: 'a' }, { source: 's' }, { id: 1, source: 's' }])
		assert.throws(() => page.context.compileSystemLayout(data), {
			message: 'layout manager: compileSystemLayout needs an id and a source'
		});
}

/** Runs a compilation that fails after « Install for all users » on row a. */
function failedCompile(io) {
	const hostState = state({ index: { layouts: [entry('a')] } });
	const page = loadLayoutManager({ globals: { LayoutSourceIO: io } });
	page.context.initData({ strings: STRINGS, state: hostState });
	button(page, 'a', 'install_system').click();
	posted(page);
	page.context.compileSystemLayout({ id: 'a', source: 'toml' });
	assert.deepEqual(posted(page), [], 'nothing reaches the host');
	assert.ok(
		buttons(page, 'a').every((el) => !el.disabled),
		'the row is released'
	);
	const result = page.byId.get('result');
	assert.equal(result.hidden, false);
	assert.equal(
		result.textContent,
		tr('layout_manager.result_failed', 'a', raw('layout_manager.failure_compile'))
	);
	assert.equal(hostState.result, undefined, "the host's state object is left alone");
	assert.equal(page.errors.length, 1);
	assert.equal(page.errors[0][0], 'layout manager: a cannot be built for Windows');
	return { detail: result.title, error: page.errors[0][1] };
}

{
	const io = compiler({ parsed: { ok: false, error: { code: 'bad_key', path: 'keys.q' } } });
	const { detail, error } = failedCompile(io);
	assert.equal(detail, 'bad_key: keys.q');
	assert.deepEqual(
		[error.message, error.code, error.path],
		['bad_key: keys.q', 'bad_key', 'keys.q']
	);
	assert.deepEqual(plain(io.calls), [['parse', 'toml']]);
}
{
	const thrown = [
		[Object.assign(new Error('long text'), { code: 'c', path: 'p' }), 'c: p'],
		[new Error('boom'), 'boom'],
		[{ code: 5, message: 'numbered' }, 'numbered'],
		[null, 'null'],
		[undefined, 'undefined']
	];
	for (const [value, expected] of thrown) {
		const io = compiler({
			build: () => {
				throw value;
			}
		});
		assert.equal(failedCompile(io).detail, expected);
	}
}

console.log('layout manager page: all checks passed');
