// packages/layout/format/tests/common/unit/mutation_loader.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Loader Binding Tests
 * DESCRIPTION:
 * Holds the parts of createLayoutSource its first suite leaves unchecked:
 * 1. every call of the API reaches its owner with the caller's arguments and
 *    the key tables or the codec in the place that owner reads them;
 * 2. each refusal names what is wrong, whichever input is broken;
 * 3. an error raised inside a script or the codec names that file.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { MODEL_SCRIPTS, createLayoutSource } = require('../../../src/common/index.js');

const TABLES = { macKeycodes: { a: 0 }, physicalKeys: { KeyA: {} }, hidUsages: { 4: 'KeyA' } };
const CODEC = {
	filename: '/vendor/codec.js',
	text: 'exports.parse = (t) => t; exports.stringify = (v) => v;'
};

// Each planted owner answers its name and the arguments it received.
const BODIES = {
	'composer_model.js': 'var LayoutComposer = { owner: "composer" };',
	'source_model.js': 'var LayoutSource = { read: () => null, write: () => null };',
	'source_compiler.js': `var LayoutSourceCompiler = {};
		for (const name of ['importStructured', 'exportMacos', 'compileEmulation', 'targetKeylayout'])
			LayoutSourceCompiler[name] = (...args) => ({ name, args });`,
	'source_emulation.js': 'var LayoutSourceEmulation = { owner: "emulation" };',
	'target_compiler.js':
		'var LayoutTargetCompiler = { owner: "target compiler", hostTarget: (...args) => ({ name: "hostTarget", args }) };',
	'target_export.js': 'var LayoutTargetExport = { owner: "target export" };'
};

/** The planted scripts, with some bodies replaced. */
function scripts(replaced = {}) {
	const bodies = { ...BODIES, ...replaced };
	return MODEL_SCRIPTS.map((name) => ({ filename: `/model/${name}`, text: bodies[name] }));
}

/** The API built on the planted scripts, with any input replaced. */
function build(input = {}) {
	return createLayoutSource({ scripts: scripts(), codec: CODEC, tables: TABLES, ...input });
}

test('the compiler calls receive the caller arguments and the key tables', () => {
	const source = build();
	const calls = [
		['importStructured', ['text', 'my_id', 'iso'], ['text', 'my_id', 'iso', TABLES]],
		['exportMacos', ['src', 'bundle', 'icons'], ['src', TABLES, 'bundle', 'icons']],
		['compileEmulation', ['src', 'options'], ['src', TABLES, 'options']],
		['targetKeylayout', ['src', 'macos'], ['src', TABLES, 'macos']],
		['hostTarget', ['src'], ['src', TABLES]]
	];
	for (const [name, given, received] of calls) {
		const answer = source[name](...given);
		assert.equal(answer.name, name);
		assert.deepEqual([...answer.args], received, name);
	}
});

test('each model global is published under its own name', () => {
	const source = build();
	assert.equal(source.composer.owner, 'composer');
	assert.equal(source.emulation.owner, 'emulation');
	assert.equal(source.targetExport.owner, 'target export');
	assert.equal(source.targetCompiler.owner, 'target compiler');
});

test('a wrong script list is refused with the whole expected order', () => {
	assert.throws(() => build({ scripts: scripts().slice(1) }), {
		message:
			'the model scripts must be composer_model.js, source_model.js, source_compiler.js, ' +
			'source_emulation.js, target_compiler.js, target_export.js, in that order'
	});
});

test('a null key table is refused by name', () => {
	for (const name of Object.keys(TABLES))
		assert.throws(() => build({ tables: { ...TABLES, [name]: null } }), {
			message: `the key tables lack ${name}`
		});
});

test('a codec lacking either half is refused', () => {
	for (const text of ['exports.parse = () => ({});', 'exports.stringify = () => "";'])
		assert.throws(() => build({ codec: { filename: 'half.js', text } }), {
			message: 'half.js does not define the TOML codec'
		});
});

test('an error inside a script or the codec names its file', () => {
	const boom = 'throw new Error("boom");';
	assert.throws(
		() => build({ scripts: scripts({ 'source_model.js': boom }) }),
		(error) => error.message === 'boom' && error.stack.includes('/model/source_model.js:1')
	);
	assert.throws(
		() => build({ codec: { filename: '/vendor/codec.js', text: boom } }),
		(error) => error.message === 'boom' && error.stack.includes('/vendor/codec.js:1')
	);
});
