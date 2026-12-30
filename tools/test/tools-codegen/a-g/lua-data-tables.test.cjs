// tools/test/tools-codegen/a-g/lua-data-tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Lua Data Tables Commands
 * DESCRIPTION:
 * The two generators of the shared Lua data write their module in a fresh tree,
 * where the output folder may not exist yet, and say so.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { sandbox } = require('../helpers/script-tree-lua.cjs');

const CATALOG = `${repoPath('{ai.package}')}/catalog/common`;
const TABLES = `${repoPath('{ai.package}')}/_generated/common/engine/tables_data.lua`;
const DEFAULTS = `${repoPath('{ergoptia.shared}')}/layouts/data/defaults.json`;
const EMULATION = `${repoPath('{layouts}')}/_generated/common/engine/emulation/emulation_defaults.lua`;

test('the AI tables are written in a tree that has no output folder', (t) => {
	const script = 'codegen-ai-tables-lua.cjs';
	const box = sandbox(t, [script], {
		[`${CATALOG}/profiles.json`]: JSON.stringify([{ id: 'é' }]),
		[`${CATALOG}/legacy_ids.json`]: JSON.stringify({ old: 'new' }),
		[`${CATALOG}/parser_limits.json`]: JSON.stringify({ depth: 1 })
	});
	assert.equal(box.exists(TABLES), false);
	const done = box.run(script);
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, '[OK] Generated the AI tables of the Lua drivers.\n');
	assert.match(
		box.read(TABLES),
		/function M\.profiles\(\)\n\treturn \{\n\t\t\{ id = "é" \},\n\t\}\n/
	);
});

test('the emulation defaults are written from the shared ones', (t) => {
	const script = 'codegen-emulation-defaults-lua.cjs';
	const box = sandbox(t, [script], {
		[DEFAULTS]: JSON.stringify({ emulation: { recent_count: 2 }, other: 1 }),
		[EMULATION]: 'old'
	});
	const done = box.run(script);
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, '[OK] Generated the emulation defaults of the Lua drivers.\n');
	assert.match(box.read(EMULATION), /\nreturn \{ recent_count = 2 \}\n$/);
});

test('a module that loads either writes nothing', () => {
	for (const script of ['codegen-ai-tables-lua.cjs', 'codegen-emulation-defaults-lua.cjs']) {
		const { writes, logs } = load(script);
		assert.deepEqual([writes.size, logs], [0, []], script);
	}
});
