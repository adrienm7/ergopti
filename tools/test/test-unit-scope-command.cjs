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
const UnitScope = require('../ci/scope/unit-scope.cjs');

let checks = 0;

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
		files: ['tests/a.lua', 'tests/b.lua']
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
		assert.equal(fs.readFileSync(list, 'utf8'), 'tests/a.lua\ntests/b.lua\n');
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
