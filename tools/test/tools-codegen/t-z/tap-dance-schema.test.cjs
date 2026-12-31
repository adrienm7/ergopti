// tools/test/tools-codegen/t-z/tap-dance-schema.test.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Dance Schema Codegen Behaviour
 * DESCRIPTION:
 * The tap-dance properties spliced into the tap-hold schema: one string property
 * per count the shared spec allows, the hand-written rest untouched, and the
 * refusal of a schema that lost its boundaries. A copy of the generator runs in
 * a temporary tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-tap-dance-schema.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const SPEC = `${SHARED}/tap_hold/data/shared_file.toml`;
const SCHEMA = `${SHARED}/settings/data/config_schema/tap_hold.schema.json`;
const tree = makeTree([SCRIPT]);
test.after(() => tree.remove());

const spec = (max) =>
	`[tap_dance]\nmax_tap_count = ${max}\ntap_field = "tap_{n}_action"\nhold_field = "hold_{n}"\n`;

const T = '\t\t\t\t';
const block = (name) => `${T}"${name}": {\n${T}\t"type": "string"\n${T}},\n`;
const schema = (stale) =>
	`{\n\t"a": {\n\t\t"b": {\n\t\t\t"c": {\n${block('before')}${block('hold_layer')}` +
	`${stale}${T}"hold_modifier": {\n${T}\t"type": "string"\n${T}}\n\t\t\t}\n\t\t}\n\t}\n}\n`;

tree.write(SPEC, spec(3));
tree.write(SCHEMA, schema(''));
const { generate } = tree.require(SCRIPT);

test('the block holds every tap then every hold field the count allows', () => {
	tree.write(SPEC, spec(3));
	tree.write(SCHEMA, schema(block('tap_9_action')));
	const { current, next } = generate();
	assert.equal(current, schema(block('tap_9_action')));
	const properties = JSON.parse(next).a.b.c;
	assert.deepEqual(Object.keys(properties), [
		'before',
		'hold_layer',
		'tap_2_action',
		'tap_3_action',
		'hold_1',
		'hold_2',
		'hold_modifier'
	]);
	for (const name of ['tap_2_action', 'hold_1']) assert.equal(properties[name].type, 'string');
	assert.match(properties.tap_3_action.description, /the action of 3 quick taps/);
	assert.match(properties.hold_2.description, /the hold after 2 quick tap\(s\)/);
	assert.ok(next.startsWith(schema('').slice(0, schema('').indexOf(`${T}"hold_modifier"`))));
	assert.ok(next.endsWith(schema('').slice(schema('').indexOf(`${T}"hold_modifier"`))));
});

for (const [name, text] of [
	['no hold_layer', schema('').replace('"hold_layer"', '"layer"')],
	['no hold_modifier', schema('').replace('"hold_modifier"', '"modifier"')]
]) {
	test(`a schema with ${name} is refused`, () => {
		tree.write(SPEC, spec(2));
		tree.write(SCHEMA, text);
		assert.throws(() => generate(), /hold_layer and hold_modifier bound the tap-dance block/);
		assert.equal(tree.read(SCHEMA), text);
	});
}

test('a splice that would not be JSON is refused', () => {
	tree.write(SPEC, spec(2));
	tree.write(SCHEMA, schema('').replace(/\n}\n$/, '\n'));
	assert.throws(() => generate(), SyntaxError);
	// So is a file cut down to the two bounds, which are still found in it.
	tree.write(SCHEMA, `${block('hold_layer')}${T}"hold_modifier": {}\n}\n`);
	assert.throws(() => generate(), SyntaxError);
});

test('the command writes a stale schema once and reports a current one', () => {
	tree.write(SPEC, spec(2));
	tree.write(SCHEMA, schema(''));
	const first = tree.run(SCRIPT);
	assert.equal(first.status, 0, first.stderr);
	assert.equal(first.stdout, 'wrote tap_hold.schema.json\n');
	const written = tree.read(SCHEMA);
	assert.ok(JSON.parse(written).a.b.c.tap_2_action);
	// A current schema is not rewritten: its date stays.
	const old = new Date('2000-01-01T00:00:00Z');
	fs.utimesSync(tree.abs(SCHEMA), old, old);
	assert.equal(tree.run(SCRIPT).stdout, 'tap_hold.schema.json is current.\n');
	assert.equal(fs.statSync(tree.abs(SCHEMA)).mtimeMs, old.getTime());
	assert.equal(tree.read(SCHEMA), written);
});
