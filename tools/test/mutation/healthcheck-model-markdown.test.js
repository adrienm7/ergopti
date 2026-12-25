// tools/test/mutation/healthcheck-model-markdown.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Markdown Behaviour Tests
 * DESCRIPTION:
 * The complete Markdown report: its identity table, each kind of section
 * compared line by line, the fences that outgrow their content, the escaping of
 * table cells, and the JSON block that closes the report.
 * ==============================================================================
 */

import { createRequire } from 'node:module';
import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, t } from './lib/healthcheck-scripts.js';

const require = createRequire(import.meta.url);
const APP = require('../../lib/product/products.cjs').manifest.products.app.current.file_stem;

const model = loadModel();

/** The lines of the identity table that opens a report. */
function identity({ version, commit, os, driver, generated, schema, details }) {
	return [
		`# ${APP} — menu.debug.healthcheck`,
		'',
		'| | |',
		'| --- | --- |',
		`| healthcheck.export.version | ${version} |`,
		`| healthcheck.export.commit | ${commit} |`,
		`| healthcheck.export.system | ${os} |`,
		`| healthcheck.export.driver | ${driver} |`,
		`| healthcheck.export.generated | ${generated} |`,
		`| healthcheck.export.schema | ${schema} |`,
		`| healthcheck.export.details | healthcheck.value.${details} |`,
		''
	];
}

/** The lines of the JSON block that closes a report. */
function jsonBlock(shown, fence = '```') {
	return [
		'<details><summary>healthcheck.export.json</summary>',
		'',
		`${fence}json`,
		JSON.stringify(shown, null, 2),
		fence,
		'',
		'</details>',
		''
	];
}

/**
 * The lines a report writes for its sections, between identity and JSON.
 * @param {object[]} sections Schema sections.
 * @param {object} snapshot Snapshot, on Linux and with details unless it says so.
 * @param {object} [schema] Other parts of the schema.
 * @returns {string[]}
 */
function sectionLines(sections, snapshot, schema = {}) {
	const full = { driver: 'linux', detailed: true, ...snapshot };
	const lines = model.formatMarkdown(full, { sections, ...schema }, t).split('\n');
	const end = lines.indexOf('<details><summary>healthcheck.export.json</summary>');
	assert.ok(end > 0, 'the report ends with its JSON block');
	return lines.slice(identity({}).length, end);
}

// =============================
// =============================
// ======= 1/ The Report =======
// =============================
// =============================

test('a report opens with its identity and closes with the snapshot', () => {
	const snapshot = {
		schema_version: 2,
		driver: 'linux',
		detailed: true,
		generated_at: '2026-11-24T10:20:30Z',
		sections: { versions: { ergopti_version: '1.2', commit: 'abc' }, system: { os: 'Ubuntu' } }
	};
	assert.equal(
		model.formatMarkdown(snapshot, { sections: [] }, t),
		[
			...identity({
				version: '1.2',
				commit: 'abc',
				os: 'Ubuntu',
				driver: 'linux',
				generated: '2026-11-24T10:20:30Z',
				schema: 2,
				details: 'yes'
			}),
			...jsonBlock(snapshot)
		].join('\n')
	);
});

test('a report without details leaves the opt-in values out, JSON included', () => {
	const sections = [{ id: 's', fields: [{ id: 'apps', opt_in: true }, { id: 'count' }] }];
	const snapshot = { driver: 'linux', sections: { s: { apps: 'Editor', count: 1 } } };
	assert.equal(
		model.formatMarkdown(snapshot, { sections }, t),
		[
			...identity({
				version: 'unknown',
				commit: '',
				os: 'unknown',
				driver: 'linux',
				generated: '',
				schema: '',
				details: 'no'
			}),
			'## healthcheck.section.s',
			'',
			'| | |',
			'| --- | --- |',
			'| healthcheck.field.count | 1 |',
			'',
			...jsonBlock({ driver: 'linux', sections: { s: { count: 1 } }, detailed: false })
		].join('\n')
	);
});

test('a collapsed section folds under its title', () => {
	const sections = [
		{ id: 'a', collapsed: true, fields: [{ id: 'f' }] },
		{ id: 'mac', platforms: ['macos'] },
		{ id: 'b' }
	];
	assert.deepEqual(sectionLines(sections, { sections: { a: { f: 1 } } }), [
		'<details><summary>healthcheck.section.a</summary>',
		'',
		'| | |',
		'| --- | --- |',
		'| healthcheck.field.f | 1 |',
		'',
		'</details>',
		'',
		'## healthcheck.section.b',
		''
	]);
});

// ===============================
// ===============================
// ======= 2/ The Sections =======
// ===============================
// ===============================

const HEAD = ['## healthcheck.section.s', ''];

