// tools/test/mutation/healthcheck-model-render.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Page Behaviour Tests
 * DESCRIPTION:
 * The HTML of the diagnostics page, compared whole: the shell of each section,
 * the summary and its buttons, the fields table and its log blocks, the items
 * table with its labels, states, order and permission fixes, and the opt-in
 * values the page never shows without details.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, t } from './lib/healthcheck-scripts.js';

const model = loadModel();

/**
 * The inside of the page's only section, whose shell the shell tests compare.
 * @param {object} section Schema section.
 * @param {object} data Its values.
 * @param {{snapshot?: object, schema?: object, page?: object}} [options]
 * @returns {string}
 */
function body(section, data, { snapshot = {}, schema = {}, page = model } = {}) {
	const html = page.renderHtml(
		{ driver: 'linux', sections: { [section.id]: data }, ...snapshot },
		{ sections: [section], ...schema },
		t
	);
	const open = `<section class="section" id="section-${section.id}"><h2>healthcheck.section.${section.id}</h2>`;
	assert.ok(html.startsWith(open), html);
	assert.ok(html.endsWith('</section>'), html);
	return html.slice(open.length, -'</section>'.length);
}

/** The button of an action, as the page script dispatches it. */
function button(action, id, label) {
	return `<button type="button" class="row-action" data-action="${action}" data-id="${id}">${label}</button>`;
}

const SETTINGS = 'healthcheck.action.open_settings';
const OPEN = 'healthcheck.action.open';

// ===============================
// ===============================
// ======= 1/ The Sections =======
// ===============================
// ===============================

test("the page shows the driver's sections in the schema's order, some collapsed", () => {
	const schema = {
		sections: [
			{ id: 'b', kind: 'summary' },
			{ id: 'mac', platforms: ['macos'] },
			{ id: 'a', kind: 'items', collapsed: true, columns: ['x'] },
			{ id: 'c', fields: [{ id: 'f' }] }
		]
	};
	assert.equal(
		model.renderHtml({ driver: 'linux', sections: { c: { f: 1 } } }, schema, t),
		'<section class="section" id="section-b"><h2>healthcheck.section.b</h2>' +
			'<p class="ok">healthcheck.problem.none</p></section>' +
			'<details class="section" id="section-a"><summary><h2>healthcheck.section.a</h2></summary>' +
			'<p class="empty">healthcheck.value.none</p></details>' +
			'<section class="section" id="section-c"><h2>healthcheck.section.c</h2>' +
			'<table class="fields"><tr><th scope="row">healthcheck.field.f</th>' +
			'<td class="value">1</td></tr></table></section>'
	);
});

test('labels and values reach the page as text, never as markup', () => {
	const html = model.renderHtml(
		{ driver: 'linux', sections: { s: { f: '<i>&' }, l: { log: ['<b>'] } } },
		{
			sections: [
				{ id: 's', fields: [{ id: 'f' }] },
				{ id: 'l', fields: [{ id: 'log', type: 'log' }] }
			]
		},
		(key) => `<${key}>`
	);
	assert.match(html, /<h2>&lt;healthcheck\.section\.s&gt;<\/h2>/);
	assert.match(html, /<th scope="row">&lt;healthcheck\.field\.f&gt;<\/th>/);
	assert.match(html, /<td class="value">&lt;i&gt;&amp;<\/td>/);
	assert.match(html, /<h3>&lt;healthcheck\.field\.log&gt;<\/h3><pre>&lt;b&gt;<\/pre>/);
});

// ==============================
// ==============================
// ======= 2/ The Summary =======
// ==============================
// ==============================

const SUMMARY = { id: 'summary', kind: 'summary' };

test('each problem of the summary carries the button that fixes it', () => {
	const schema = { permissions: { linux: { input: { settings: 'url' } } } };
	const snapshot = {
		sections: {
			input: { paused: true },
			permissions: { items: [{ id: 'input', state: 'missing' }] },
			issues: { err_count: 2 }
		}
	};
	assert.equal(
		body(SUMMARY, {}, { snapshot, schema }),
		'<ul class="problems"><li class="fail">healthcheck.problem.paused</li>' +
			'<li class="fail">healthcheck.problem.permission(healthcheck.permission.input) ' +
			button('open_settings', 'input', SETTINGS) +
			'</li><li class="fail">healthcheck.problem.errors(2) ' +
			button('open_path', 'errors_today', OPEN) +
			'</li></ul>'
	);
});

test('a problem names a probe without a label by its id', () => {
	const schema = { probes: { disk: {} } };
	const snapshot = { probes: { disk: { state: 'error' } } };
	assert.equal(
		body(SUMMARY, {}, { snapshot, schema }),
		'<ul class="problems"><li class="fail">healthcheck.problem.diagnostic_check(disk)</li></ul>'
	);
});

