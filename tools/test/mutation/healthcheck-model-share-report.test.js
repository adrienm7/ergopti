// tools/test/mutation/healthcheck-model-share-report.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Shareable Report Behaviour Tests
 * DESCRIPTION:
 * The compact English report the page previews before it is shared: its frame,
 * each group compared line by line with what it says when a value is missing,
 * the units of every number, and the labels it refuses to do without.
 * ==============================================================================
 */

import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel } from './lib/healthcheck-scripts.js';

const require = createRequire(import.meta.url);
const APP = require('../../lib/product/products.cjs').manifest.products.app.current.file_stem;

const model = loadModel();

// Every English label stands for itself, but an empty key has none.
const LABELS = new Proxy({}, { get: (_, key) => key });

const NUMBER = { kind: 'number' };
const BOOLEAN = { kind: 'boolean' };
/** The rule of a closed list of texts. */
const oneOf = (...values) => ({ kind: 'enum', values });
/** The rule of an object with these fields. */
const object = (fields) => ({ kind: 'object', fields });
/** The rule of a section that holds a list of such objects. */
const items = (fields) => object({ items: { kind: 'array', item: object(fields) } });

const PROBE = object({
	state: oneOf('ok', 'error', 'timeout'),
	detail: { ...oneOf('refused'), default: null },
	cleanup: oneOf('settled', 'pending'),
	native_status: NUMBER,
	ms: NUMBER
});
const PAGE_CHECK = object({
	state: oneOf('ok', 'not_run'),
	reason: oneOf('not_embedded'),
	ms: NUMBER
});
const FIELDS = {
	driver: oneOf('windows', 'macos', 'linux'),
	generated_at: { kind: 'utc' },
	schema_version: NUMBER,
	detailed: BOOLEAN,
	extensive: BOOLEAN,
	day_log_attachment: object({ included: BOOLEAN, bytes: NUMBER, lines: NUMBER }),
	probes: object({ zeta: PROBE, alpha: PROBE, configuration: PROBE }),
	retired_probes: { kind: 'array', item: object({}) },
	page_check_observations: object({
		results: object({ redaction: PAGE_CHECK, fields: PAGE_CHECK })
	}),
	sections: object({
		issues: object({ warn_count: NUMBER, err_count: NUMBER }),
		developer: object({ detailed_log: BOOLEAN }),
		permissions: items({ id: oneOf('input', 'screen'), state: oneOf('granted', 'missing') }),
		configuration_files: items({ id: oneOf('config', 'layers'), state: oneOf('ok', 'invalid') }),
		configuration: object({ items: { kind: 'array', item: { kind: 'setting_row' } } }),
		system: object({
			on: BOOLEAN,
			flag: NUMBER,
			off: NUMBER,
			name: oneOf('Ubuntu'),
			none: { ...oneOf('x'), default: null },
			list: { kind: 'array', item: BOOLEAN },
			memory: NUMBER,
			load: NUMBER,
			uptime: NUMBER,
			delay: NUMBER,
			count: NUMBER,
			engine: oneOf('kanata')
		}),
		text: { kind: 'version' }
	})
};
const SYSTEM_TYPES = {
	on: undefined,
	flag: 'bool',
	off: 'bool',
	name: 'text',
	none: 'text',
	list: 'list',
	memory: 'bytes',
	load: 'percent',
	uptime: 'seconds',
	delay: 'ms',
	count: 'count'
};

/** A schema whose report has the given groups. */
function schemaFor(order, fields = FIELDS) {
	return {
		sections: [
			{ id: 'issues', fields: [{ id: 'err_count' }, { id: 'warn_count' }] },
			{
				id: 'system',
				fields: [
					...Object.entries(SYSTEM_TYPES).map(([id, type]) => ({ id, type })),
					{ id: 'engine', platforms: ['macos'] }
				]
			},
			{ id: 'text', fields: [{ id: 'length' }] },
			{ id: 'bare' }
		],
		export_strings: LABELS,
		share_policy: {
			version: 1,
			notice_key: 'the.notice',
			report_order: order,
			projection: object(fields)
		},
		recent_error_facts: {
			owner_prefix: 'lease ',
			failure_marker: ' failed: ',
			rules: [
				{ code: 'exit', message_prefix: 'exit ', prefix: 'exit ', field: 'exit_code' },
				{ code: 'down', message_prefix: 'down', literal: 'down' }
			]
		}
	};
}

