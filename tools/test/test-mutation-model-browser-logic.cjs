// tools/test/test-mutation-model-browser-logic.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Logic Tests
 * DESCRIPTION:
 * The native entry points, row predicates, identifier rules, formatting and
 * sort orders of the shared model selector page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { STRINGS, loadPage, plain } = require('./support/mutation-model-browser-page.cjs');

const LOCAL = { id: 'ollama', brand: 'Ollama', emoji: '🦙', kind: 'local', available: true };
const REMOTE = { id: 'api', brand: 'API', emoji: '☁', kind: 'remote', available: true };

/** Loads a page holding the given rows on a local and a remote backend. */
function pageWith(models, extra = {}) {
	const page = loadPage();
	page.inject({ backend: 'ollama', backends: [LOCAL, REMOTE], models, ...extra });
	return page;
}

test('ready is posted at once, or when the document finishes loading', () => {
	assert.deepEqual(loadPage().messages, ['ready']);
	const page = loadPage({ readyState: 'loading' });
	assert.deepEqual(page.messages, []);
	page.fire('DOMContentLoaded');
	assert.deepEqual(page.messages, ['ready']);
});

test('the head is drawn at load only when the locale is already there', () => {
	assert.notEqual(loadPage().byId['head-row'].innerHTML, '');
	assert.equal(loadPage({ strings: null }).byId['head-row'].innerHTML, '');
});

test('a locale landing before any payload draws an empty page', () => {
	const calls = [];
	const page = loadPage({ strings: null, apply: (strings) => calls.push(strings) });
	page.window._i18n_strings = STRINGS;
	page.window.i18n_apply(STRINGS);
	assert.equal(calls.length, 1);
	assert.equal(calls[0], STRINGS);
	assert.equal(page.byId.toolbar.getAttribute('aria-label'), 'Search models');
	assert.equal(page.byId.count.textContent, '0/0');
	assert.equal(page.byId.current.textContent, 'Now: none');
	assert.equal(page.byId['backend-filter'].innerHTML, '<option value="">All backends</option>');
	assert.equal(page.byId['backend-filter'].value, '');
	assert.equal(page.bodies().length, 0);
});

test('a locale lands on a page without an earlier i18n_apply', () => {
	const page = loadPage({ strings: null });
	page.window._i18n_strings = STRINGS;
	page.window.i18n_apply(STRINGS);
	assert.equal(page.byId.count.textContent, '0/0');
});

test('a missing locale or key reads as empty; placeholders are filled by name', () => {
	const page = loadPage({ strings: null });
	assert.equal(page.context._t('model_browser.col_name'), '');
	page.window._i18n_strings = { k: '{name} and {total} and {zz}' };
	assert.equal(page.context._t('absent'), '');
	assert.equal(page.context._fmt('k', { name: 'x', total: 0 }), 'x and 0 and {zz}');
});

test('a payload without a model list is ignored', () => {
	const page = pageWith([{ name: 'a', backend: 'ollama' }]);
	for (const payload of [null, undefined, {}, { models: 'x' }, { models: {} }]) {
		page.inject(payload);
	}
	assert.equal(page.byId.count.textContent, '1/1');
});

test('the session is a positive safe integer stamped on every action', () => {
	const page = loadPage();
	for (const session of [0, -1, 1.5, '2', null, 2 ** 53]) {
		assert.throws(() => page.inject({ models: [], session }), {
			name: 'TypeError',
			message: 'Model browser session must be a positive safe integer'
		});
	}
	page.take();
	page.context.postModelAction({ action: 'x' });
	assert.deepEqual(page.take(), [{ action: 'x' }]);
	page.inject({ models: [], session: 1 });
	page.context.postModelAction({ action: 'x' });
	assert.deepEqual(page.take(), [{ action: 'x', session: 1 }]);
	page.inject({ models: [] });
	page.context.postModelAction({ action: 'x' });
	assert.deepEqual(page.take(), [{ action: 'x' }]);
});

test('typed model drafts survive only a payload of the same session', () => {
	const page = loadPage();
	const backends = [{ ...LOCAL, add_model: true }];
	const input = () => page.table.querySelectorAll('input.add-input')[0];
	const type = (text) => {
		input().value = text;
		input().dispatch('input');
	};
	page.inject({ models: [], backends, session: 3 });
	assert.equal(input().value, '');
	type('qwen');
	page.inject({ models: [], backends, session: 3 });
	assert.equal(input().value, 'qwen');
	page.inject({ models: [], backends, session: 4 });
	assert.equal(input().value, '');
	page.inject({ models: [], backends });
	type('llama');
	page.inject({ models: [], backends });
	assert.equal(input().value, '');
});

