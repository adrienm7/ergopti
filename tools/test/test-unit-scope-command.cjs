// tools/test/test-unit-scope-command.cjs

/**
 * ==============================================================================
 * MODULE: Unit Test Scope Command Tests
 * DESCRIPTION:
 * A lane's Unit job hands the scope it received to unit-scope.cjs, row by row,
 * and obeys what it answers. These prove the answers, and the refusal of every
 * malformed input, through the module and its command line.
 *
 * ROOT CAUSE ENCODED:
 * A row the answer leaves out runs no test and still passes its job, and the
 * command line that gives the answer had no test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('#paths');
const UnitScope = require('../ci/scope/unit-scope.cjs');
const Features = require('./lib/change-features.cjs');
const { trackedUnder } = require('../lib/drivers/driver-files.cjs');

const { REPO_ROOT } = repoPaths;

let checks = 0;

/** A test of the Integration stage: no Unit row runs it. */
const INTEGRATION = 'tests/unit/core/lifecycle/test_native_timer.lua';

/** The first test of a row, as the scope lists it. */
function ownTest(lane, row) {
	const groups = UnitScope.driverGroups(lane);
	const file = trackedUnder([Features.APP_ROOT]).find(
		(one) => Features.isRunnableTest(one, lane) && UnitScope.rowOf(lane, one, groups) === row
	);
	return UnitScope.listedPath(lane, file);
}

/** What a runner keeps of a list in one of its groups, by its own code or, for AutoHotkey, its own table. */
function replayed(lane, row, list) {
	if (lane === 'windows') {
		const groups = UnitScope.driverGroups(lane);
		const group = (file) => groups.find(({ pattern }) => pattern.test(file.toLowerCase())).name;
		const listed = fs.readFileSync(list, 'utf8').trim().split('\n');
		assert.deepEqual([...new Set(listed.map(group))], [row]);
		return listed;
	}
	const driver = repoPaths.expand(`{ergoptia.${lane}}`);
	const common = repoPaths.expand('{ergoptia.shared}');
	const inventory = trackedUnder([Features.APP_ROOT])
		.filter((file) => Features.isRunnableTest(file, lane))
		.map((file) =>
			UnitScope.listedPath(lane, file)
				.replace(/\.lua$/, '')
				.replaceAll('/', '.')
		);
	const script = `
package.path = "${driver}/?.lua;${common}/?.lua;" .. package.path
local names = {}
for name in io.lines() do names[#names + 1] = name end
local group = require("tests.support.module_groups").select(names, "${row}")
local select = dofile("${common}/tests/lua/core/runner_files.lua").select
for _, name in ipairs(select(group, "${list}")) do print(name) end`;
	const run = spawnSync('lua5.4', ['-e', script], {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		input: inventory.join('\n')
	});
	assert.equal(run.status, 0, run.stderr);
	return run.stdout
		.trim()
		.split('\n')
		.map((name) => `${name.replaceAll('.', '/')}.lua`);
}

// Rows decided apart: every row whole is the complete scope.
{
	const every = UnitScope.everyRow('linux');
	const whole = UnitScope.composed('linux', [...every], [], []);
	assert.deepEqual(whole, {
		mode: 'full',
		reason: undefined,
		rows: every,
		whole: [],
		files: []
	});
	assert.deepEqual(UnitScope.composed('linux', ['ui'], ['meta'], ['f']), {
		mode: 'scoped',
		rows: ['meta', 'ui'],
		whole: ['ui'],
		files: ['f']
	});
	checks++;
}

// Each malformed lane input is refused for what is wrong in it.
{
	const rows = UnitScope.everyRow('linux');
	const full = { mode: 'full', rows, whole: [], files: [] };
	const narrow = { mode: 'scoped', rows: ['input'], whole: [], files: [] };
	const read = (value) => () => UnitScope.readInput('linux', JSON.stringify(value));
	for (const value of [null, [], 7, 'full']) {
		assert.throws(read(value), { message: 'The Unit scope input is not an object.' });
	}
	assert.throws(read({ ...narrow, rows: ['nothing'] }), /unknown or repeated row/);
	const listed = 'A full Unit scope lists every row and no file.';
	for (const wrong of [{ files: ['a.lua'] }, { whole: ['ui'] }, { rows: ['ui'] }]) {
		assert.throws(read({ ...full, ...wrong }), { message: listed });
	}
	for (const file of [7, 'a b.lua', '/a.lua', 'a/../b.lua']) {
		assert.throws(read({ ...narrow, files: [file] }), {
			message: 'The Unit scope input lists an invalid file: ' + file
		});
	}
	assert.deepEqual(read(full)(), full);
	checks++;
}

