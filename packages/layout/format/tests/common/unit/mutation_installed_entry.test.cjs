// packages/layout/format/tests/common/unit/mutation_installed_entry.test.cjs

/**
 * ==============================================================================
 * MODULE: Installed Entry Tests
 * DESCRIPTION:
 * The entry npm users load reads the model, the TOML codec and the key tables
 * the packer copies beside it. The repository has no such folder, so each read
 * of a file package.json publishConfig.include copies there is answered by a
 * planted one, which shows what every call of the entry received.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { include } = require('../../../package.json').publishConfig;

const PACKAGE = path.dirname(require.resolve('../../../package.json'));

// Each planted owner answers its name and the arguments it received.
const PLANTED = {
	'composer_model.js': 'var LayoutComposer = {};',
	'source_model.js': `var LayoutSource = {
		read: (text, codec) => ['read', text, codec.parse('parsed')],
		write: (source, codec) => ['write', source, codec.stringify('written')],
		validate: (source) => ['validate', source]
	};`,
	'source_compiler.js': `var LayoutSourceCompiler = {
		compileKeylayout: (source, tables, options) =>
			({ text: ['compile', source, tables, options], convention: 'iso', omitted: [source], extra: 1 }),
		importStructured: (...args) => ['import', ...args],
		compileEmulation: (...args) => ['emulation', ...args]
	};`,
	'source_emulation.js': 'var LayoutSourceEmulation = {};',
	'target_compiler.js': "var LayoutTargetCompiler = { target: (...args) => ['target', ...args] };",
	'target_export.js': 'var LayoutTargetExport = {};',
	'smol-toml.js': "exports.parse = (t) => t + '!'; exports.stringify = (v) => v + '?';",
	'mac_keycodes.json': '{"mac":1}',
	'physical_keys.json': '{"physical":2}',
	'hid_usages.json': '{"hid":3}'
};
const TABLES = { macKeycodes: { mac: 1 }, physicalKeys: { physical: 2 }, hidUsages: { hid: 3 } };

/** The installed entry, loaded as an installed package would load it. */
function installed(t) {
	const read = fs.readFileSync;
	t.mock.method(fs, 'readFileSync', (file, ...rest) => {
		const inside = path.relative(PACKAGE, String(file)).split(path.sep).join('/');
		if (!(inside in include)) return read(file, ...rest);
		assert.deepEqual(rest, ['utf8']);
		return PLANTED[path.basename(inside)];
	});
	// The one load of this file: the entry reads its copies as it is required.
	return require('../../../src/node/index.js');
}

/** A value without the prototypes of the context that made it. */
const plain = (value) => JSON.parse(JSON.stringify(value));

test('the planted files are every file the packer copies', () => {
	assert.deepEqual(
		Object.keys(PLANTED).sort(),
		Object.keys(include)
			.map((file) => path.basename(file))
			.sort()
	);
});

test('every call of the installed entry reaches the model with the copied files', (t) => {
	const api = installed(t);
	const source = { id: 'planted' };
	const options = { variant: 'iso' };

	assert.deepEqual(plain(api.read('toml')), ['read', 'toml', 'parsed!']);
	assert.deepEqual(plain(api.write(source)), ['write', source, 'written?']);
	assert.deepEqual(plain(api.validate(source)), ['validate', source]);
	assert.deepEqual(plain(api.importKeylayout('xml', 'id', 'ansi')), [
		'import',
		'xml',
		'id',
		'ansi',
		TABLES
	]);
	assert.deepEqual(plain(api.compileKeylayout(source, options)), {
		text: ['compile', source, TABLES, options],
		convention: 'iso',
		omitted: [source]
	});
	assert.deepEqual(plain(api.compileEmulation(source, options)), [
		'emulation',
		source,
		TABLES,
		options
	]);
	assert.deepEqual(plain(api.target(source, 'linux')), ['target', source, TABLES, 'linux']);
});