test('a brand carrying its own emoji is refused', () => {
	const page = loadPage();
	assert.throws(
		() => page.inject({ models: [], backends: [{ id: 'mlx', brand: 'MLX 🍎', emoji: '🍎' }] }),
		{ name: 'TypeError', message: 'Backend mlx brand must not carry its emoji' }
	);
	page.inject({ models: [], backends: [{ id: 'mlx', emoji: '🍎' }] });
	page.inject({ models: [], backends: [{ id: 'mlx', brand: 'MLX' }] });
	page.inject({ models: [], backends: [{ id: 'mlx', brand: 'MLX', emoji: '🍎' }] });
	// The brand check itself tolerates a hole in the list.
	page.context.checkBrand(null);
});

test('payload defaults: no backend, no active model, no backends', () => {
	const page = loadPage();
	page.inject({ models: [{ name: 'm', backend: 'ollama', installed: true }] });
	assert.equal(page.byId.current.textContent, 'Now: none');
	assert.equal(page.byId['backend-filter'].innerHTML, '<option value="">All backends</option>');
	assert.equal(page.bodies().length, 1);
	page.inject({ active: 'm', models: [{ name: 'm', backend: 'ollama' }] });
	assert.equal(page.row('m').getAttribute('aria-current'), 'true');
});

test('only an object of capabilities can offer disabling', () => {
	const hidden = (capabilities) => {
		const page = loadPage();
		page.inject({ models: [], capabilities });
		return page.byId['btn-disable'].hidden;
	};
	assert.equal(hidden({ disable: true }), false);
	assert.equal(hidden({ disable: 1 }), true);
	assert.equal(hidden({}), true);
	assert.equal(hidden(null), true);
	assert.equal(hidden(undefined), true);
	assert.equal(hidden(Object.assign(() => {}, { disable: true })), true);
});

test('a filter on a backend that left the payload is dropped', () => {
	const page = pageWith([{ name: 'a', backend: 'ollama' }]);
	page.filterTo('api');
	page.inject({ backends: [LOCAL, REMOTE], models: [{ name: 'a', backend: 'ollama' }] });
	assert.equal(page.byId['backend-filter'].value, 'api');
	assert.equal(page.byId.count.textContent, '0/1');
	page.inject({ backends: [LOCAL], models: [{ name: 'a', backend: 'ollama' }] });
	assert.equal(page.byId['backend-filter'].value, '');
	assert.equal(page.byId.count.textContent, '1/1');
});

test('download progress marks the named row of the named backend, clamped', () => {
	const models = [
		{ name: 'a', backend: 'ollama' },
		{ name: 'a', backend: 'mlx' },
		{ name: 'bare' },
		{ name: 5 }
	];
	const page = pageWith(models);
	const state = () => models.map((m) => [m.pending, m.progress]);
	for (const [percent, expected] of [
		[45.9, 45],
		[-5, 0],
		[150, 100],
		[0, 0],
		[100, 100],
		[null, null],
		['50', null],
		[Infinity, null],
		[NaN, null]
	]) {
		page.context.injectProgress({ name: 'a', backend: 'mlx', percent });
		assert.deepEqual([models[1].pending, models[1].progress], ['download', expected]);
		assert.equal(models[0].pending, undefined);
	}
	page.context.injectProgress({ name: 'bare', percent: 7 });
	assert.deepEqual(state()[2], ['download', 7]);
	page.context.injectProgress({ name: 5, percent: 7 });
	page.context.injectProgress({ name: 'zzz', percent: 7 });
	page.context.injectProgress(null);
	assert.deepEqual(state()[3], [undefined, undefined]);
	// A non-text name cannot be searched, so it leaves the list before the search.
	models.pop();
	page.search('bare');
	assert.match(page.row('bare').innerHTML, /Downloading 7%/);
	page.context.injectProgress({ name: 'bare', percent: 8 });
	assert.match(page.row('bare').innerHTML, /Downloading 8%/);
});

