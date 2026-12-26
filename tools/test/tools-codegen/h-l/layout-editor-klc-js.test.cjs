// tools/test/tools-codegen/h-l/layout-editor-klc-js.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor KLC Bundle
 * DESCRIPTION:
 * Wraps fixture modules with codegen-layout-editor-klc-js.cjs in a throwaway
 * tree, then loads the result as the page does (a classic script, no module
 * loader): what it exposes, and which sources are refused.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-editor-klc-js.cjs`;
const SOURCE = `${repoPath('{generator}')}/src/common/windows-keyboard-layout.cjs`;
const HELPER = `${repoPath('{generator.kbd_dll}')}/shortcut-keys.cjs`;
const OUTPUT = `${repoPath('{editor}')}/_generated/layout_editor/klc_generator.js`;

const SOURCE_TEXT =
	"const keys = require('./kbd-dll/shortcut-keys.cjs');\n" +
	"const again = require( './kbd-dll/shortcut-keys.cjs' );\n" +
	"exports.name = 'klc';\n" +
	'exports.keys = keys;\n' +
	'exports.shared = keys === again;\n';
const HELPER_TEXT = "const list = ['a'];\nexports.list = list;\n";

function load(t, { source = SOURCE_TEXT, helper = HELPER_TEXT } = {}) {
	const repo = makeTree(t, {
		copy: [SCRIPT],
		files: { [SOURCE]: source, [HELPER]: helper }
	});
	return { repo, api: require(repo.path(SCRIPT)) };
}

/** Evaluates a bundle as the page's script tag would. */
function evaluate(text) {
	return vm.runInNewContext(`${text}\nLayoutKlcGenerator;`, {});
}

// ==========================================
// ==========================================
// ======= 2/ Bundle ========================
// ==========================================
// ==========================================

test('the bundle exposes the module exports with its helper loaded once', (t) => {
	const { api } = load(t);
	const exported = evaluate(api.buildSource());
	assert.equal(exported.name, 'klc');
	assert.deepEqual([...exported.keys.list], ['a']);
	assert.equal(exported.shared, true);
});

test('the header names the source and each helper, without any date', (t) => {
	const { api } = load(t);
	const text = api.buildSource();
	assert.ok(
		text.startsWith(
			[
				`// ${OUTPUT}`,
				'',
				'// ==========================================',
				'// AUTO-GENERATED — do not edit manually',
				`// Source: ${SOURCE}`,
				`// Helper: ${HELPER}`,
				'// Run: npm run codegen:layout-editor-klc:js',
				'// ==========================================',
				''
			].join('\n')
		),
		text
	);
	assert.ok(text.endsWith('})();\n'));
	// Both texts are wrapped verbatim, without their final newline doubled.
	assert.ok(text.includes(`${HELPER_TEXT}\t\t})(module, module.exports);\n`));
	assert.ok(text.includes(`${SOURCE_TEXT}\t})(module, module.exports);\n`));
});

test('a requirement spaced inside its parentheses still bundles its helper', (t) => {
	const { api } = load(t, {
		source: "module.exports = require ( './kbd-dll/shortcut-keys.cjs' ).list;\n"
	});
	assert.deepEqual([...evaluate(api.buildSource())], ['a']);
});

test('a module without requirement gets no helper', (t) => {
	const { api } = load(t, { source: 'module.exports = 7;' });
	const text = api.buildSource();
	assert.ok(!text.includes('// Helper:'));
	assert.equal(evaluate(text), 7);
	assert.ok(text.includes('module.exports = 7;\n\t})'));
});

test('a name the bundle does not hold throws in the page', (t) => {
	const { api } = load(t, {
		source: 'exports.load = (name) => { const load = require; return load(name); };\n'
	});
	const exported = evaluate(api.buildSource());
	assert.throws(() => exported.load('fs'), /not bundled: fs/);
	assert.throws(() => exported.load('toString'), /not bundled: toString/);
});

// ==========================================
// ==========================================
// ======= 3/ Refusals ======================
// ==========================================
// ==========================================

for (const source of [
	'const x = require(name);\n',
	'require ("fs");\n',
	"require('./kbd-dll/shortcut-keys.cjs');\nrequire(`fs`);\n"
]) {
	test(`a computed requirement is refused: ${source.split('\n')[0]}`, (t) => {
		const { api } = load(t, { source });
		assert.throws(() => api.buildSource(), /requires a module by a computed name/);
	});
}

test('every requirement outside the helper list is named', (t) => {
	const { api } = load(t, {
		source: "require('fs');\nrequire ('path');\nrequire('constructor');\n"
	});
	assert.throws(() => api.buildSource(), /requires fs, path, constructor; the page cannot load it/);
});

test('a helper that requires anything is refused', (t) => {
	for (const helper of ["require('fs');\n", 'require (x);\n']) {
		const { api } = load(t, { helper });
		assert.throws(
			() => api.buildSource(),
			/shortcut-keys\.cjs requires a module; the page cannot load it/
		);
	}
});

// ==========================================
// ==========================================
// ======= 4/ Command =======================
// ==========================================
// ==========================================

test('the command creates the folder and writes the bundle', (t) => {
	const { repo, api } = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(api.OUT_PATH, repo.path(OUTPUT));
	assert.equal(repo.read(OUTPUT), api.buildSource());
	assert.ok(run.stdout.includes(`wrote ${repo.path(OUTPUT)}\n`));
});

test('the command writes nothing from a refused source', (t) => {
	const { repo } = load(t, { source: "require('fs');\n" });
	assert.equal(repo.run(SCRIPT).status, 1);
	assert.ok(!repo.exists(OUTPUT));
});
