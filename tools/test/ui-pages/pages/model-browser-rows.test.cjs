// tools/test/ui-pages/pages/model-browser-rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Rows
 * DESCRIPTION:
 * The cells, chips, actions, classes and accessibility state of one drawn row,
 * and what a render keeps of the table.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	API2,
	API,
	MLX,
	OLLAMA,
	loadPage,
	pageOfRows,
	pageWith,
	plain,
	open
} = require('../support/mutation-model-browser-page.cjs');

/** The markup of the one row a payload draws. */
function rowHtml(model, payload = {}) {
	const page = loadPage();
	page.inject({ backends: [], models: [model], ...payload });
	// A grouped row shows once its group is open.
	if (model.backend && page.group(model.backend)) page.toggle(model.backend).onclick();
	return page.rows()[0].innerHTML;
}

/** The seven cells of a row, from what varies between rows. */
function cells({ check = '', name, disk = '—', ram = '—', params = '—', status, actions }) {
	return (
		`<td class="center">${check}</td><td class="">${name}</td>` +
		`<td class="num">${disk}</td><td class="num">${ram}</td><td class="num">${params}</td>` +
		`<td class="center">${status}</td><td class="col-actions">${actions}</td>`
	);
}

const DOT_OFF = '<svg class="dot" aria-hidden="true" focusable="false"></svg> Available';
const DOT_ON = '<svg class="dot on" aria-hidden="true" focusable="false"></svg> Installed';
const BUTTON = (act, text, extra = '') =>
	`<button type="button" class="act${extra}" data-act="${act}">${text}</button>`;
const SOURCE =
	'<button type="button" class="act link" data-act="source" data-url="u?a&amp;b"' +
	' title="Source &quot;page&quot;" aria-label="Source &quot;page&quot;">↗</button>';

test('a bare missing row: no chips, download offered', () => {
	assert.equal(
		rowHtml({ name: 'a<' }),
		cells({
			name: '<b class="name-cell">a&lt;</b>',
			status: DOT_OFF,
			actions: BUTTON('download', 'Download')
		})
	);
	assert.match(rowHtml({}), /<b class="name-cell"><\/b>/);
});

test('a full current row: sizes, chips, hint, source', () => {
	assert.equal(
		rowHtml(
			{
				name: 'm',
				family: 'F<',
				provider: 'P',
				custom: true,
				is_default: true,
				type: 'completion',
				hint_key: 'hint.small',
				disk_gb: 4,
				ram_gb: 8,
				params_b: 7,
				installed: true,
				url: 'u?a&b'
			},
			{ active: 'm' }
		),
		cells({
			check: '<b class="mark on" aria-hidden="true">✓</b>',
			name:
				'<b class="name-cell">m</b><small class="sub">F&lt;</small>' +
				' <small class="chip">custom</small> <small class="chip default">default</small>' +
				' <small class="chip completion">completion</small>' +
				'<small class="sub hint">Small &amp; fast</small>',
			disk: '4 GB',
			ram: '8 GB',
			params: '7 B',
			status: DOT_ON,
			actions: BUTTON('remove', 'Remove', ' danger') + SOURCE
		})
	);
	assert.match(rowHtml({ name: 'm', provider: 'P<' }), /<small class="sub">P&lt;<\/small>/);
});

test('an installed row offers use and delete', () => {
	assert.equal(
		rowHtml({ name: 'm', installed: true, type: 'chat' }),
		cells({
			name: '<b class="name-cell">m</b>',
			status: DOT_ON,
			actions: BUTTON('use', 'Use') + BUTTON('delete', 'Delete', ' danger')
		})
	);
});

test('status of a downloading, unknown or remote row', () => {
	const status = (model, payload) =>
		/<td class="center">(<data.*?)<\/td>/.exec(rowHtml(model, payload))[1];
	assert.equal(
		status({ name: 'm', pending: 'download', progress: 0 }),
		'<data class="status pending" value="downloading">Downloading 0%</data>'
	);
	assert.equal(
		status({ name: 'm', pending: 'download', progress: null, inventory_unknown: true }),
		'<data class="status pending" value="downloading">Downloading</data>'
	);
	assert.equal(
		status({ name: 'm', inventory_unknown: true }),
		'<data class="status" value="unknown">Unknown</data>'
	);
	const remote = { name: 'm', backend: 'api', custom: true };
	assert.equal(
		status(remote, { backends: [API] }),
		'<data class="status remote" value="remote">Online</data>'
	);
	// A custom API entry is not a custom local model: no remove, no delete.
	assert.match(
		rowHtml(remote, { backends: [API] }),
		/<td class="col-actions"><button type="button" class="act" data-act="use">Use<\/button><\/td>$/
	);
	assert.match(rowHtml({ name: 'm', inventory_unknown: 'yes' }), /Available/);
});

