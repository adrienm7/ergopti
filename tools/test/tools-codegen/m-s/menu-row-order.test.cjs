// tools/test/tools-codegen/m-s/menu-row-order.test.cjs

/**
 * ==============================================================================
 * MODULE: Menu Row Order Generator Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-menu-row-order.cjs on fixture rules, loads the Lua
 * data with LuaJIT and reads the AutoHotkey map, then plants each invalid rule.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { withSandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/menu/codegen-menu-row-order.cjs`;
const SOURCE = `${repoPath('{ergoptia.shared}')}/menu/data/row_order.json`;
const LUA = `${repoPath('{ergoptia.shared}')}/menu/engine/_generated/row_order_data.lua`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/menu_row_order.ahk`;

/** Runs the generator on the rules and hands the finished tree to `body`. */
function generate(rules, body) {
	withSandbox(
		{
			copy: [
				SCRIPT,
				`${repoPath('{tools.lib}')}/paths.cjs`,
				`${repoPath('{tools.lib}')}/repo-paths.cjs`,
				`${repoPath('{tools.lib}')}/text/text-escape.cjs`,
				'manifest/paths.json'
			],
			files: {
				[SOURCE]: JSON.stringify({ rules }),
				// The Windows _generated folder is committed; the script does not create it.
				[`${AHK}.keep`]: ''
			}
		},
		(box) => body(box.run(SCRIPT), box)
	);
}

/** Prints every "rule<TAB>rank<TAB>bytes-in-hex" of the Lua table. */
function loadLua(file) {
	const program = `for name, list in pairs(dofile(arg[1])) do
	for i, item in ipairs(list) do
		print(name .. "\\t" .. i .. "\\t" .. item:gsub(".", function(c) return string.format("%02x", c:byte()) end))
	end
end`;
	const result = spawnSync('luajit', ['-e', program, '-', file], { encoding: 'utf8', input: '' });
	assert.equal(result.status, 0, result.stderr);
	const out = {};
	for (const line of result.stdout.trim().split('\n')) {
		const [name, rank, hex] = line.split('\t');
		(out[name] ||= [])[rank - 1] = Buffer.from(hex, 'hex').toString('utf8');
	}
	return out;
}

const RULES = {
	first: { description: 'not projected', order: ['zeta', 'alpha', 'Été'] },
	second: { order: ['alpha'] }
};

test('both drivers receive each rule in its declared order, without descriptions', () => {
	generate(RULES, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		assert.deepEqual(loadLua(box.path(LUA)), {
			first: ['zeta', 'alpha', 'Été'],
			second: ['alpha']
		});
		const lua = box.read(LUA);
		assert.ok(lua.startsWith('--- _shared/menu/engine/_generated/row_order_data.lua\n\n'));
		const ahk = box.read(AHK);
		assert.ok(ahk.startsWith('﻿; _generated/menu_row_order.ahk\n\n'));
		assert.ok(ahk.includes('\n#Requires AutoHotkey v2.0\n\n'));
		assert.ok(
			ahk.endsWith(
				'global MENU_ROW_ORDER_DATA := Map(\n' +
					'\t"first", ["zeta", "alpha", "Été"],\n' +
					'\t"second", ["alpha"]\n)\n'
			),
			ahk
		);
		for (const text of [lua, ahk]) assert.ok(!text.includes('not projected'));
		assert.match(result.stdout, /Generated shared menu row order data/);
	});
});

test('quotes, backslashes and control characters reach Lua unchanged', () => {
	const order = ['a"b', 'c\\d', 'e\nf', 'g\u0001h', 'i\u001f2', 'j\tk'];
	generate({ 'r"1': { order } }, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		assert.deepEqual(loadLua(box.path(LUA)), { 'r"1': order });
	});
});

/** A refusal: non-zero exit, the reason, and neither file. */
function refuses(rules, reason, label) {
	generate(rules, (result, box) => {
		assert.notEqual(result.status, 0, label);
		assert.match(result.stderr, reason, label);
		assert.ok(!box.exists(LUA) && !box.exists(AHK), label);
	});
}

test('a file without any rule is refused', () => {
	refuses({}, /row_order\.json declares no rule/, 'empty');
});

test('a rule whose order is not a non-empty list of strings is refused by name', () => {
	for (const order of [undefined, 'a', [], [1], ['a', ''], ['a', null], { 0: 'a' }])
		refuses(
			{ good: { order: ['a'] }, bad: { order } },
			/bad: an order is a non-empty list of strings/,
			JSON.stringify(order) || 'absent'
		);
});

test('a repeated name would make its rank ambiguous and is refused', () => {
	refuses({ dup: { order: ['a', 'b', 'a'] } }, /dup: duplicate entry/, 'repeat');
});