// A scope of two groups, replayed through each runner: a row receives its own files alone.
// Every row received them all, and the Lua runners refuse a file of another group: the
// first narrowed run of dev with two rows ended with exit 2 (2026-12-31).
{
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'unit-replay-'));
	const list = path.join(folder, 'files.txt');
	try {
		for (const lane of ['windows', 'macos', 'linux']) {
			const files = ['meta', 'ui'].map((row) => ownTest(lane, row));
			const text = JSON.stringify({ mode: 'scoped', rows: ['meta', 'ui'], whole: [], files });
			for (const [index, row] of ['meta', 'ui'].entries()) {
				const decision = UnitScope.rowDecision(lane, row, text, list);
				assert.equal(decision.files, list);
				assert.deepEqual(replayed(lane, row, list), [files[index]], `${lane} ${row}`);
			}
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
	const scope = (rows, files, whole = []) => JSON.stringify({ mode: 'scoped', rows, whole, files });
	const decide = (text) => () => UnitScope.rowDecision('linux', 'meta', text, list);
	const [meta, ui] = ['meta', 'ui'].map((row) => ownTest('linux', row));
	assert.throws(decide(scope(['meta'], [meta, ui])), {
		message: `No Unit row of the scope runs the listed file ${ui}.`
	});
	assert.throws(decide(scope(['meta'], [meta, INTEGRATION])), {
		message: `No Unit row of the scope runs the listed file ${INTEGRATION}.`
	});
	// Without a file its runner would run the complete group, and nobody would know.
	assert.throws(decide(scope(['meta', 'ui'], [ui])), {
		message: 'The Unit scope lists no file for the row meta.'
	});
	checks++;
}

// The command line a lane's Unit job runs.
{
	const folder = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'unit-scope-'));
	const list = path.join(folder, 'files.txt');
	const script = path.join(__dirname, '..', 'ci', 'scope/unit-scope.cjs');
	const run = (args, input) => {
		const env = { ...process.env, UNIT_SCOPE: input };
		if (input === undefined) delete env.UNIT_SCOPE;
		return spawnSync(process.execPath, [script, ...args], {
			encoding: 'utf8',
			env
		});
	};
	const outcome = (result) => [result.status, result.stdout, result.stderr];
	const input = JSON.stringify({
		mode: 'scoped',
		rows: ['input', 'ui'],
		whole: ['ui'],
		files: ['tests/unit/shortcuts/test_a.lua', 'tests/unit/shortcuts/test_b.lua']
	});
	try {
		for (const lane of ['windows', 'macos', 'linux']) {
			assert.deepEqual(outcome(run(['rows', lane])), [
				0,
				JSON.stringify(UnitScope.everyRow(lane)) + '\n',
				''
			]);
		}
		const notice = (row, reason) => `::notice::Unit row ${row}: ${reason}.\n`;
		assert.deepEqual(outcome(run(['row', 'linux', 'input', list], input)), [
			0,
			`run=true\nfiles=${list}\n`,
			notice('input', 'the change impact plan runs 2 listed test file(s) in input')
		]);
		assert.equal(
			fs.readFileSync(list, 'utf8'),
			'tests/unit/shortcuts/test_a.lua\ntests/unit/shortcuts/test_b.lua\n'
		);
		assert.deepEqual(outcome(run(['row', 'linux', 'ui', list], input)), [
			0,
			'run=true\nfiles=\n',
			notice('ui', 'the complete ui group runs')
		]);
		assert.deepEqual(outcome(run(['row', 'linux', 'meta', list], input)), [
			0,
			'run=false\nfiles=\n',
			notice('meta', 'the change impact plan left meta out: none of its tests covers the change')
		]);
		const whole = JSON.stringify({
			mode: 'full',
			rows: UnitScope.everyRow('macos'),
			whole: [],
			files: []
		});
		const row = UnitScope.everyRow('macos')[0];
		assert.deepEqual(outcome(run(['row', 'macos', row, list], whole)), [
			0,
			'run=true\nfiles=\n',
			notice(row, `the complete ${row} group runs`)
		]);
		const windows = run(['row', 'windows', 'core', list], '{}');
		assert.equal(windows.status, 1);
		assert.match(windows.stderr, /^The Unit scope input has unknown or missing keys\./);
		assert.match(run(['row', 'linux', 'meta', list]).stderr, /end of JSON input/);
		for (const args of [
			[],
			['rows'],
			['rows', 'bsd'],
			['rows', 'linux', 'meta'],
			['row', 'bsd', 'meta', list],
			['row', 'linux', 'meta'],
			['other', 'linux', 'meta', list]
		]) {
			const refused = run(args, input);
			assert.equal(refused.status, 1, args.join(' '));
			assert.equal(refused.stdout, '');
			assert.match(refused.stderr, /^Usage: node \S*unit-scope\.cjs rows <lane> \| row/);
		}
		checks++;
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

console.log(`Unit test scope command: ${checks} checks passed.`);