test('the summary says what the checks cover, with and without a problem', () => {
	const schema = { diagnostic_checks: { items: [] } };
	const scope = '<p class="muted">healthcheck.summary.scope</p>';
	assert.equal(
		body(SUMMARY, {}, { schema }),
		`<p class="muted">healthcheck.summary.quick</p>${scope}`
	);
	assert.equal(
		body(SUMMARY, {}, { schema, snapshot: { extensive: true } }),
		`<p class="ok">healthcheck.summary.observed</p>${scope}`
	);
	assert.equal(
		body(SUMMARY, {}, { schema, snapshot: { sections: { input: { paused: true } } } }),
		`<ul class="problems"><li class="fail">healthcheck.problem.paused</li></ul>${scope}`
	);
});

// =============================
// =============================
// ======= 3/ The Fields =======
// =============================
// =============================

/** One row of the fields table. */
function row(id, state, cell) {
	return `<tr><th scope="row">healthcheck.field.${id}</th><td class="${state}">${cell}</td></tr>`;
}

test('short values come first in a table, then a block for each log', () => {
	const section = {
		id: 's',
		fields: [
			{ id: 'log', type: 'log' },
			{ id: 'home', type: 'path' },
			{ id: 'nowhere', type: 'path' },
			{ id: 'stale', type: 'path', probe: 'disk' },
			{ id: 'quiet', type: 'log' },
			{ id: 'name', type: 'text' }
		]
	};
	const data = { log: ['one', 'two'], home: '/h', stale: '/s', quiet: [], name: 'n' };
	assert.equal(
		body(section, data, { snapshot: { probes: { disk: { state: 'error' } } } }),
		'<table class="fields">' +
			row('home', 'value', `/h ${button('open_path', 'home', OPEN)}`) +
			row('nowhere', 'muted', 'healthcheck.value.unknown') +
			row('stale', 'fail', '/s') +
			row('name', 'value', 'n') +
			'</table><h3>healthcheck.field.log</h3><pre>one\ntwo</pre>'
	);
});

test('a section with only a log has no table, and an empty one nothing', () => {
	const section = { id: 's', fields: [{ id: 'log', type: 'log', probe: 'reader' }] };
	const block = (text) => `<h3>healthcheck.field.log</h3><pre>${text}</pre>`;
	assert.equal(body(section, { log: ['x'] }), block('x'));
	assert.equal(
		body(section, {}, { snapshot: { probes: { reader: { state: 'error', detail: 'd' } } } }),
		block('healthcheck.probe.error(d)')
	);
	assert.equal(body(section, {}, { snapshot: { probes: { reader: { state: 'ok' } } } }), '');
});

test('a section that is text or missing has no value to show', () => {
	const section = { id: 's', fields: [{ id: 'length' }] };
	const unknown = `<table class="fields">${row('length', 'muted', 'healthcheck.value.unknown')}</table>`;
	assert.equal(body(section, 'abc'), unknown);
	assert.equal(body(section, null), unknown);
	assert.equal(body(section, undefined), unknown);
});

test('an opt-in field shows only with details', () => {
	const section = { id: 's', fields: [{ id: 'apps', opt_in: true }, { id: 'count' }] };
	const data = { apps: 'Editor', count: 1 };
	const count = row('count', 'value', '1');
	assert.equal(body(section, data), `<table class="fields">${count}</table>`);
	assert.equal(
		body(section, data, { snapshot: { detailed: true } }),
		`<table class="fields">${row('apps', 'value', 'Editor')}${count}</table>`
	);
});

test('an opt-in value does not reach the summary without details', () => {
	const schema = {
		sections: [SUMMARY, { id: 'issues', fields: [{ id: 'err_count', opt_in: true }] }]
	};
	const snapshot = { driver: 'linux', sections: { issues: { err_count: 1 } } };
	assert.doesNotMatch(model.renderHtml(snapshot, schema, t), /problem\.errors/);
	assert.match(
		model.renderHtml({ ...snapshot, detailed: true }, schema, t),
		/problem\.errors\(1\)/
	);
});

// ============================
// ============================
// ======= 4/ The Items =======
// ============================
// ============================

/** The items table of the given columns and rows, each row a state and its cells. */
function table(id, columns, rows) {
	const head = columns
		.map((column) => `<th scope="col">healthcheck.column.${id}.${column}</th>`)
		.join('');
	const lines = rows
		.map(
			([state, ...cells]) =>
				`<tr class="${state}">${cells.map((cell) => `<td>${cell}</td>`).join('')}</tr>`
		)
		.join('');
	return `<table class="items"><thead><tr>${head}</tr></thead><tbody>${lines}</tbody></table>`;
}