test('the summary lists the problems, or says there is none', () => {
	const sections = [{ id: 's', kind: 'summary' }];
	const checks = { diagnostic_checks: { items: [] } };
	const paused = { sections: { input: { paused: true }, issues: { err_count: 2 } } };
	const listed = ['- healthcheck.problem.paused', '- healthcheck.problem.errors(2)', ''];
	const scope = 'healthcheck.summary.scope';
	assert.deepEqual(sectionLines(sections, {}), [...HEAD, 'healthcheck.problem.none', '']);
	assert.deepEqual(sectionLines(sections, paused), [...HEAD, ...listed]);
	assert.deepEqual(sectionLines(sections, {}, checks), [
		...HEAD,
		scope,
		'healthcheck.summary.quick',
		''
	]);
	assert.deepEqual(sectionLines(sections, paused, checks), [...HEAD, scope, ...listed]);
});

test('an items section is a table, then what its probe still owes', () => {
	const sections = [
		{ id: 's', kind: 'items', columns: ['a', 'b'], opt_in_columns: ['a'], probe: 'scan' }
	];
	const items = [
		{ a: 'x', b: 1 },
		{ a: 'y', b: null }
	];
	const lines = (snapshot) => sectionLines(sections, { sections: { s: { items } }, ...snapshot });
	const table = [
		'| healthcheck.column.s.a | healthcheck.column.s.b |',
		'| --- | --- |',
		'| x | 1 |',
		'| y |  |',
		''
	];
	const ok = { probes: { scan: { state: 'ok' } } };
	assert.deepEqual(lines(ok), [...HEAD, ...table]);
	assert.deepEqual(lines({}), [...HEAD, ...table, 'healthcheck.probe.pending', '']);
	assert.deepEqual(lines({ ...ok, detailed: false }), [
		...HEAD,
		'| healthcheck.column.s.b |',
		'| --- |',
		'| 1 |',
		'|  |',
		''
	]);
	assert.deepEqual(lines({ ...ok, sections: {} }), [...HEAD, 'healthcheck.value.none', '']);
	assert.deepEqual(lines({ sections: {} }), [...HEAD, 'healthcheck.probe.pending', '']);
});

test('without details, a table keeps the columns nobody has to opt into', () => {
	const sections = [{ id: 's', kind: 'items', columns: ['a'] }];
	const snapshot = { detailed: false, sections: { s: { items: [{ a: 1 }] } } };
	assert.deepEqual(sectionLines(sections, snapshot), [
		...HEAD,
		'| healthcheck.column.s.a |',
		'| --- |',
		'| 1 |',
		''
	]);
});

test('a fields section is a table, then a block for each log', () => {
	const sections = [
		{
			id: 's',
			fields: [
				{ id: 'log', type: 'log' },
				{ id: 'quiet', type: 'log' },
				{ id: 'apps', opt_in: true },
				{ id: 'none' }
			]
		}
	];
	const block = [
		'<details><summary>healthcheck.field.log</summary>',
		'',
		'```text',
		'one',
		'two',
		'```',
		'',
		'</details>',
		''
	];
	assert.deepEqual(
		sectionLines(sections, { sections: { s: { log: ['one', 'two'], apps: 'Editor' } } }),
		[
			...HEAD,
			'| | |',
			'| --- | --- |',
			'| healthcheck.field.apps | Editor |',
			'| healthcheck.field.none | healthcheck.value.unknown |',
			'',
			...block
		]
	);
	const onlyLog = [{ id: 's', fields: [{ id: 'log', type: 'log' }] }];
	assert.deepEqual(sectionLines(onlyLog, { sections: { s: { log: ['one', 'two'] } } }), [
		...HEAD,
		...block
	]);
});

// ===============================
// ===============================
// ======= 3/ The Escaping =======
// ===============================
// ===============================

test('a cell stays on its line and in its column', () => {
	const sections = [{ id: 's', fields: [{ id: 'f' }] }];
	const lines = sectionLines(sections, { sections: { s: { f: 'a\\b\\c|d|e\r\nf\n\ng' } } });
	assert.equal(lines[4], '| healthcheck.field.f | a\\\\b\\\\c\\|d\\|e f g |');
});

test('a fence outgrows every run of backticks it holds', () => {
	const sections = [{ id: 's', fields: [{ id: 'log', type: 'log' }] }];
	const fences = {
		none: '```',
		'a ` b': '```',
		'a `` b': '```',
		'a ``` b': '````',
		'a ````` b ``` c': '``````'
	};
	for (const [text, fence] of Object.entries(fences)) {
		const lines = sectionLines(sections, { sections: { s: { log: [text] } } });
		assert.deepEqual(lines.slice(4, 7), [`${fence}text`, text, fence]);
	}
});

test("the JSON block's fence outgrows the snapshot too", () => {
	const snapshot = { driver: 'linux', detailed: true, note: '````' };
	const report = model.formatMarkdown(snapshot, { sections: [] }, t);
	assert.ok(report.endsWith(jsonBlock(snapshot, '`````').join('\n')), report);
});
