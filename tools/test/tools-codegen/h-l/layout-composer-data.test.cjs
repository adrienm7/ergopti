// tools/test/tools-codegen/h-l/layout-composer-data.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Data Generator Behaviour
 * DESCRIPTION:
 * The composer page must know the keys of the shared table, in its order, each
 * with its macOS code and board geometry, and a key without geometry must stop
 * the build. The generator runs as a copy in a temp tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const vm = require('node:vm');
const { SHARED_REL } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layout-composer-data-js.cjs`;
const MAC = `${SHARED_REL}/layouts/data/mac_keycodes.json`;
const PHYSICAL = `${SHARED_REL}/layouts/data/keycodes/physical_keys.json`;
const OUTPUT = repoPaths.rel('editor', '_generated', 'layout_composer', 'composer_data.js');

const TABLE = {
	conventions: ['ansi', 'iso'],
	keys: [
		{ code: 'KeyZ', mac: 6, note: 'dropped' },
		{ code: 'KeyA', mac: 0 }
	]
};
const KEYS = {
	keys: {
		KeyA: { geometry: { iso: { x: 1 } }, legend: 'dropped' },
		KeyZ: { geometry: { ansi: { x: 2 } } }
	}
};

function project(t, keys = KEYS) {
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: { [MAC]: TABLE, [PHYSICAL]: keys }
	});
}

test('the command writes a classic script declaring the keys in table order', (t) => {
	const tree = project(t);
	assert.equal(tree.exists(OUTPUT), false);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /wrote .*composer_data\.js/);
	const text = tree.read(OUTPUT);
	assert.ok(text.startsWith(`// ${OUTPUT}\n`), text.slice(0, 120));
	assert.ok(text.includes(`// Source: ${MAC}\n// Source: ${PHYSICAL}\n`), text);
	assert.ok(text.endsWith('};\n'));
	const data = JSON.parse(vm.runInNewContext(`${text}JSON.stringify(LAYOUT_COMPOSER_DATA)`));
	assert.deepEqual(data, {
		schema_version: 1,
		conventions: ['ansi', 'iso'],
		keys: [
			{ code: 'KeyZ', mac: 6, geometry: { ansi: { x: 2 } } },
			{ code: 'KeyA', mac: 0, geometry: { iso: { x: 1 } } }
		]
	});
});

test('requiring the generator writes nothing and builds the same source', (t) => {
	const tree = project(t);
	const generator = require(path.join(tree.root, SCRIPT));
	const source = generator.buildSource();
	assert.equal(tree.exists(OUTPUT), false);
	assert.equal(tree.run(SCRIPT).status, 0);
	assert.equal(tree.read(OUTPUT), source);
	assert.equal(generator.OUT_PATH, path.join(tree.root, OUTPUT));
});

test('a key without a record or geometry stops the build', (t) => {
	for (const broken of [undefined, {}]) {
		const tree = project(t, { keys: { ...KEYS.keys, KeyA: broken } });
		const run = tree.run(SCRIPT);
		assert.notEqual(run.status, 0);
		assert.match(run.stderr, /KeyA of mac_keycodes\.json has no geometry/);
		assert.equal(tree.exists(OUTPUT), false);
	}
});
