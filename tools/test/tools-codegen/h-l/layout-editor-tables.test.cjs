// tools/test/tools-codegen/h-l/layout-editor-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Key Tables Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-layout-editor-tables-js.cjs on three distinct fixture
 * tables and evaluates the generated classic script as the editor page does.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { withSandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-editor-tables-js.cjs`;
const DATA = `${repoPath('{ergoptia.shared}')}/layouts/data`;
const OUT = `${repoPath('{editor}')}/_generated/layout_editor/key_tables.js`;

const TABLES = {
	macKeycodes: { a: 0, quote: '"</script>' },
	physicalKeys: { keys: [{ id: 'KeyA' }, { id: 'é' }] },
	hidUsages: { 4: 'KeyA' }
};

const tree = () => ({
	copy: [
		SCRIPT,
		`${repoPath('{tools.lib}')}/paths.cjs`,
		`${repoPath('{tools.lib}')}/repo-paths.cjs`,
		'manifest/paths.json'
	],
	files: {
		[`${DATA}/mac_keycodes.json`]: JSON.stringify(TABLES.macKeycodes, null, 2),
		[`${DATA}/keycodes/physical_keys.json`]: JSON.stringify(TABLES.physicalKeys, null, 2),
		[`${DATA}/keycodes/hid_usages.json`]: JSON.stringify(TABLES.hidUsages, null, 2)
	}
});

/** The constant the script declares, read in an empty page. */
function tablesOf(source) {
	const context = vm.createContext({});
	vm.runInContext(source, context);
	return JSON.parse(vm.runInContext('JSON.stringify(LAYOUT_SOURCE_TABLES)', context));
}

test('the script declares each table as its owner file holds it', () => {
	withSandbox(tree(), (box) => {
		const result = box.run(SCRIPT);
		assert.equal(result.status, 0, result.stderr);
		const source = box.read(OUT);
		assert.deepEqual(tablesOf(source), TABLES);
		assert.ok(source.startsWith(`// ${OUT}\n\n`), source);
		for (const file of ['mac_keycodes', 'keycodes/physical_keys', 'keycodes/hid_usages'])
			assert.ok(source.includes(`// Source: ${DATA}/${file}.json\n`), file);
		assert.ok(source.includes('// Run: npm run codegen:layout-editor-tables:js\n'));
		assert.ok(source.endsWith('\n};\n'));
		assert.ok(result.stdout.includes(`wrote ${box.path(OUT)}`), result.stdout);
	});
});

test('the exports build the same data and text without writing', () => {
	withSandbox(tree(), (box) => {
		const codegen = require(box.path(SCRIPT));
		assert.equal(codegen.OUT_PATH, box.path(OUT));
		assert.deepEqual(codegen.buildData(), TABLES);
		assert.deepEqual(tablesOf(codegen.buildSource()), TABLES);
		assert.ok(!box.exists(OUT));
	});
});

test('a missing table stops the run', () => {
	withSandbox(tree(), (box) => {
		require('node:fs').rmSync(box.path(`${DATA}/keycodes/hid_usages.json`));
		const result = box.run(SCRIPT);
		assert.notEqual(result.status, 0);
		assert.match(result.stderr, /hid_usages\.json/);
		assert.ok(!box.exists(OUT));
	});
});