const EVERY_COLUMN = ['id', 'enabled', 'state', 'type', 'bus', 'kind', 'reason'];
const RAW = Object.fromEntries(EVERY_COLUMN.map((column) => [column, `raw-${column}`]));
// The columns each section translates; every other cell shows the raw value.
const TRANSLATED = {
	other: {},
	features: { enabled: 'healthcheck.value.off' },
	permissions: { id: 'healthcheck.permission.raw-id', state: 'healthcheck.state.raw-state' },
	configuration_files: {
		id: 'healthcheck.config_file.raw-id',
		state: 'healthcheck.config_state.raw-state'
	},
	configuration: { type: 'healthcheck.setting_type.raw-type' },
	peripherals: { bus: 'healthcheck.bus.raw-bus', kind: 'healthcheck.device.raw-kind' },
	unavailable: { reason: '[raw-reason]' }
};
const ROW_STATE = { features: 'muted', permissions: 'muted', configuration_files: 'fail' };

for (const [id, translated] of Object.entries(TRANSLATED))
	test(`the ${id} section translates its own columns only`, () => {
		const cells = EVERY_COLUMN.map((column) => translated[column] || RAW[column]);
		const section = { id, kind: 'items', columns: EVERY_COLUMN };
		// A bare value looked up as a key is marked, so it differs from a raw one
		const mark = (key, ...args) => (key.startsWith('raw-') ? `[${key}]` : t(key, ...args));
		const html = model.renderHtml(
			{ driver: 'linux', sections: { [id]: { items: [RAW] } } },
			{ sections: [section] },
			mark
		);
		assert.ok(html.includes(table(id, EVERY_COLUMN, [[ROW_STATE[id] || 'value', ...cells]])), html);
	});

test('a missing cell is empty, a zero is not', () => {
	const section = { id: 'other', kind: 'items', columns: ['a', 'b', 'c', 'd'] };
	assert.equal(
		body(section, { items: [{ a: null, b: '', d: 0 }] }),
		table('other', section.columns, [['value', '', '', '', '0']])
	);
});

test('a feature shows its label and whether it is on', () => {
	const section = { id: 'features', kind: 'items', columns: ['id', 'enabled'] };
	const items = [
		{ id: 'a', enabled: true },
		{ id: 'b', enabled: 1 },
		{ id: 'c', enabled: 0 },
		{ id: 'd' }
	];
	assert.equal(
		body(section, { items }, { schema: { feature_labels: { a: 'aa.label' } } }),
		table('features', section.columns, [
			['ok', 'aa.label', 'healthcheck.value.on'],
			['ok', 'b', 'healthcheck.value.on'],
			['muted', 'c', 'healthcheck.value.off'],
			['muted', 'd', '']
		])
	);
});

test('a configuration file is fine, absent or broken', () => {
	const section = { id: 'configuration_files', kind: 'items', columns: ['id'] };
	const items = ['ok', 'missing', 'invalid'].map((state) => ({ id: state, state }));
	assert.equal(
		body(section, { items }),
		table(
			'configuration_files',
			['id'],
			[
				['ok', 'healthcheck.config_file.ok'],
				['muted', 'healthcheck.config_file.missing'],
				['fail', 'healthcheck.config_file.invalid']
			]
		)
	);
});

const PERMISSIONS = {
	id: 'permissions',
	kind: 'items',
	columns: ['id', 'state']
};
const PERMISSION_ROWS = [
	['both', 'missing', 'fail', true, true],
	['both', 'unavailable', 'fail', true, false],
	['both', 'granted', 'ok', false, false],
	['both', 'not_used', 'muted', false, false],
	['both', 'unknown', 'muted', true, false],
	['settings', 'missing', 'fail', true, false],
	['fix', 'missing', 'fail', false, true],
	['undeclared', 'missing', 'fail', false, false]
];

/** The rows of the permissions table, with the help the declared ones offer. */
function permissionRows(helped) {
	return PERMISSION_ROWS.map(([id, state, css, settings, fix]) => [
		css,
		`healthcheck.permission.${id}`,
		`healthcheck.state.${state}` +
			(helped && settings ? ` ${button('open_settings', id, SETTINGS)}` : '') +
			(helped && fix ? `<p class="fix">healthcheck.permission_fix.${id}</p>` : '')
	]);
}