/** The page's own translator, which an English report never asks. */
function pageTranslator() {
	throw new Error("the report used the page's language");
}

const FRAME = `# ${APP} diagnostics\n\nthe.notice\n\n`;

/**
 * The readable part of a report, between its notice and its JSON.
 * @param {string|string[]} order Groups of the report.
 * @param {object} snapshot Snapshot, on Linux unless it says so.
 * @param {object} [fields] Projected fields, when not the common ones.
 * @returns {string[]} Its lines.
 */
function readable(order, snapshot, fields = FIELDS) {
	const full = { driver: 'linux', ...snapshot };
	const report = model.formatShareable(full, schemaFor([order].flat(), fields), pageTranslator);
	const end = report.indexOf('\n```json\n');
	assert.ok(report.startsWith(FRAME) && end >= FRAME.length, report);
	return report.slice(FRAME.length, end).split('\n');
}

// ============================
// ============================
// ======= 1/ The Frame =======
// ============================
// ============================

test('the report is a title, a notice, its groups in order, then the shared data', () => {
	const snapshot = {
		driver: 'linux',
		secret: '/home/x',
		sections: { permissions: { items: [{ id: 'input', state: 'granted' }] } }
	};
	assert.equal(
		model.formatShareable(snapshot, schemaFor(['report', 'permissions']), pageTranslator),
		`${FRAME}## healthcheck.export.report\nhealthcheck.export.driver: Linux\n\n` +
			'## healthcheck.section.permissions\nhealthcheck.permission.input: granted\n' +
			'\n```json\n' +
			'{"driver":"linux","sections":{"permissions":{"items":[{"id":"input","state":"granted"}]}}}' +
			'\n```\n'
	);
});

test('an English label that is missing or empty is an error that names it', () => {
	const refusal = { message: 'English export label unavailable: the.notice' };
	const schema = schemaFor([]);
	for (const labels of [undefined, {}, { 'the.notice': '' }, { 'the.notice': 3 }])
		assert.throws(
			() => model.formatShareable({ driver: 'linux' }, { ...schema, export_strings: labels }),
			refusal
		);
});

test('a group the schema does not know is an error that names it', () => {
	assert.throws(() => readable('nowhere', {}), {
		message: 'report_order names an unknown section: nowhere'
	});
});

// =============================
// =============================
// ======= 2/ The Fields =======
// =============================
// =============================

test('a section shows each value with its unit, and no value it does not have', () => {
	const system = {
		on: true,
		flag: 1,
		off: 0,
		name: 'Ubuntu',
		none: 'unlisted',
		list: [true],
		memory: 1572864,
		load: 12.5,
		uptime: 3.256,
		delay: 100.004,
		count: 7,
		engine: 'kanata'
	};
	const label = 'healthcheck.field.';
	assert.deepEqual(readable('system', { sections: { system } }), [
		'## healthcheck.section.system',
		`${label}on: healthcheck.value.yes`,
		`${label}flag: healthcheck.value.yes`,
		`${label}off: healthcheck.value.no`,
		`${label}name: Ubuntu`,
		`${label}memory: 2 MB`,
		`${label}load: 12.5 %`,
		`${label}uptime: 3.26 s`,
		`${label}delay: 100 ms`,
		`${label}count: 7`,
		''
	]);
});

test('numbers are rounded to two decimals without a trailing zero', () => {
	const shown = (count) => readable('system', { sections: { system: { count } } })[1];
	const label = 'healthcheck.field.count: ';
	assert.equal(shown(10.5), `${label}10.5`);
	assert.equal(shown(-1.25), `${label}-1.25`);
	assert.equal(shown(1000), `${label}1000`);
	assert.equal(shown(0.001), `${label}0`);
	const memory = readable('system', { sections: { system: { memory: 1468006 } } })[1];
	assert.equal(memory, 'healthcheck.field.memory: 1 MB');
});

