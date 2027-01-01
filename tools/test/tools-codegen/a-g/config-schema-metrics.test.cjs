// tools/test/tools-codegen/a-g/config-schema-metrics.test.cjs

/**
 * ==============================================================================
 * MODULE: Config Schema Metrics Codegen Behaviour
 * DESCRIPTION:
 * codegen-config-schema-metrics.cjs rewrites one definition of the config
 * schema from the feature manifest. Fixtures show the schema it produces, what
 * it keeps untouched, its --check verdict and each refusal.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SCRIPT = 'metrics/codegen-config-schema-metrics.cjs';
const MANIFEST = shared('settings', 'data', 'features', 'manifest.toml');
const RULES = shared('settings', 'data', 'value_schema', 'value_schema.json');
const SCHEMA = shared('settings', 'data', 'config_schema', 'config.schema.json');

const { buildBlock, splice } = load(SCRIPT).exports;

const ENTRIES = [
	{ id: 'enabled', type: 'boolean' },
	{ id: 'retention', type: 'number' },
	{ id: 'label', type: 'string' },
	{ id: 'apps', type: 'array' }
];

/** A hand-written schema with a stale metrics definition between two others. */
const schema = (metrics) =>
	'{\n\t"$defs": {\n' +
	'\t\t"before": { "type": "string" },\n' +
	metrics +
	'\t\t"after": {\n\t\t\t"type": "number"\n\t\t}\n' +
	'\t}\n}\n';
const STALE =
	'\t\t"metrics": {\n\t\t\t"type": "object",\n' +
	'\t\t\t"additionalProperties": true,\n' +
	'\t\t\t"properties": {\n\t\t\t\t"old": { "type": "boolean" }\n\t\t\t}\n' +
	'\t\t},\n';

test('the definition rejects undeclared keys and types each declared one', () => {
	const next = splice(schema(STALE), buildBlock(ENTRIES));
	const { $defs } = JSON.parse(next);
	assert.deepEqual($defs.metrics, {
		type: 'object',
		additionalProperties: false,
		properties: {
			enabled: { type: 'boolean' },
			retention: { type: 'number' },
			label: { type: 'string' },
			apps: { type: 'array', items: { type: 'string' } }
		}
	});
	assert.deepEqual(Object.keys($defs.metrics.properties), [
		'enabled',
		'retention',
		'label',
		'apps'
	]);
});

test('a number takes the kind and the bounds of its value rule', () => {
	const rules = {
		'metrics.retention': { type: 'integer', min: 1, max: 9 },
		'metrics.rate': { type: 'decimal', min: 0, max: 2 }
	};
	const block = buildBlock([...ENTRIES, { id: 'rate', type: 'number' }], rules);
	const { properties } = JSON.parse(splice(schema(STALE), block)).$defs.metrics;
	assert.deepEqual(properties.retention, { type: 'integer', minimum: 1, maximum: 9 });
	assert.deepEqual(properties.rate, { type: 'number', minimum: 0, maximum: 2 });
});

test('only the metrics definition is replaced; the rest keeps its layout', () => {
	const block = buildBlock([{ id: 'a', type: 'boolean' }]);
	assert.equal(
		block,
		'\t\t"metrics": {\n\t\t\t"type": "object",\n\t\t\t"additionalProperties": false,\n' +
			'\t\t\t"properties": {\n\t\t\t\t"a": { "type": "boolean" }\n\t\t\t}\n\t\t},\n'
	);
	assert.equal(splice(schema(STALE), block), schema(block));
	// Splicing again changes nothing.
	assert.equal(splice(schema(block), block), schema(block));
});

test('each unusable manifest entry is refused', () => {
	assert.throws(() => buildBlock([]), /declares no metrics entry/);
	for (const id of [undefined, '', 3])
		assert.throws(() => buildBlock([{ id, type: 'boolean' }]), /entry has no id/);
	assert.throws(() => buildBlock([ENTRIES[0], ENTRIES[0]]), /metrics\.enabled is declared twice/);
	for (const type of ['integer', 'table', undefined])
		assert.throws(
			() => buildBlock([{ id: 'x', type }]),
			new RegExp(`metrics\\.x: no schema fragment for manifest type "${type}"`)
		);
});

test('a schema without exactly one closed metrics definition is refused', () => {
	const block = buildBlock(ENTRIES);
	assert.throws(() => splice(schema(''), block), /exactly one metrics definition/);
	assert.throws(() => splice(schema(STALE + STALE), block), /exactly one metrics definition/);
	assert.throws(
		() => splice('{\n\t\t"metrics": {\n\t\t\t"type": "object",\n', block),
		/has no closing brace/
	);
});

// ==============================
// ==============================
// ======= 1/ Command Line ======
// ==============================
// ==============================

const manifest = ENTRIES.map(
	({ id, type }) => `[[features.metrics]]\nid = "${id}"\ntype = "${type}"\n`
).join('');
const CURRENT = schema(buildBlock(ENTRIES));

function run(schemaText, argv = [], main = true) {
	return load(SCRIPT, {
		main,
		argv,
		files: { [MANIFEST]: manifest, [RULES]: '{"settings":{}}', [SCHEMA]: schemaText }
	});
}

test('generate returns the committed and the regenerated text, writing nothing', () => {
	const result = run(schema(STALE), [], false);
	assert.deepEqual(result.exports.generate(), { current: schema(STALE), next: CURRENT });
	assert.equal(result.writes.size, 0);
});

test('a schema left invalid by the splice is refused', () => {
	const broken = run(`${schema(STALE)}}`, [], false);
	assert.throws(() => broken.exports.generate(), { name: 'SyntaxError' });
});

test('a stale schema is rewritten', () => {
	const result = run(schema(STALE));
	assert.deepEqual([...result.writes], [[SCHEMA, CURRENT]]);
	assert.match(result.logs[0], /^wrote .*config\.schema\.json$/);
});

test('a current schema is left alone', () => {
	const result = run(CURRENT);
	assert.equal(result.writes.size, 0);
	assert.deepEqual(result.logs, ['config.schema.json metrics already matches the manifest.']);
});

test('--check fails on a stale schema and passes on a current one, writing neither', () => {
	const stale = run(schema(STALE), ['--check']);
	assert.equal(stale.exit, 1);
	assert.equal(stale.writes.size, 0);
	assert.match(stale.errors[0], /metrics is stale: run npm run codegen:config-schema-metrics/);
	const current = run(CURRENT, ['--check']);
	assert.equal(current.exit, null);
	assert.equal(current.writes.size, 0);
	assert.deepEqual(current.logs, ['config.schema.json metrics matches the manifest.']);
});
