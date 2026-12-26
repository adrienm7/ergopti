// tools/test/tools-codegen/a-g/config-migration-ops-grammar.test.cjs

/**
 * ==============================================================================
 * MODULE: Config Migration Op Grammar Edge Tests
 * DESCRIPTION:
 * A declaration closed without a space, one whose continuation forgets a comma,
 * and loading the generator, which must write nothing.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO, makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/settings/codegen-config-migration-ops.cjs`;
const { parseOpFields } = require(path.join(REPO, SCRIPT));

test('the closing brace may follow the last field directly', () => {
	assert.deepEqual(parseOpFields('#   { op = "a", from, to}'), {
		a: { required: ['from', 'to'], optional: [] }
	});
});

test('a continuation line without a comma does not glue two field names', () => {
	assert.throws(() => parseOpFields('#   { op = "a", x\n#     y }'), {
		message: "malformed field 'x y' of op a"
	});
});

test('loading the generator writes nothing', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	const target = `${repoPath('{ergoptia.windows}')}/_generated/config_migration_ops.ahk`;
	tree.write(
		`${repoPath('{ergoptia.shared}')}/settings/data/config_schema/migrations.toml`,
		'#   { op = "a", x }\n'
	);
	tree.write(target, 'stale');
	const script = JSON.stringify(path.join(tree.root, SCRIPT));
	const loaded = spawnSync(process.execPath, ['-e', `require(${script})`], { encoding: 'utf8' });
	assert.equal(loaded.status, 0, loaded.stderr);
	assert.equal(loaded.stdout, '');
	assert.equal(tree.read(target), 'stale');
});