test('a section without a value to show leaves no title', () => {
	assert.deepEqual(readable(['system', 'text', 'bare'], {}), ['']);
	assert.deepEqual(readable('system', { sections: { system: {} } }), ['']);
	assert.deepEqual(readable('text', { sections: { text: '1.2' } }), ['']);
	const bare = object({ bare: object({ x: NUMBER }) });
	assert.deepEqual(readable('bare', { sections: { bare: { x: 1 } } }, { sections: bare }), ['']);
});

// =============================
// =============================
// ======= 3/ The Issues =======
// =============================
// =============================

const ISSUES_TITLE = '## healthcheck.section.issues';
const READ = 'healthcheck.export.recent_errors_read: ';
const RECOGNISED = 'healthcheck.export.recognised_error: ';
const UNRECOGNISED = 'healthcheck.export.recent_errors_unrecognised: ';

test('the issues give the counts, the recognised errors and how many are not', () => {
	const issues = {
		warn_count: 4,
		err_count: 3,
		recent: ['exit 7', 'private', 'down'],
		recent_source: 'ring'
	};
	assert.deepEqual(readable('issues', { sections: { issues } }), [
		ISSUES_TITLE,
		'healthcheck.field.err_count: 3',
		'healthcheck.field.warn_count: 4',
		`${READ}3 (healthcheck.recent_source.ring)`,
		`${RECOGNISED}exit (exit_code=7)`,
		`${RECOGNISED}down`,
		`${UNRECOGNISED}1`,
		''
	]);
});

test('errors that are all recognised leave nothing unrecognised', () => {
	const issues = { recent: ['down'], recent_source: 'errors_file' };
	assert.deepEqual(readable('issues', { sections: { issues } }), [
		ISSUES_TITLE,
		`${READ}1 (healthcheck.recent_source.errors_file)`,
		`${RECOGNISED}down`,
		''
	]);
});

test('an unread log is unknown, not empty', () => {
	assert.deepEqual(readable('issues', { sections: { issues: {} } }), [
		ISSUES_TITLE,
		`${READ}healthcheck.value.unknown`,
		''
	]);
});

test('a report without detailed logs says how to get them', () => {
	const shown = (developer) => readable('issues', { sections: { developer } });
	assert.deepEqual(shown({ detailed_log: false }), [
		ISSUES_TITLE,
		'healthcheck.export.detailed_log_off',
		''
	]);
	assert.deepEqual(shown({ detailed_log: true }), ['']);
	assert.deepEqual(shown({}), ['']);
	assert.deepEqual(readable('issues', {}), ['']);
});

// =============================
// =============================
// ======= 4/ The Checks =======
// =============================
// =============================

test('the checks are listed by name with their facts, then the page checks', () => {
	const snapshot = {
		probes: {
			zeta: { state: 'ok', cleanup: 'settled', ms: 1.256, detail: 'unlisted' },
			alpha: { ms: 3, native_status: -2, cleanup: 'pending', detail: 'refused', state: 'error' }
		},
		page_check_observations: {
			results: {
				redaction: { state: 'not_run', reason: 'not_embedded' },
				fields: { state: 'ok', ms: 2 }
			}
		},
		retired_probes: [{}, {}]
	};
	assert.deepEqual(readable('checks', snapshot), [
		'## healthcheck.export.checks',
		'```',
		'alpha: error (detail=refused, cleanup=pending, native_status=-2, ms=3)',
		'zeta: ok (ms=1.26)',
		'page.fields: ok (ms=2)',
		'page.redaction: not_run (reason=not_embedded)',
		'retired_runs: 2',
		'```',
		''
	]);
});

test('checks that did not run leave no group', () => {
	assert.deepEqual(readable('checks', {}), ['']);
	assert.deepEqual(readable('checks', { retired_probes: [], page_check_observations: {} }), ['']);
});

// ============================
// ============================
// ======= 5/ The Lists =======
// ============================
// ============================