test('the last cell of a permission offers its settings and how to fix it', () => {
	const items = PERMISSION_ROWS.map(([id, state]) => ({ id, state }));
	const linux = {
		both: { settings: 'url', fix: true },
		settings: { settings: 'url' },
		fix: { fix: true }
	};
	const page = (schema) => body(PERMISSIONS, { items }, { schema });
	const helped = table('permissions', PERMISSIONS.columns, permissionRows(true));
	const bare = table('permissions', PERMISSIONS.columns, permissionRows(false));
	assert.equal(page({ permissions: { linux } }), helped);
	assert.equal(page({ permissions: { macos: linux } }), bare);
	assert.equal(page({}), bare);
});

test('only the permissions section offers settings', () => {
	const section = { id: 'other', kind: 'items', columns: ['id'] };
	const schema = { permissions: { linux: { input: { settings: 'url', fix: true } } } };
	assert.equal(
		body(section, { items: [{ id: 'input', state: 'missing' }] }, { schema }),
		table('other', ['id'], [['value', 'input']])
	);
});

test('an opt-in column shows only with details', () => {
	const section = {
		id: 'devices',
		kind: 'items',
		columns: ['name', 'serial', 'bus'],
		opt_in_columns: ['name', 'serial']
	};
	const data = { items: [{ name: 'n', serial: 's', bus: 'usb' }] };
	assert.equal(body(section, data), table('devices', ['bus'], [['value', 'usb']]));
	assert.equal(
		body(section, data, { snapshot: { detailed: true } }),
		table('devices', section.columns, [['value', 'n', 's', 'usb']])
	);
});

test('an items section says when its probe has not given the whole list', () => {
	const section = { id: 'devices', kind: 'items', columns: ['id'], probe: { linux: 'scan' } };
	const some = { items: [{ id: 'a' }] };
	const list = table('devices', ['id'], [['value', 'a']]);
	const none = '<p class="empty">healthcheck.value.none</p>';
	const pending = '<p class="pending">healthcheck.probe.pending</p>';
	const page = (data, probes) => body(section, data, { snapshot: { probes } });
	assert.equal(page(some, { scan: { state: 'ok' } }), list);
	assert.equal(
		page(some, { scan: { state: 'timeout', ms: 5 } }),
		`${list}<p class="fail">healthcheck.probe.timeout(5)</p>`
	);
	assert.equal(page(some, {}), list + pending);
	assert.equal(page(some, undefined), list + pending);
	assert.equal(page({}, { scan: { state: 'ok' } }), none);
	assert.equal(page({ items: 'x' }, undefined), pending);
	const unprobed = { ...section, probe: { macos: 'scan' } };
	assert.equal(body(unprobed, some), list);
});

// ================================
// ================================
// ======= 5/ Feature Order =======
// ================================
// ================================

/** The ids of the features in the order the page lists them. */
function order(labels, { page = model, id = 'features' } = {}) {
	const items = Object.keys(labels).map((key) => ({ id: key }));
	const given = JSON.stringify(items);
	const section = { id, kind: 'items', columns: ['id'] };
	const schema = { sections: [section], feature_labels: labels };
	const html = page.renderHtml({ driver: 'linux', sections: { [id]: { items } } }, schema, (key) =>
		key.startsWith('=') ? key.slice(1) : key
	);
	assert.equal(JSON.stringify(items), given, "the host's list keeps its order");
	return [...html.matchAll(/<td>([^<]*)<\/td>/g)].map((match) => match[1]);
}

test('features follow the alphabet of their labels, whatever decorates them', () => {
	assert.deepEqual(order({ x: '=⚡ Beta', y: '=Alpha', z: '=Gamma' }), [
		'Alpha',
		'⚡ Beta',
		'Gamma'
	]);
});

test('only a leading decoration is ignored', () => {
	assert.deepEqual(order({ x: '=ab', y: '=a zz' }), ['a zz', 'ab']);
	assert.deepEqual(order({ x: '=2 a', y: '=1 b' }), ['1 b', '2 a']);
	assert.deepEqual(order({ x: '=beta', y: '=azur' }), ['azur', 'beta']);
});

test('labels that differ by case only follow their ids', () => {
	assert.deepEqual(order({ b: '=zoom', a: '=Zoom', c: '=ZOOM' }), ['Zoom', 'zoom', 'ZOOM']);
});

test("the order is the one of the reader's language", () => {
	const labels = { x: '=ö', y: '=z' };
	assert.deepEqual(order(labels, { page: loadModel({ _i18n_locale: 'sv' }) }), ['z', 'ö']);
	assert.deepEqual(order(labels, { page: loadModel({ _i18n_locale: 'de' }) }), ['ö', 'z']);
});

test('the items of another section keep the order of the host', () => {
	assert.deepEqual(order({ b: '=1', a: '=2' }, { id: 'other' }), ['b', 'a']);
});
