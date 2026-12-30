// tools/test/test-lua-coverage.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage Tool Checks
 * DESCRIPTION:
 * Checks that the Lua coverage says what a script ran and what it did not, with
 * the two real interpreters, and that its ledger only shrinks.
 *
 * ROOT CAUSE:
 * A measure that misses a line that runs asks for a test that exists; one that
 * counts a line that never runs hides the hole it was built to show.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { judge, total } = require('../coverage/lua/combine.cjs');
const { compare, shrink } = require('../coverage/lua/ledger.cjs');
const { explain } = require('../coverage/lua/reasons.cjs');
const { buildHooks, hookEnvironment, readRows } = require('../coverage/lua/record.cjs');
const { codeOf } = require('../coverage/lua/sources.cjs');

const INTERPRETERS = { macos: 'lua', linux: 'luajit' };
const SCRIPT = `local function choose(asked)
	if asked then
		return "yes"
	else
		return "no"
	end
end
local never = function() return 1 end
local pair = { never = never, again = function() return 2 end }
pair.again()
local later = coroutine.wrap(function()
	coroutine.yield(choose(true))
	never()
end)
later()
local found = debug.gethook()
debug.sethook(function() end, "", 1) debug.sethook(found)
local after = 1
if arg[1] then os.execute(arg[1]) end
return after
`;