test('permissions and configuration files are listed with their state', () => {
	const sections = {
		permissions: {
			items: [
				{ id: 'screen', state: 'missing' },
				{ id: 'input', state: 'granted' }
			]
		},
		configuration_files: {
			items: [
				{ id: 'layers', state: 'invalid' },
				{ id: 'config', state: 'ok' }
			]
		}
	};
	assert.deepEqual(readable(['permissions', 'configuration_files'], { sections }), [
		'## healthcheck.section.permissions',
		'healthcheck.permission.screen: missing',
		'healthcheck.permission.input: granted',
		'',
		'## healthcheck.section.configuration_files',
		'healthcheck.config_file.layers: healthcheck.config_state.invalid',
		'healthcheck.config_file.config: healthcheck.config_state.ok',
		''
	]);
	for (const empty of [{}, { permissions: {}, configuration_files: {} }])
		assert.deepEqual(readable(['permissions', 'configuration_files'], { sections: empty }), ['']);
	assert.deepEqual(readable(['permissions', 'configuration_files'], {}), ['']);
});

const SETTINGS_TITLE = '## healthcheck.export.changed_settings';

test('the changed settings show a value, or the size of a text or a list', () => {
	const configuration = {
		items: [
			{ setting: 'a.b', type: 'boolean', value: 'true' },
			{ setting: 'c', type: 'text', value: '12' },
			{ setting: 'd', type: 'list', value: '3' }
		]
	};
	const expected = [
		SETTINGS_TITLE,
		'```',
		'a.b = true',
		'c = 12 healthcheck.export.characters',
		'd = 3 healthcheck.export.items',
		'```',
		''
	];
	const sections = { configuration };
	assert.deepEqual(readable('configuration', { sections }), expected);
	const probes = { configuration: { state: 'ok' } };
	assert.deepEqual(readable('configuration', { sections, probes }), expected);
});

test('no changed setting is told apart from settings nobody read', () => {
	const none = [SETTINGS_TITLE, 'healthcheck.value.none', ''];
	assert.deepEqual(readable('configuration', {}), none);
	assert.deepEqual(readable('configuration', { probes: {}, sections: {} }), none);
	assert.deepEqual(readable('configuration', { sections: { configuration: {} } }), none);
	const items = [{ setting: 'a', type: 'text', value: '1' }];
	assert.deepEqual(
		readable('configuration', {
			probes: { configuration: { state: 'timeout' } },
			sections: { configuration: { items } }
		}),
		[SETTINGS_TITLE, 'healthcheck.value.unknown', '']
	);
});

// ===============================
// ===============================
// ======= 6/ The Identity =======
// ===============================
// ===============================

const REPORT_TITLE = '## healthcheck.export.report';

test('the report group says what the report is and what it holds', () => {
	const snapshot = {
		driver: 'macos',
		generated_at: '2026-11-24T10:20:30Z',
		schema_version: 2,
		detailed: true,
		extensive: false,
		day_log_attachment: { included: true, lines: 20, bytes: 1000 }
	};
	assert.deepEqual(readable('report', snapshot), [
		REPORT_TITLE,
		'healthcheck.export.driver: macOS',
		'healthcheck.export.generated: 2026-11-24T10:20:30Z',
		'healthcheck.export.schema: 2',
		'healthcheck.export.details: healthcheck.value.yes',
		'healthcheck.export.extensive: healthcheck.value.no',
		'healthcheck.export.day_log: healthcheck.value.yes (bytes=1000, lines=20)',
		''
	]);
});

test('the report group leaves out what the snapshot does not say', () => {
	const only = (name) => [REPORT_TITLE, `healthcheck.export.driver: ${name}`, ''];
	assert.deepEqual(readable('report', { driver: 'windows' }), only('Windows'));
	assert.deepEqual(readable('report', { day_log_attachment: { bytes: 3 } }), only('Linux'));
	const uncounted = readable('report', { day_log_attachment: { included: false } });
	assert.equal(uncounted[2], 'healthcheck.export.day_log: healthcheck.value.no');
});

test('a flag a policy shares as 1 or 0 still reads as yes or no', () => {
	const fields = {
		...FIELDS,
		detailed: NUMBER,
		extensive: NUMBER,
		day_log_attachment: object({ included: NUMBER })
	};
	const flags = { detailed: 1, extensive: 0, day_log_attachment: { included: 1 } };
	assert.deepEqual(readable('report', flags, fields).slice(2), [
		'healthcheck.export.details: healthcheck.value.yes',
		'healthcheck.export.extensive: healthcheck.value.no',
		'healthcheck.export.day_log: healthcheck.value.yes',
		''
	]);
});
