// tools/test/tools-codegen/h-l/layout-editor-kbd-dll.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL Writer Codegen Behaviour
 * DESCRIPTION:
 * codegen-layout-editor-kbd-dll-js.cjs wraps the CommonJS DLL writer into one
 * classic script. The script is run as the page runs it, over stand-in modules
 * and over the real ones, and a require the page could not follow is refused.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const vm = require('node:vm');
const { load } = require('../helpers/memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const SCRIPT = 'layouts/codegen-layout-editor-kbd-dll-js.cjs';
const LIB = repoPaths.abs('generator.kbd_dll');

const STAND_INS = {
	'constants.cjs': 'module.exports = { loads: (globalThis.n = (globalThis.n || 0) + 1) };\n',
	'model.cjs': "const c = require('./constants.cjs');\nmodule.exports = { c };\n",
	'emit-c.cjs': "require( './model.cjs' );\nexports.emit = require('./constants.cjs');\n",
	'shortcut-keys.cjs': 'exports.keys = 1;\n',
	'source.cjs':
		"const model = require('./model.cjs');\nrequire('./shortcut-keys.cjs');\n" +
		'exports.fromSource = (text) => [text, model.c.loads];\n',
	'pe-writer.cjs':
		"const c = require('./constants.cjs');\nrequire('./emit-c.cjs');\n" +
		"exports.writeDlls = () => c.loads;\nexports.IMAGES = ['x86'];\n",
	'layout-ini.cjs': "const m = require('./model.cjs');\nexports.layoutIni = () => m;\n"
};

/** The generator over stand-in writer modules. */
function codegen(modules = {}, main = false) {
	const files = {};
	for (const [name, text] of Object.entries({ ...STAND_INS, ...modules }))
		files[path.join(LIB, name)] = text;
	return load(SCRIPT, { files, main });
}

/** Runs the generated script and returns what the page gets. */
function page(source) {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(source, sandbox);
	return vm.runInContext('LayoutKbdDll', sandbox);
}

test('the page gets the writer’s entry points, each module loaded once', () => {
	const api = page(codegen().exports.buildSource());
	assert.deepEqual(Object.keys(api), ['Model', 'fromSource', 'writeDlls', 'IMAGES', 'layoutIni']);
	assert.equal(api.Model.c.loads, 1);
	assert.deepEqual(Array.from(api.fromSource('t')), ['t', 1]);
	assert.equal(api.writeDlls(), 1);
	assert.deepEqual(Array.from(api.IMAGES), ['x86']);
	assert.equal(api.layoutIni(), api.Model);
});

test('the script holds each module verbatim under a banner, with one final newline', () => {
	const source = codegen().exports.buildSource();
	for (const [name, text] of Object.entries(STAND_INS))
		assert.ok(
			source.includes(
				`\tfactories['./${name}'] = function (module, exports, require) {\n${text}\t};\n`
			),
			name
		);
	assert.ok(source.startsWith(`// ${repoPath('{packages}')}/layout/editor/`));
	assert.match(source, /\/\/ AUTO-GENERATED — do not edit manually\n/);
	assert.ok(source.endsWith('})();\n'));
	assert.equal(source.endsWith('\n\n'), false);
});

test('a module the page does not bundle is refused when it is loaded', () => {
	// A computed name cannot be seen when generating; the page still refuses it.
	const source = codegen({
		'shortcut-keys.cjs': "const name = 'node:fs';\nrequire(name);\n"
	}).exports.buildSource();
	assert.throws(() => page(source), /kbd dll module not bundled: node:fs/);
});

test('each module may require only the modules declared for it', () => {
	const refused = [
		['constants.cjs', './model.cjs'],
		['model.cjs', './emit-c.cjs'],
		['emit-c.cjs', './source.cjs'],
		['shortcut-keys.cjs', './constants.cjs'],
		['source.cjs', './pe-writer.cjs'],
		['pe-writer.cjs', './layout-ini.cjs'],
		['layout-ini.cjs', './constants.cjs'],
		['layout-ini.cjs', 'fs']
	];
	for (const [name, request] of refused) {
		const api = codegen({ [name]: `require('${request}');\n` }).exports;
		assert.throws(
			() => api.buildSource(),
			(error) =>
				error.message === `${path.join(LIB, name)} requires ${request}; the page cannot load it`,
			`${name} ${request}`
		);
	}
	const two = codegen({ 'constants.cjs': "require('fs');\nrequire('path');\n" }).exports;
	assert.throws(() => two.buildSource(), /constants\.cjs requires fs, path;/);
});

test('running the generator writes the built script, and requiring it writes nothing', () => {
	const run = codegen({}, true);
	assert.deepEqual([...run.writes.keys()], [run.exports.OUT_PATH]);
	assert.equal(
		run.exports.OUT_PATH,
		repoPaths.abs('editor', '_generated', 'layout_editor', 'kbd_dll_writer.js')
	);
	assert.equal(run.writes.get(run.exports.OUT_PATH), run.exports.buildSource());
	assert.match(run.logs.at(-1), /wrote .*kbd_dll_writer\.js$/);
	assert.equal(codegen().writes.size, 0);
});

test('the real writer modules load in the page and expose the tool’s images', () => {
	const api = page(load(SCRIPT).exports.buildSource());
	const writer = require(path.join(LIB, 'pe-writer.cjs'));
	assert.deepEqual(JSON.parse(JSON.stringify(api.IMAGES)), writer.IMAGES);
	for (const name of ['fromSource', 'writeDlls', 'layoutIni'])
		assert.equal(typeof api[name], 'function', name);
});