test('install progress updates only a backend that has an install', () => {
	const backends = [
		{ ...LOCAL, actions: [{ id: 'p' }], install: { state: 'available' } },
		{ ...REMOTE },
		{ id: 7, kind: 'local', install: { state: 'available' } }
	];
	const page = loadPage();
	page.inject({ models: [], backends });
	const button = () => page.paragraph('ollama', 'group-tools').children[0];
	for (const [percent, expected] of [
		[45.9, 45],
		[-5, 0],
		[150, 100],
		[null, null],
		['1', null],
		[Infinity, null]
	]) {
		page.context.injectInstallProgress({ backend: 'ollama', percent });
		assert.deepEqual(plain(backends[0].install), { state: 'running', percent: expected });
		assert.equal(
			button().textContent,
			expected === null ? 'Installing Ollama' : `Installing Ollama ${expected}%`
		);
	}
	page.context.injectInstallProgress(null);
	page.context.injectInstallProgress({ backend: 7, percent: 1 });
	page.context.injectInstallProgress({ backend: 'none', percent: 1 });
	page.context.injectInstallProgress({ backend: 'api', percent: 1 });
	assert.equal(backends[1].install, undefined);
	assert.deepEqual(plain(backends[2].install), { state: 'available' });
});

test('backends order: local by brand or id, case-insensitive, then remote as sent', () => {
	const page = loadPage();
	const backends = [
		{ id: 'z-remote', brand: 'Zed', kind: 'remote' },
		{ id: 'zeta', kind: 'local' },
		{ id: 'x', brand: 'beta', kind: 'local' },
		{ id: 'a-remote', brand: 'Abc', kind: 'remote' },
		{ id: 'y', brand: 'Alpha' },
		{ id: 'w', brand: 'Gamma', kind: 'local' },
		{ id: 'same1', brand: 'Same', kind: 'local' },
		{ id: 'same2', brand: 'same', kind: 'local' }
	];
	page.inject({ models: [], backends });
	assert.deepEqual(plain(page.context.orderedBackends().map((b) => b.id)), [
		'y',
		'x',
		'w',
		'same1',
		'same2',
		'zeta',
		'z-remote',
		'a-remote'
	]);
});

test('row identity is its backend and its name', () => {
	const { context } = loadPage();
	assert.equal(context.rowKey({ backend: 'b', name: 'n' }), 'b\u0000n');
	assert.equal(context.rowKey({}), '\u0000');
});

test('a row is found by identity first, then by bare name', () => {
	const page = pageWith([
		{ name: 'm', backend: 'api' },
		{ name: 'm', backend: 'ollama' },
		{ name: 'ollama\u0000m', backend: 'api' }
	]);
	assert.equal(page.context.findRow('ollama\u0000m').backend, 'ollama');
	assert.equal(page.context.findRow('m').backend, 'api');
	assert.equal(page.context.findRow('nope'), null);
});

test('readiness, selection, download and deletion rules', () => {
	const page = loadPage();
	page.inject({
		backend: 'ollama',
		active: 'cur',
		backends: [LOCAL, REMOTE, { id: 'off', kind: 'local', available: false }],
		models: []
	});
	const { context } = page;
	const verdict = (m) => [
		context.backendReady(m),
		context.isRemote(m),
		context.rowReady(m),
		context.isSelectable(m),
		context.isDownloadable(m),
		context.isDeletable(m)
	];
	const T = true;
	const F = false;
	const local = (extra) => ({ name: 'n', backend: 'ollama', ...extra });
	assert.deepEqual(verdict(local({ installed: true })), [T, F, T, T, F, T]);
	assert.deepEqual(verdict(local({})), [T, F, T, F, T, F]);
	assert.deepEqual(verdict(local({ installed: 1 })), [T, F, T, F, T, F]);
	assert.deepEqual(verdict(local({ downloadable: false })), [T, F, T, F, F, F]);
	assert.deepEqual(verdict(local({ installed: true, deletable: false })), [T, F, T, T, F, F]);
	assert.deepEqual(verdict(local({ installed: true, available: false })), [T, F, F, F, F, F]);
	assert.deepEqual(verdict(local({ installed: true, pending: 'download' })), [T, F, F, F, F, F]);
	assert.deepEqual(verdict({ name: 'n', backend: 'api' }), [T, T, T, T, F, F]);
	assert.deepEqual(verdict({ name: 'n', backend: 'api', installed: true }), [T, T, T, T, F, F]);
	assert.deepEqual(verdict({ name: 'n', backend: 'off', installed: true }), [F, F, F, F, F, F]);
	assert.deepEqual(verdict({ name: 'n', backend: 'gone', installed: true }), [T, F, T, T, F, T]);
	assert.deepEqual(verdict({ name: 'n', installed: true }), [T, F, T, T, F, T]);
	assert.equal(context.isCurrent({ name: 'cur', backend: 'ollama' }), true);
	assert.equal(context.isCurrent({ name: 'cur' }), true);
	assert.equal(context.isCurrent({ name: 'cur', backend: 'api' }), false);
	assert.equal(context.isCurrent({ name: 'n', backend: 'ollama' }), false);
});

