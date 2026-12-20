// packages/layout/format/tests/common/unit/loader.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Loader Tests
 * DESCRIPTION:
 * Runs createLayoutSource on planted scripts, so the package is tested alone:
 * 1. the scripts run in one context, in order, and the API binds the codec
 *    and the key tables to the model and compiler calls;
 * 2. scripts out of order, a missing key table or a codec without parse and
 *    stringify are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { MODEL_SCRIPTS, createLayoutSource } = require('../../../src/common/index.js');

const TABLES = { macKeycodes: { a: 0 }, physicalKeys: { KeyA: {} }, hidUsages: { 4: 'KeyA' } };
const CODEC = {
	filename: 'codec.js',
	text: 'exports.parse = (t) => ({ parsed: t }); exports.stringify = (v) => JSON.stringify(v);'
};

/** One planted script per model file; the last one sees every earlier global. */
function plantedScripts() {
	const bodies = {
		'composer_model.js': 'var LayoutComposer = { order: ["composer"] };',
		'source_model.js':
			'var LayoutSource = { read: (t, c) => c.parse(t), write: (s, c) => c.stringify(s), order: LayoutComposer.order.concat("source") };',
		'source_compiler.js':
			'var LayoutSourceCompiler = { compileKeylayout: (s, t, o) => ({ s, t, o }) };',
		'source_emulation.js': 'var LayoutSourceEmulation = {};',
		'target_compiler.js': 'var LayoutTargetCompiler = { target: (s, t, p) => ({ s, t, p }) };',
		'target_export.js': 'var LayoutTargetExport = { seen: typeof LayoutTargetCompiler };'
	};
	return MODEL_SCRIPTS.map((name) => ({ filename: `/model/${name}`, text: bodies[name] }));
}

test('the scripts run in order and the API binds the codec and tables', () => {
	const source = createLayoutSource({ scripts: plantedScripts(), codec: CODEC, tables: TABLES });
	assert.deepEqual([...source.order], ['composer', 'source']);
	assert.equal(source.read('x = 1').parsed, 'x = 1');
	assert.equal(source.write({ a: 1 }), '{"a":1}');
	// Objects built inside the vm context have its prototypes: compare fields.
	const compiled = source.compileKeylayout('src', { iso: true });
	assert.equal(compiled.s, 'src');
	assert.equal(compiled.t, TABLES);
	assert.equal(compiled.o.iso, true);
	assert.equal(source.target('src', 'linux').p, 'linux');
	assert.equal(source.targetExport.seen, 'object');
	assert.equal(source.tables, TABLES);
});

test('scripts out of order are refused', () => {
	const scripts = plantedScripts().reverse();
	assert.throws(
		() => createLayoutSource({ scripts, codec: CODEC, tables: TABLES }),
		/must be composer_model\.js/
	);
});

test('a missing key table is refused', () => {
	const tables = { macKeycodes: {}, physicalKeys: {} };
	assert.throws(
		() => createLayoutSource({ scripts: plantedScripts(), codec: CODEC, tables }),
		/lack hidUsages/
	);
});

test('a codec without parse and stringify is refused', () => {
	const codec = { filename: 'broken.js', text: 'exports.parse = () => ({});' };
	assert.throws(
		() => createLayoutSource({ scripts: plantedScripts(), codec, tables: TABLES }),
		/broken\.js does not define the TOML codec/
	);
});
