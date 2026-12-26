// tools/test/tools-codegen/a-g/export-assets.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Export Assets Codegen Behaviour Tests
 * DESCRIPTION:
 * Bundles a fixture module list in a disposable tree and reads the script back
 * as the layout editor page would.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const {
	REPO,
	repoPaths,
	withTree,
	runScript,
	runAfterRequire,
	read,
	put
} = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-editor-export-assets-js.cjs`;
const RUNNER = repoPaths.rel('editor', 'src', 'common', 'layout_editor', 'lua_runner.js');
const OUTPUT = repoPaths.rel('editor', '_generated', 'layout_editor', 'export_assets.js');
const XKB = `${repoPath('{ergopti.linux.xkb_generation}')}/data`;
const SHARED = repoPaths.rel('ergoptia.shared');

const MODULE_ONE = 'return "</script>" -- </ \\ " \n';
const MODULE_TWO = 'return 2\n';
const TEMPLATE = 'xkb </x> {\n};\n';

const tree = () => ({
	copy: [SCRIPT],
	files: {
		[RUNNER]:
			"var LayoutLuaRunner = { MODULES: ['z.last', 'a.first'], modulePath: (n) => 'fixture_modules/' + n + '.lua' };\n",
		[`${SHARED}/fixture_modules/z.last.lua`]: MODULE_ONE,
		[`${SHARED}/fixture_modules/a.first.lua`]: MODULE_TWO,
		[`${XKB}/key_sym.json`]: '{ "a": "</b>", "n": 1 }',
		[`${XKB}/xkb_symbols.txt`]: TEMPLATE,
		[`${XKB}/xkb_types.txt`]: 'types é\n'
	}
});

/** The data the page sees. */
function data(source) {
	const context = vm.createContext({});
	vm.runInContext(source, context);
	return JSON.parse(vm.runInContext('JSON.stringify(LayoutExportAssetData)', context));
}

test('the script carries each module, in list order, and the XKB data verbatim', () => {
	withTree(tree(), (root) => {
		const source = require(path.join(root, SCRIPT)).buildSource();
		const read_ = data(source);
		assert.deepEqual(Object.keys(read_), ['sources', 'keysyms', 'template', 'types']);
		assert.deepEqual(Object.keys(read_.sources), ['z.last', 'a.first']);
		assert.equal(read_.sources['z.last'], MODULE_ONE);
		assert.equal(read_.sources['a.first'], MODULE_TWO);
		assert.deepEqual(read_.keysyms, { a: '</b>', n: 1 });
		assert.equal(read_.template, TEMPLATE);
		assert.equal(read_.types, 'types é\n');
		assert.ok(!source.includes('</'), 'an inlined script cannot be closed early');
		assert.ok(source.startsWith(`// ${OUTPUT}\n`));
		assert.ok(source.includes(`\n// Sources: the LayoutLuaRunner.MODULES of ${RUNNER}, ${XKB}\n`));
		assert.ok(source.endsWith(';\n'));
		// Readable, tab-indented data.
		assert.match(source, /\n\t"sources": \{\n\t\t"z\.last": /);
	});
});

test('the command writes the script; requiring it does not', () => {
	withTree(tree(), (root) => {
		const run = runAfterRequire(root, SCRIPT, OUTPUT);
		assert.ok(
			run.stdout.endsWith(
				`codegen:layout-editor-export-assets:js — wrote ${path.join(root, OUTPUT)}\n`
			)
		);
		assert.match(run.stdout, /^codegen:layout-editor-export-assets:js — bundling/);
		assert.equal(data(read(root, OUTPUT)).types, 'types é\n');
	});
});

test('a listed module that is missing fails the run', () => {
	const spec = tree();
	delete spec.files[`${SHARED}/fixture_modules/a.first.lua`];
	withTree(spec, (root) => {
		const run = runScript(root, SCRIPT);
		assert.notEqual(run.status, 0);
		assert.match(run.stderr, /a\.first\.lua/);
		assert.ok(!fs.existsSync(path.join(root, OUTPUT)));
	});
});

test('the shipped assets regenerate the committed script', () => {
	const codegen = require(path.join(REPO, SCRIPT));
	assert.equal(codegen.OUT_PATH, path.join(REPO, OUTPUT));
	assert.equal(codegen.buildSource(), read(REPO, OUTPUT));
});