test('a legacy row carries no backend even when one is named by the empty string', () => {
	const page = loadPage();
	page.inject({ models: [], backends: [{ id: '', kind: 'remote', available: false }] });
	assert.equal(page.context.backendReady({ name: 'n' }), true);
	assert.equal(page.context.isRemote({ name: 'n' }), false);
});

test('model identifiers typed to add a model', () => {
	const { context } = loadPage();
	const valid = (backend, ids) => {
		for (const id of ids) assert.equal(context.validModelIdentifier(backend, id), true, id);
	};
	const invalid = (backend, ids) => {
		for (const id of ids) assert.equal(context.validModelIdentifier(backend, id), false, String(id));
	};
	valid('ollama', [
		'a',
		'9x',
		'qwen3:4b',
		'a.b_c-d',
		'hf.co/Owner/Repo:Q4_K_M',
		'a/B/C',
		'a:B',
		'a'.repeat(200)
	]);
	invalid('ollama', [
		'',
		null,
		5,
		'a'.repeat(201),
		'_a',
		'-a',
		'A',
		'Aqwen',
		'a!',
		'a b',
		'a:',
		'a:_x',
		'a:x!',
		'a:b:c',
		'a/b/c/d',
		'a//b',
		'a/_b',
		'a/b!',
		'A/b'
	]);
	valid('mlx', ['Org/Model', '9/a.b_c-d', 'mlx-community/Qwen3-4B-4bit']);
	invalid('mlx', ['Org', 'a/b/c', '_a/b', 'a/_b', 'a!/b', 'a/b!', 'a/', '/b']);
	invalid('api', ['a', 'a/b']);
});

test('sizes and parameter counts', () => {
	const { context } = loadPage();
	assert.equal(context.fmtGb('8.00'), '8 GB');
	assert.equal(context.fmtGb(4.219), '4.22 GB');
	assert.equal(context.fmtGb(0.5), '0.5 GB');
	for (const value of [0, -1, undefined, 'x']) assert.equal(context.fmtGb(value), '—');
	assert.equal(context.fmtParams({ params_b: 7 }), '7 B');
	assert.equal(context.fmtParams({ params_b: 0 }), '—');
	assert.equal(context.fmtParams({}), '—');
	assert.equal(context.fmtParams({ params_b: 46, active_b: 13, is_moe: true }), '13 of 46 B');
	assert.equal(context.fmtParams({ params_b: 46, active_b: 13 }), '46 B');
	assert.equal(context.fmtParams({ params_b: 46, active_b: 0, is_moe: true }), '46 B');
	assert.equal(context.fmtParams({ params_b: 46, active_b: 46, is_moe: true }), '46 B');
	assert.equal(context.fmtParams({ params_b: 46, active_b: 50, is_moe: true }), '46 B');
});

test('markup is escaped and headings read emoji, brand, then kind', () => {
	const page = loadPage();
	assert.equal(page.context._escHtml('<a b="c">&'), '&lt;a b=&quot;c&quot;&gt;&amp;');
	assert.equal(page.context._escHtml(5), '5');
	assert.equal(page.context.backendHeading(LOCAL), '🦙 Ollama — Local');
	assert.equal(page.context.backendHeading(REMOTE), '☁ API — Remote');
	assert.equal(page.context.backendHeading({ id: 'x' }), 'x — Local');
	page.window._i18n_strings = {};
	assert.equal(page.context.backendHeading(LOCAL), '🦙 Ollama');
});

/** The drawn order of loose rows sorted by one column, ascending then descending. */
function orders(models, key, extra = {}) {
	const page = loadPage();
	page.inject({ models, ...extra });
	if (key !== 'name') page.context.setSort(key);
	const ascending = page.names();
	page.context.setSort(key);
	return [ascending, page.names()];
}

