// tools/test/test-mutation-model-browser-render.cjs

/**
 * ==============================================================================
 * MODULE: Model Selector Page Rendering Tests
 * DESCRIPTION:
 * The exact markup and structure the shared model selector page draws: column
 * heads, backend filter, groups, provider sections and rows.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { API, MLX, OLLAMA, PAGE_IDS, loadPage, pageWith } = require('./support/mutation-model-browser-page.cjs');

const API2 = { id: 'api2', brand: 'Other', kind: 'remote', available: true };

/** One header cell of the column head, as the page writes it. */
function th(cls, sort, label, sorted = 'none') {
	if (!sort) return `<th scope="col" class="${cls}">${label}</th>`;
	return (
		`<th scope="col" class="${cls}" aria-sort="${sorted}">` +
		`<button type="button" class="sort-btn" data-sort="${sort}">${label}</button></th>`
	);
}

/** The whole head for one sorted column. */
function head(key, direction) {
	const columns = [
		['col-current', 'current', 'H-current'],
		['col-name', 'name', 'H-name'],
		['col-num', 'disk_gb', 'H-disk'],
		['col-num', 'ram_gb', 'H-ram'],
		['col-num', 'params_b', 'H-params'],
		['col-status', 'installed', 'H-status'],
		['col-actions', null, 'H-actions']
	];
	return columns
		.map(([cls, sort, label]) => th(cls, sort, label, sort === key ? direction : 'none'))
		.join('');
}

test('the head names every column and marks the sorted one', () => {
	const page = loadPage();
	const headRow = page.byId['head-row'];
	assert.equal(headRow.innerHTML, head('name', 'ascending'));
	const buttons = () => headRow.querySelectorAll('button[data-sort]');
	assert.equal(buttons().length, 6);
	buttons()[1].onclick();
	assert.equal(headRow.innerHTML, head('name', 'descending'));
	buttons()[1].onclick();
	assert.equal(headRow.innerHTML, head('name', 'ascending'));
	buttons()[2].onclick();
	assert.equal(headRow.innerHTML, head('disk_gb', 'ascending'));
	buttons()[2].onclick();
	page.context.setSort('');
	page.context.setSort(null);
	assert.equal(headRow.innerHTML, head('disk_gb', 'descending'));
	buttons()[0].onclick();
	assert.equal(headRow.innerHTML, head('current', 'ascending'));
});

test('a head that cannot be queried is still written', () => {
	const page = loadPage({ strings: null });
	page.byId['head-row'].querySelectorAll = undefined;
	page.context.buildHead();
	assert.match(page.byId['head-row'].innerHTML, /^<th scope="col" class="col-current"/);
});

test('a document with none of the page elements loads and takes a payload', () => {
	const page = loadPage({ ids: [] });
	page.inject({ models: [{ name: 'a' }], backends: [OLLAMA], backend: 'ollama' });
	page.context.buildHead();
	page.context.buildFilter();
	page.context.render();
	page.context.updateFooter();
	page.context.updateCount(1, 1);
	page.context.updateCurrent();
	assert.deepEqual(page.messages, ['ready']);
});

test('each optional element may be absent on its own', () => {
	for (const missing of PAGE_IDS.filter((id) => id !== 'toolbar')) {
		const page = loadPage({ ids: PAGE_IDS.filter((id) => id !== missing) });
		page.inject({ models: [{ name: 'a', installed: true }], backends: [OLLAMA, API] });
		page.context.selectRow('a');
		assert.deepEqual(page.messages, ['ready'], missing);
	}
});

test('the backend filter splits local from remote when both exist', () => {
	const page = pageWith({ backends: [API, OLLAMA, { id: 'x"y', kind: 'local' }] });
	const select = page.byId['backend-filter'];
	assert.equal(
		select.innerHTML,
		'<option value="">All backends</option><optgroup label="Local">' +
			'<option value="ollama">🦙 Ollama</option><option value="x&quot;y">x&quot;y</option>' +
			'</optgroup><optgroup label="Remote"><option value="api">☁ API</option></optgroup>'
	);
	page.filterTo('ollama');
	page.context.buildFilter();
	assert.match(select.innerHTML, /<option value="ollama" selected>🦙 Ollama<\/option>/);
	assert.equal(select.value, 'ollama');
});

