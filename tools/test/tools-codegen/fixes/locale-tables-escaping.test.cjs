// tools/test/tools-codegen/fixes/locale-tables-escaping.test.cjs

/**
 * ==============================================================================
 * MODULE: Locale Table Escaping Regression
 * DESCRIPTION:
 * Native names and flags were spliced raw between quotes, so a quote or a
 * backslash broke the three generated tables.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-locale-tables.cjs`;
const SRC = `${repoPath('{ergoptia}')}/src`;
const NAME = 'A "b" \\c `d\ne';
const FLAG = '"\\';

test('a name or flag with quotes survives all three tables (locale-tables-escaping)', (t) => {
	const tree = makeTree(t, [SCRIPT]);
	const data = `${SRC}/common/core/i18n/data`;
	tree.write(`${data}/locale_order.json`, JSON.stringify({ order: ['xx'] }));
	tree.write(
		`${data}/locale_names.json`,
		JSON.stringify({ locales: { xx: { name: NAME, flag: FLAG } }, variants: {} })
	);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	for (const os of ['macos', 'linux']) {
		const file = path.join(tree.root, SRC, os, '_generated/locale_table.lua');
		const lua = spawnSync(
			'luajit',
			['-e', 'local row = dofile(arg[1])[1] io.write(row.name, "|", row.flag)', '-', file],
			{ encoding: 'utf8', input: '' }
		);
		assert.equal(lua.status, 0, lua.stderr);
		assert.equal(lua.stdout, `${NAME}|${FLAG}`, os);
	}
	const ahk = tree.read(`${SRC}/windows/_generated/locale_table.ahk`);
	assert.ok(ahk.includes('Name: "A `"b`" \\c ``d`ne" },'), ahk);
});