test('names sort case-insensitively by default, both ways, ties as sent', () => {
	const models = [{ name: 'b' }, { name: 'C' }, { name: 'a' }, { name: 'B' }];
	assert.deepEqual(orders(models, 'name'), [
		['a', 'b', 'B', 'C'],
		['C', 'b', 'B', 'a']
	]);
});

test('the current model leads, and installed ones lead', () => {
	const models = [{ name: 'a' }, { name: 'b', installed: true }, { name: 'c' }, { name: 'd', installed: true }];
	assert.deepEqual(orders(models, 'current', { active: 'c' }), [
		['c', 'a', 'b', 'd'],
		['a', 'b', 'd', 'c']
	]);
	assert.deepEqual(orders(models, 'installed'), [
		['b', 'd', 'a', 'c'],
		['a', 'c', 'b', 'd']
	]);
});

test('size columns sort as numbers', () => {
	for (const key of ['disk_gb', 'ram_gb', 'params_b']) {
		const models = [
			{ name: 'ten', [key]: 10 },
			{ name: 'nine', [key]: '9' },
			{ name: 'none' },
			{ name: 'big', [key]: 100 }
		];
		assert.deepEqual(orders(models, key), [
			['none', 'nine', 'ten', 'big'],
			['big', 'ten', 'nine', 'none']
		]);
	}
});

test('any other column sorts as lowercase text, missing values first', () => {
	const models = [
		{ name: '1', family: 'beta' },
		{ name: '2', family: null },
		{ name: '3', family: 'Alpha' },
		{ name: '4', family: 'BETA' },
		{ name: '5' }
	];
	assert.deepEqual(orders(models, 'family'), [
		['2', '5', '3', '1', '4'],
		['1', '4', '3', '2', '5']
	]);
});

test('the name sort key of local and API rows', () => {
	const page = pageWith([]);
	const key = (m) => plain(page.context.nameSortKey(m));
	assert.deepEqual(key({ name: 'Ab/Cd', backend: 'ollama' }), ['ab/cd', '']);
	assert.deepEqual(key({}), ['', '']);
	assert.deepEqual(key({ backend: 'api' }), ['', '\u0000']);
	assert.deepEqual(key({ name: 'P/Mo/x', backend: 'api' }), ['p', 'mo/x\u0000p/mo/x']);
	assert.deepEqual(key({ name: 'Solo', backend: 'api' }), ['solo', '\u0000solo']);
	assert.deepEqual(key({ name: 'a/b', backend: 'api', provider: 'Zed', model: 'M' }), [
		'zed',
		'm\u0000a/b'
	]);
	assert.equal(page.context.compareNames(['a', 'b'], ['a', 'c']), -1);
	assert.equal(page.context.compareNames(['a', 'c'], ['a', 'b']), 1);
	assert.equal(page.context.compareNames(['b', 'a'], ['a', 'z']), 1);
	assert.equal(page.context.compareNames(['a', 'b'], ['a', 'b']), 0);
});

test('API rows keep each provider together', () => {
	const page = pageWith([
		{ name: 'b/a', backend: 'api' },
		{ name: 'a/z', backend: 'api' },
		{ name: 'a-x/a', backend: 'api' },
		{ name: 'a/b', backend: 'api' }
	]);
	page.filterTo('api');
	assert.deepEqual(page.names(), ['a/b', 'a/z', 'a-x/a', 'b/a']);
});

test('progress of one backend leaves the same name of a later one alone', () => {
	const models = [
		{ name: 'a', backend: 'ollama' },
		{ name: 'a', backend: 'mlx' }
	];
	const page = pageWith(models);
	page.context.injectProgress({ name: 'a', backend: 'ollama', percent: 3 });
	assert.deepEqual([models[0].progress, models[1].progress], [3, undefined]);
});

test('brands compare in lowercase, so punctuation sorts before letters', () => {
	const page = loadPage();
	page.inject({ models: [], backends: [{ id: 'ab' }, { id: 'a_' }] });
	assert.deepEqual(plain(page.context.orderedBackends().map((b) => b.id)), ['a_', 'ab']);
});

test('a backend without an id never claims a row that names none', () => {
	const page = loadPage();
	page.inject({ models: [], backends: [{ kind: 'remote', available: false }] });
	assert.equal(page.context.backendReady({ name: 'n' }), true);
	assert.equal(page.context.isRemote({ name: 'n' }), false);
});