test('the backend filter is flat and hidden for a single kind or backend', () => {
	const label = (page) => page.byId['backend-filter-label'];
	const local = pageWith({ backends: [OLLAMA, MLX] });
	assert.equal(
		local.byId['backend-filter'].innerHTML,
		'<option value="">All backends</option><option value="mlx">🍎 MLX</option><option value="ollama">🦙 Ollama</option>'
	);
	assert.equal(local.byId['backend-filter'].hidden, false);
	assert.equal(label(local).hidden, false);
	const remote = pageWith({ backends: [API] });
	assert.equal(
		remote.byId['backend-filter'].innerHTML,
		'<option value="">All backends</option><option value="api">☁ API</option>'
	);
	assert.equal(remote.byId['backend-filter'].hidden, true);
	assert.equal(label(remote).hidden, true);
	const none = pageWith({ backends: [] });
	assert.equal(none.byId['backend-filter'].hidden, true);
});

test('elements without a hidden property are left without one', () => {
	const page = loadPage();
	for (const id of ['backend-filter', 'backend-filter-label', 'btn-disable']) {
		delete page.byId[id].hidden;
	}
	page.inject({ models: [], backends: [OLLAMA] });
	for (const id of ['backend-filter', 'backend-filter-label', 'btn-disable']) {
		assert.equal('hidden' in page.byId[id], false, id);
	}
});

test('the search reads name, family and provider, trimmed and case-insensitive', () => {
	const page = pageWith({
		backends: [],
		models: [{ name: 'Alpha' }, { name: 'n2', family: 'Qwen' }, { name: 'n3', provider: 'Meta' }]
	});
	const found = (query) => {
		page.search(query);
		return page.names();
	};
	assert.deepEqual(found('  ALPHA '), ['Alpha']);
	assert.deepEqual(found('qwen'), ['n2']);
	assert.deepEqual(found('meta'), ['n3']);
	assert.deepEqual(found('stryker was here'), []);
	assert.deepEqual(found('stryker'), []);
	assert.equal(page.byId.empty.style.display, 'block');
	assert.equal(page.byId.count.textContent, '0/3');
	assert.equal(page.bodies().length, 0);
	assert.deepEqual(found(''), ['Alpha', 'n2', 'n3']);
	assert.equal(page.byId.empty.style.display, 'none');
	assert.equal(page.byId.count.textContent, '3/3');
	assert.equal(page.bodies().length, 1);
});

test('the filter keeps its backend and rows without one', () => {
	const page = pageWith({
		models: [
			{ name: 'o', backend: 'ollama' },
			{ name: 'a', backend: 'api' },
			{ name: 'legacy' }
		]
	});
	page.filterTo('api');
	assert.equal(page.byId.count.textContent, '2/3');
	assert.deepEqual(page.names(), ['a', 'legacy']);
	page.filterTo('');
	assert.equal(page.byId.count.textContent, '3/3');
});

test('the active choice is stated with its backend emoji', () => {
	const current = (payload) => pageWith(payload).byId.current.textContent;
	assert.equal(current({ active: 'm' }), 'Now: 🦙 m');
	assert.equal(current({ active: '' }), 'Now: 🦙 none');
	assert.equal(current({ active: 'm', backend: 'gone' }), 'Now: m');
	assert.equal(current({ active: 'm', backend: 'api2', backends: [API2] }), 'Now: m');
});

test('local groups, one separator, then remote groups and legacy rows', () => {
	const page = pageWith({
		backends: [API, API2, OLLAMA, MLX],
		models: [
			{ name: 'o', backend: 'ollama' },
			{ name: 'm', backend: 'mlx' },
			{ name: 'r', backend: 'api' },
			{ name: 's', backend: 'api2' },
			{ name: 'legacy' },
			{ name: 'orphan', backend: 'gone' }
		]
	});
	const shape = page.bodies().map((b) => b.getAttribute('data-group') || b.className || 'loose');
	assert.deepEqual(shape, ['mlx', 'ollama', 'group-separator', 'api', 'api2', 'loose']);
	const loose = page.bodies()[5];
	assert.equal(loose.getAttribute('data-group'), null);
	assert.deepEqual(
		loose.children.map((tr) => tr.getAttribute('data-key')),
		['\u0000legacy', 'gone\u0000orphan']
	);
	const separator = page.bodies()[2];
	assert.equal(separator.getAttribute('aria-hidden'), 'true');
	assert.equal(separator.children.length, 1);
	assert.equal(separator.children[0].tagName, 'TR');
	assert.equal(separator.children[0].children[0].tagName, 'TD');
	assert.equal(separator.children[0].children[0].getAttribute('colspan'), '7');
});

