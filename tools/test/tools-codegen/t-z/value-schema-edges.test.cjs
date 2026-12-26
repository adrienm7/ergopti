// tools/test/tools-codegen/t-z/value-schema-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Value Schema Codegen, Version and Export List
 * DESCRIPTION:
 * How the schema version is spelled and refused, and the browser copy of a
 * check module that opens on its export list.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { appPath } = require('../../../lib/paths.cjs');

const data = (name) => appPath('_shared', 'settings', 'data', 'value_schema', name);

function generator(schema, check = 'export {\n\tcheck\n};\n') {
	return load('settings/codegen-value-schema.cjs', {
		files: { [data('value_schema.json')]: schema, [data('value_check.js')]: check }
	}).exports;
}

test('a version that is no finite number is refused by name', () => {
	const api = generator('{ "version": 1e999, "settings": {} }');
	for (const render of [api.render, api.renderLua])
		assert.throws(() => render(), { message: 'version is not a finite number' });
});

test('a structured version is indented as a member of the table', () => {
	const api = generator('{ "version": { "major": 1 }, "settings": {} }');
	assert.ok(api.renderLua().includes('\t["version"] = {\n\t\t["major"] = 1,\n\t},\n'));
	assert.ok(api.render().includes('"version", Map(\n\t\t"major", 1), "settings"'));
});

test('a check module that starts with its export list still exports its names', () => {
	const api = generator('{ "version": 1, "settings": {} }');
	assert.match(api.renderBrowser(), /Object\.freeze\(\{ check, SCHEMA, KEY \}\)/);
});
