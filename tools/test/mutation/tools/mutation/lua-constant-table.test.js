// tools/test/mutation/tools/mutation/lua-constant-table.test.js

/**
 * ==============================================================================
 * MODULE: Lines of a Table of Constants
 * DESCRIPTION:
 * LuaJIT builds a table of constants in one instruction, at its opening brace:
 * the lines of its rows are never executed by themselves. A mutant of such a row
 * must still be judged by the tests that see the table.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import lua from '../../../../mutation/lua-lane.cjs';
import mutants from '../../../../mutation/mutants.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { write } from '../mutation-lanes/lib/repository.js';

const { LuaLane, openLuaLane } = lua;
const skip =
	(spawnSync('luajit', ['-v']).error && 'needs luajit') ||
	(process.platform === 'win32' && 'the lanes end process groups');
const ROOT = repoPaths.rel('ergoptia.linux');
const MODULE = `${ROOT}/mod.lua`;
const unit = (name) => `${ROOT}/tests/unit/${name}.lua`;

// Farther from its opening brace than a statement is ever looked back for.
const rows = (prefix) =>
	Array.from({ length: 60 }, (_, index) => `\t${prefix}${index} = ${1000 + index},`).join('\n');

const SOURCE = `local M = {}
M.codes = {
${rows('top')}
}
function M.built()
	return {
${rows('inner')}
	}
end
function M.never()
	return {
		unreached = 7001,
	}
end
return M
`;

const RUNNER = `package.path = "./?.lua;" .. package.path
for name in io.lines(arg[1]:match("=(.*)$")) do
	local module = name:gsub("%.lua$", ""):gsub("/", ".")
	print(">>> Loading " .. module)
	if not pcall(require, module) then os.exit(1) end
end
-- The coverage hook publishes what it saw when the runner exits.
os.exit(0)
`;

const TESTS = {
	test_codes: 'assert(require("mod").codes.top59 == 1059)',
	test_built: 'assert(require("mod").built().inner59 == 1059)',
	test_load: 'require("mod")',
	test_apart: 'assert(true)'
};

/** Opens the lane over a driver holding the module above, and runs a body on it. */
async function withLane(body) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-table-')));
	try {
		const files = {
			[`${ROOT}/tests/run.lua`]: RUNNER,
			[MODULE]: SOURCE,
			...Object.fromEntries(Object.entries(TESTS).map(([name, text]) => [unit(name), text]))
		};
		const root = path.join(base, 'w0');
		write(root, files);
		const entries = new Map();
		const lane = await openLuaLane({
			driver: 'linux',
			files: Object.keys(files),
			roots: [root],
			repo: root,
			cache: { get: (key) => entries.get(key), set: (key, value) => entries.set(key, value) },
			tests: () => true,
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		await body(lane, root);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

/** The mutant of one number, as the tool lists it. */
function mutantOf(number) {
	const found = mutants
		.listMutants(SOURCE, 'lua')
		.find((mutant) => mutant.original === number && mutant.replacement !== '');
	assert.ok(found, `no mutant of ${number}`);
	return { ...found, source: SOURCE };
}

const selected = (lane, number) => lane.select([MODULE], mutantOf(number)).sort();

test('a row of a table built at load is judged by every file loading it', { skip }, () =>
	withLane(async (lane, root) => {
		const all = [unit('test_built'), unit('test_codes'), unit('test_load')];
		assert.deepEqual(selected(lane, '1059'), all);
		const mutant = mutantOf('1059');
		write(root, { [MODULE]: mutants.applyMutant(SOURCE, mutant) });
		const verdict = await lane.judge(0, all, undefined, {
			...mutant,
			file: MODULE,
			paths: [MODULE]
		});
		assert.equal(verdict.state, 'killed');
	})
);

test('a row of a table built in a function is judged where the table opens', { skip }, () =>
	withLane((lane) => {
		const rowsOfBuilt = SOURCE.lastIndexOf('1055');
		const mutant = { ...mutantOf('1055'), start: rowsOfBuilt };
		mutant.line = mutant.endLine = SOURCE.slice(0, rowsOfBuilt).split('\n').length;
		assert.deepEqual(lane.select([MODULE], mutant), [unit('test_built')]);
	})
);

test('a row of a table no test builds is judged by the files loading it', { skip }, () =>
	withLane((lane) => {
		assert.deepEqual(selected(lane, '7001'), [
			unit('test_built'),
			unit('test_codes'),
			unit('test_load')
		]);
	})
);

const NESTED = `local t = {
	x = {
		1,
	},
	y = 2,
	z = 3,
	w = 4,
}
`;

/** A lane over planted measures of a file, each a name, a time and the lines it ran. */
function planted(measures) {
	const lane = new LuaLane({ driver: 'linux', files: [], roots: ['/none/w0'], repo: '/none' });
	for (const [name, ms, lines] of measures)
		lane.coverage.set(name, { ms, sets: { 'mod.lua': new Set(lines) } });
	return lane;
}

/** A mutant at a text of the nested table, with the line it starts on. */
function inNested(text) {
	const start = NESTED.indexOf(text);
	const line = NESTED.slice(0, start).split('\n').length;
	return { source: NESTED, start, line, endLine: line };
}

test('the tables around a place are those opened before it and still open', () => {
	const lane = planted([]);
	assert.deepEqual(lane.constructorsOf(inNested('1,')), [2, 1]);
	// A brace starting where the mutant starts is the mutant's own, not a table around it.
	assert.deepEqual(lane.constructorsOf(inNested('{\n\t\t1')), [1]);
	assert.deepEqual(lane.constructorsOf(inNested('y = 2')), [1]);
	const tokens = lane.tokens.get(NESTED);
	lane.constructorsOf(inNested('z = 3'));
	// A source holds many mutants: it is read into tokens once.
	assert.equal(lane.tokens.get(NESTED), tokens);
});

test('the files executing a row of a table outrank those building it', () => {
	const lane = planted([
		['builds', 1, [1, 2]],
		['runs', 2, [3]]
	]);
	assert.deepEqual(lane.select(['mod.lua'], inNested('1,')), ['runs']);
});

test('a table nobody builds is judged by every file loading it, quickest first', () => {
	// None of them ran the lines opening the table; "near" ran a line just above the row.
	const lane = planted([
		['near', 3, [5]],
		['empty', 1, []],
		['far', 1.5, [40]],
		['mid', 2, [41]]
	]);
	assert.deepEqual(lane.select(['mod.lua'], inNested('w = 4')), ['far', 'mid', 'near']);
});