/** What a script ran and holds under each interpreter. */
function measure(driver, script, ...args) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-coverage-test-'));
	const rows = path.join(folder, 'rows');
	fs.mkdirSync(rows);
	try {
		buildHooks(folder);
		const file = path.join(folder, 'script.lua');
		fs.writeFileSync(file, script);
		const result = spawnSync(INTERPRETERS[driver], [file, ...args], {
			encoding: 'utf8',
			env: hookEnvironment(rows, folder)
		});
		assert.equal(result.stderr, '');
		assert.equal(result.status, 0);
		return {
			functions: codeOf(driver, [file]).get(file),
			// The script stands outside the repository, whose files alone readRows() keeps.
			ran: readRows(rows, folder)[driver].get('script.lua'),
			processes: fs.readdirSync(rows).length,
			loaded: true
		};
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

for (const driver of Object.keys(INTERPRETERS)) {
	test(`${INTERPRETERS[driver]}: names the lines and functions a script did not run`, () => {
		const judged = judge([measure(driver, SCRIPT)], SCRIPT);
		assert.deepEqual(judged.unrunLines, [5, 13]);
		// Line 17 holds the script's own hook, which takes the place of the measure while it runs.
		assert.deepEqual(judged.unrunFunctions, [8, 17]);
		assert.equal(judged.functions, 6);
	});

	test(`${INTERPRETERS[driver]}: hears the Lua process a script starts`, () => {
		const { processes } = measure(driver, SCRIPT, `${INTERPRETERS[driver]} -e "return 1"`);
		assert.equal(processes, 2);
	});

	test(`${INTERPRETERS[driver]}: asks for no line that control cannot reach`, () => {
		const script = 'local function one()\n\treturn 1\nend\nif not one() then\n\terror("x")\nend\n';
		const judged = judge([measure(driver, script)], script);
		assert.deepEqual(judged.unrunLines, [5]);
	});
}

const CODE = 'a = 1\n'.repeat(9);
const view = (lines, ran, loaded = true) => ({
	functions: [{ first: 0, last: 9, lines: new Set(lines) }],
	ran: { lines: new Set(ran), functions: new Set(loaded ? [0] : []) },
	loaded
});

test('a shared line is run as soon as one driver runs it', () => {
	assert.deepEqual(judge([view([1, 2, 3], [1, 2]), view([1, 2, 3], [1, 3])], CODE).unrunLines, []);
	assert.deepEqual(judge([view([1, 2, 3], [1]), view([1, 2, 3], [1, 3])], CODE).unrunLines, [2]);
});

test('a line one of the two compilers does not list is not asked for', () => {
	const judged = judge([view([1, 2], [1]), view([1], [1])], CODE);
	assert.deepEqual([judged.lines, judged.unrunLines], [1, []]);
});

test('a driver that never loads a shared file says nothing of it, and a file none loads is unrun', () => {
	assert.deepEqual(judge([view([1, 2], [1, 2]), view([1, 4], [], false)], CODE).unrunLines, []);
	const judged = judge([view([1, 2], [], false)], CODE);
	assert.deepEqual([judged.unrunLines, judged.unrunFunctions], [[1, 2], [0]]);
});

test('a line that only closes a block is not asked for', () => {
	const text = 'if a then\n\terror()\nelse\n\tb()\nend)\n\t},\nendless()\n';
	assert.deepEqual(judge([view([1, 2, 3, 4, 5, 6, 7], [1, 4])], text).unrunLines, [2, 7]);
});

test('the total adds the files up', () => {
	const file = { lines: 4, functions: 2, unrunLines: [3], unrunFunctions: [] };
	assert.deepEqual(total([file, file]), {
		files: 2,
		lines: 8,
		unrunLines: 2,
		functions: 4,
		unrunFunctions: 0
	});
});

test('the ledger refuses one more unrun line, in a file it knows or not', () => {
	const judged = {
		'a.lua': { unrunLines: [4, 5], unrunFunctions: [] },
		'new.lua': { unrunLines: [], unrunFunctions: [7] }
	};
	const { worse, better } = compare(judged, {
		'a.lua': { lines: 1, functions: 1 },
		'gone.lua': { lines: 3, functions: 0 }
	});
	assert.deepEqual(
		worse.map(({ file, count, measured, admitted }) => [file, count, measured, admitted]),
		[
			['a.lua', 'lines', 2, 1],
			['new.lua', 'functions', 1, 0]
		]
	);
	assert.deepEqual(
		better.map(({ file, count }) => [file, count]),
		[
			['a.lua', 'functions'],
			['gone.lua', 'lines']
		]
	);
});

test('the ledger shrinks and never grows', () => {
	const judged = {
		'a.lua': { unrunLines: [1, 2, 3], unrunFunctions: [] },
		'b.lua': { unrunLines: [], unrunFunctions: [] },
		'new.lua': { unrunLines: [1], unrunFunctions: [] }
	};
	const admitted = {
		'a.lua': { lines: 2, functions: 4 },
		'b.lua': { lines: 1, functions: 0 }
	};
	assert.deepEqual(shrink(judged, admitted), { 'a.lua': { lines: 2, functions: 0 } });
});

test('a reason explains the block its line starts, and one that starts none is refused', () => {
	const text = 'a()\nerror("x")\n\n-- Why.\nreturn 1\nend\nb()\nc()\n';
	const judged = { 'a.lua': { unrunLines: [2, 5, 8], unrunFunctions: [] } };
	const reasons = {
		'a.lua': [
			{ source: 'error("x")', kind: 'unreachable', reason: 'r' },
			{ source: 'return 1', kind: 'machine', reason: 'r' }
		],
		'gone.lua': [{ source: 'a()', kind: 'machine', reason: 'r' }]
	};
	const { open, explained, stale } = explain(judged, reasons, () => text);
	assert.deepEqual(open, [{ file: 'a.lua', block: [8] }]);
	assert.deepEqual(
		explained.map(({ block, kind }) => [block, kind]),
		[[[2, 5], 'unreachable']]
	);
	assert.deepEqual(
		stale.map(({ file, source }) => [file, source]),
		[
			['a.lua', 'return 1'],
			['gone.lua', 'a()']
		]
	);
	const never = { 'a.lua': { unrunLines: [1], unrunFunctions: [0] } };
	assert.deepEqual(explain(never, {}, () => text).open, [{ file: 'a.lua', block: [1] }]);
	const unknown = { 'a.lua': [{ source: 'c()', kind: 'later', reason: 'r' }] };
	assert.throws(() => explain(judged, unknown, () => text), /no known kind/);
});