test('no separator without a local group before a remote one', () => {
	const remoteOnly = pageWith({ models: [{ name: 'r', backend: 'api' }] });
	assert.equal(remoteOnly.bodies().length, 1);
	const localOnly = pageWith({ models: [{ name: 'o', backend: 'ollama' }, { name: 'l' }] });
	assert.equal(localOnly.bodies().length, 2);
});

test('an empty backend shows only when it has tools and nothing narrows it away', () => {
	const backends = [
		{ ...OLLAMA, actions: [{ id: 'port', text: 'Port' }] },
		{ ...MLX, add_model: true },
		{ ...API, providers: [{ id: 'p' }] },
		{ id: 'bare', kind: 'local', actions: [], providers: [] },
		{ id: 'odd', kind: 'local', actions: 'x', providers: 'y' }
	];
	const page = pageWith({ backends, models: [] });
	const shown = () => page.bodies().map((b) => b.getAttribute('data-group')).filter(Boolean);
	assert.deepEqual(shown(), ['mlx', 'ollama', 'api']);
	page.filterTo('mlx');
	assert.deepEqual(shown(), ['mlx']);
	// An empty group under its own filter is not forced open.
	assert.equal(page.toggle('mlx').getAttribute('aria-expanded'), 'false');
	page.toggle('mlx').onclick();
	assert.equal(page.toggle('mlx').getAttribute('aria-expanded'), 'true');
	page.filterTo('');
	page.search('zz');
	assert.deepEqual(shown(), []);
});

test('a backend header: classes, toggle text, counts and the collapsed active model', () => {
	const page = pageWith({
		active: 'b<',
		models: [
			{ name: 'a', backend: 'ollama' },
			{ name: 'b<', backend: 'ollama' },
			{ name: 'x', backend: 'mlx' }
		]
	});
	assert.equal(page.headRow('ollama').className, 'group');
	assert.equal(page.cell('ollama').tagName, 'TD');
	assert.equal(page.cell('ollama').getAttribute('colspan'), '7');
	const heading = page.cell('ollama').children[0];
	assert.equal(heading.tagName, 'H2');
	assert.equal(heading.className, 'group-heading');
	const toggle = page.toggle('ollama');
	assert.equal(toggle.type, 'button');
	assert.equal(toggle.className, 'group-toggle');
	assert.equal(toggle.getAttribute('data-group'), 'ollama');
	assert.equal(toggle.getAttribute('aria-expanded'), 'false');
	const start =
		'<b class="chevron" aria-hidden="true">▸</b> <b class="group-title">🦙 Ollama — Local</b>';
	assert.equal(
		toggle.innerHTML,
		start + ' <small class="group-count">2/2</small> <small class="group-active">Now: b&lt;</small>'
	);
	assert.equal(
		page.toggle('mlx').innerHTML,
		'<b class="chevron" aria-hidden="true">▸</b> <b class="group-title">🍎 MLX — Local</b>' +
			' <small class="group-count">1/1</small>'
	);
	assert.equal(page.group('ollama').children.length, 1);
	toggle.onclick();
	assert.equal(page.headRow('ollama').className, 'group expanded');
	assert.equal(page.toggle('ollama').getAttribute('aria-expanded'), 'true');
	assert.equal(page.toggle('ollama').innerHTML, start + ' <small class="group-count">2/2</small>');
	assert.equal(page.group('ollama').children.length, 3);
	page.search('a');
	assert.match(page.toggle('ollama').innerHTML, /<small class="group-count">1\/2<\/small>/);
});