test('row actions of the backend are offered only while it can run', () => {
	const actions = [{ id: 'a', text: 'A<' }, { id: 'b' }];
	const column = (model, payload) =>
		/<td class="col-actions">(.*)<\/td>$/.exec(rowHtml(model, payload))[1];
	assert.equal(
		column({ name: 'm', downloadable: false, actions }),
		'<button type="button" class="act" data-act="row" data-index="0">A&lt;</button>' +
			'<button type="button" class="act" data-act="row" data-index="1"></button>'
	);
	assert.equal(column({ name: 'm', pending: 'download', actions }), '');
	assert.equal(
		column(
			{ name: 'm', backend: 'ollama', actions },
			{ backends: [{ ...OLLAMA, available: false }] }
		),
		''
	);
	assert.equal(column({ name: 'm', downloadable: false, actions: 'x' }), '');
	// A current model is not offered for use again.
	assert.equal(column({ name: 'm', installed: true, deletable: false }, { active: 'm' }), '');
});

test('row classes and accessibility state', () => {
	const off = { ...MLX, available: false };
	const page = pageWith({
		backends: [off],
		active: 'cur',
		backend: '',
		models: [
			{ name: 'cur', installed: true },
			{ name: 'ok', installed: true },
			{ name: 'missing' },
			{ name: 'refused', installed: true, available: false },
			{ name: 'offline', installed: true, backend: 'mlx' }
		]
	});
	page.toggle('mlx').onclick();
	const state = (name) => {
		const tr = page.row(name);
		return [
			tr.className,
			tr.getAttribute('aria-disabled'),
			tr.getAttribute('aria-selected'),
			tr.getAttribute('aria-current'),
			tr.getAttribute('data-nav'),
			tr.tabIndex
		];
	};
	assert.deepEqual(state('cur'), ['active', 'false', 'false', 'true', 'true', 0]);
	assert.deepEqual(state('ok'), ['', 'false', 'false', null, 'true', 0]);
	assert.deepEqual(state('missing'), ['missing', 'true', 'false', null, 'true', 0]);
	assert.deepEqual(state('refused'), ['unavailable', 'true', 'false', null, 'true', 0]);
	assert.deepEqual(state('offline'), ['unavailable', 'true', 'false', null, 'true', 0]);
	page.context.selectRow('\u0000missing');
	page.context.render();
	assert.deepEqual(state('missing'), ['missing selected', 'true', 'true', null, 'true', 0]);
});

test('a row without setAttribute is still drawn', () => {
	const page = loadPage({
		decorate: (el) => {
			if (el.tagName === 'TR') el.setAttribute = undefined;
		}
	});
	page.context.injectModels({ models: [{ name: 'a' }] });
	assert.equal(page.bodies()[0].children[0].tabIndex, 0);
});

test('a render replaces the previous bodies and keeps other table children', () => {
	const page = loadPage();
	const thead = page.document.createElement('thead');
	page.table.appendChild(thead);
	page.inject({ models: [{ name: 'a' }] });
	page.context.render();
	assert.equal(page.table.children.length, 2);
	assert.equal(page.table.children[0], thead);
	page.table.querySelectorAll = undefined;
	page.context.render();
	assert.equal(page.table.children.length, 3);
});

test('a row without a name matches no search', () => {
	const page = pageWith({ backends: [], models: [{ family: 'f' }] });
	page.search('stryker');
	assert.equal(page.rows().length, 0);
});

test('each half of the split filter lists its backends one after the other', () => {
	const page = pageWith({ backends: [OLLAMA, MLX, API, API2] });
	assert.equal(
		page.byId['backend-filter'].innerHTML,
		'<option value="">All backends</option><optgroup label="Local">' +
			'<option value="mlx">🍎 MLX</option><option value="ollama">🦙 Ollama</option>' +
			'</optgroup><optgroup label="Remote">' +
			'<option value="api">☁ API</option><option value="api2">Other</option></optgroup>'
	);
});

test('progress of one backend leaves the same name of a later one alone', () => {
	const models = [
		{ name: 'a', backend: 'ollama' },
		{ name: 'a', backend: 'mlx' }
	];
	const page = pageOfRows(models);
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
