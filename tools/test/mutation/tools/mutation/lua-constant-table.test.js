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

const { openLuaLane } = lua;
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
		const verdict = await lane.judge(0, all, undefined, { ...mutant, file: MODULE });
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