test('an unavailable backend is classed and says why', () => {
	const off = { ...OLLAMA, available: false, reason_key: 'reason.off', add_model: true };
	const page = pageWith({ backends: [off], models: [{ name: 'a', backend: 'ollama' }] });
	assert.equal(page.headRow('ollama').className, 'group unavailable');
	const tools = page.paragraph('ollama', 'group-tools');
	assert.equal(tools.children.length, 1);
	assert.equal(tools.children[0].tagName, 'SMALL');
	assert.equal(tools.children[0].className, 'reason');
	assert.equal(tools.children[0].textContent, 'Runtime off');
	assert.equal(page.paragraph('ollama', 'group-add').children.length, 0);
	for (const backend of [
		{ ...off, reason_key: undefined },
		{ ...off, reason_key: 'absent' },
		{ ...off, available: true }
	]) {
		const other = pageWith({ backends: [backend], models: [{ name: 'a', backend: 'ollama' }] });
		assert.equal(
			other.paragraph('ollama', 'group-tools').children.filter((c) => c.className === 'reason').length,
			0
		);
	}
});

test('provider sections: loose rows first, then providers in alphabetical order', () => {
	const models = [
		{ name: 'z1', backend: 'ollama', provider: 'zeta' },
		{ name: 'own', backend: 'ollama' },
		{ name: 'a1', backend: 'ollama', provider: 'Beta' },
		{ name: 'b1', backend: 'ollama', provider: 'alpha<' },
		{ name: 'a2', backend: 'ollama', provider: 'Beta' },
		{ name: 'other', backend: 'mlx', provider: 'Beta' }
	];
	const page = pageWith({ models, active: 'a2' });
	page.toggle('ollama').onclick();
	const drawn = () =>
		page
			.group('ollama')
			.children.slice(1)
			.map((tr) =>
				tr.getAttribute('data-key')
					? tr.getAttribute('data-key').split('\u0000')[1]
					: tr.className
			);
	assert.deepEqual(drawn(), [
		'own',
		'group section',
		'group section expanded',
		'a1',
		'a2',
		'group section'
	]);
	const toggle = page.sectionToggle('ollama\u0000alpha<');
	assert.equal(toggle.type, 'button');
	assert.equal(toggle.className, 'group-toggle');
	assert.equal(toggle.getAttribute('aria-expanded'), 'false');
	assert.equal(toggle.getAttribute('data-nav'), 'true');
	assert.equal(
		toggle.innerHTML,
		'<b class="chevron" aria-hidden="true">▸</b> <b class="group-title">alpha&lt;</b>' +
			' <small class="group-count">1/1</small>'
	);
	assert.equal(toggle.parentNode.tagName, 'H3');
	assert.equal(toggle.parentNode.className, 'group-heading');
	assert.equal(toggle.parentNode.parentNode.getAttribute('colspan'), '7');
	const beta = () => page.sectionToggle('ollama\u0000Beta');
	assert.equal(beta().getAttribute('aria-expanded'), 'true');
	assert.doesNotMatch(beta().innerHTML, /group-active/);
	beta().onclick();
	assert.equal(beta().getAttribute('aria-expanded'), 'false');
	assert.match(
		beta().innerHTML,
		/<small class="group-count">2\/2<\/small> <small class="group-active">Now: a2<\/small>$/
	);
	beta().onclick();
	assert.equal(beta().getAttribute('aria-expanded'), 'true');
});

test('a section of an unavailable backend is classed, and counts follow the search', () => {
	const page = pageWith({
		backends: [{ ...OLLAMA, available: false }],
		models: [
			{ name: 'aa', backend: 'ollama', provider: 'p' },
			{ name: 'bb', backend: 'ollama', provider: 'p' }
		]
	});
	page.search('aa');
	const toggle = page.sectionToggle('ollama\u0000p');
	assert.equal(toggle.parentNode.parentNode.parentNode.className, 'group section unavailable expanded');
	assert.match(toggle.innerHTML, /<small class="group-count">1\/2<\/small>$/);
});

test('a remote group stays flat', () => {
	const page = pageWith({ models: [{ name: 'p/m', backend: 'api', provider: 'p' }] });
	page.toggle('api').onclick();
	assert.equal(page.table.querySelectorAll('button[data-section]').length, 0);
	assert.deepEqual(page.names(), ['p/m']);
});
