// tools/test/mutation/tools/mutation-lanes/powershell_lane.test.js

/**
 * ==============================================================================
 * MODULE: PowerShell Lane Runs
 * DESCRIPTION:
 * Which tests judge a mutant of a script, what a mutant's run says, and what is
 * left behind: nothing, in the copies of the script least of all.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import applying from '../../../../mutation/mutants.cjs';
import { openPowerShellLane } from '../../../../mutation/powershell_lane.cjs';
import listing from '../../../../mutation/powershell_mutants.cjs';
import { copyTree, repository } from './lib/repository.js';
import { skip as noShellLane } from './lib/shell-lane.js';

const { applyMutant } = applying;
const { listPowerShellMutants } = listing;
const skip = noShellLane || (spawnSync('pwsh', ['-Version']).status !== 0 && 'needs PowerShell 7');

const SCRIPT = `function Get-Greeting($Name) { if ($Name -ceq 'you') { return 'hello' }; return 'who' }
function Get-Other { 'other' }
`;
const LOAD = ". (Join-Path $PSScriptRoot '../a/greet.ps1')\n";
const TESTS = {
	'tests/test_you.ps1': `${LOAD}if ((Get-Greeting 'you') -cne 'hello') { exit 1 }\n`,
	'tests/test_slow.ps1': `Start-Sleep 1\n. (Join-Path $PSScriptRoot '../b/greet.ps1')\nif ((Get-Greeting 'x') -cne 'who') { exit 1 }\n`,
	'tests/test_reads.ps1': `if ((Get-Item (Join-Path $PSScriptRoot '../a/greet.ps1')).Length -ne ${SCRIPT.length}) { exit 1 }\n`,
	'tests/test_red.ps1': 'exit 1\n'
};

/** A lane over a script tracked twice, and what it printed. */
async function withLane(tests, body, mutated = ['a/greet.ps1']) {
	const files = { 'a/greet.ps1': SCRIPT, 'b/greet.ps1': SCRIPT, ...tests };
	const made = repository(files);
	const root = copyTree(made.source, path.join(made.base, 'w0'));
	const said = [];
	const log = console.log;
	try {
		console.log = (text) => said.push(text);
		const lane = await openPowerShellLane({
			tree: made.source,
			files: Object.keys(files),
			roots: [root],
			tests: (file) => file.startsWith('tests/'),
			mutated,
			each: async (items, job) => {
				for (const item of items) await job(item, 0);
			}
		});
		console.log = log;
		await body({ lane, said, root, ...made });
	} finally {
		console.log = log;
		made.dispose();
	}
}

const PATHS = ['a/greet.ps1', 'b/greet.ps1'];
const mutantOf = (original, replacement) => ({
	...listPowerShellMutants(SCRIPT).find(
		(mutant) => mutant.original === original && mutant.replacement === replacement
	),
	file: PATHS[0],
	paths: PATHS,
	source: SCRIPT
});

/** Writes a mutant to every copy, then judges it, as a run does. */
function judge(lane, root, mutant, tests) {
	for (const file of PATHS) fs.writeFileSync(path.join(root, file), applyMutant(SCRIPT, mutant));
	return lane.judge(0, tests, undefined, mutant);
}

test('only the tests that reach a statement judge it, the quickest first', { skip }, () =>
	withLane(TESTS, ({ lane, said, root, base }) => {
		assert.deepEqual(said, [
			'  red over a script that notes what it runs, left out: tests/test_reads.ps1',
			'  red without any mutant, left out: tests/test_red.ps1'
		]);
		const select = (original, replacement) => lane.select(PATHS, mutantOf(original, replacement));
		assert.deepEqual(select('-ceq', '-cne'), ['tests/test_you.ps1', 'tests/test_slow.ps1']);
		assert.deepEqual(select("'hello'", '$null'), ['tests/test_you.ps1']);
		assert.deepEqual(select("'who'", '$null'), ['tests/test_slow.ps1'], 'reached by its copy');
		assert.deepEqual(select("'other'", '$null'), []);
		for (const file of PATHS)
			assert.equal(fs.readFileSync(path.join(root, file), 'utf8'), SCRIPT, 'restored');
		assert.equal(fs.existsSync(path.join(base, 'w0-reached')), false);
	})
);

test('a test that reads one script still judges the others', { skip }, () => {
	const other = `'other' | Out-Null\n`;
	const reads = `. (Join-Path $PSScriptRoot '../a/greet.ps1')\nif ((Get-Greeting 'you') -cne 'hello') { exit 1 }\nif ((Get-Item (Join-Path $PSScriptRoot '../c/other.ps1')).Length -ne ${other.length}) { exit 1 }\n`;
	return withLane(
		{ 'c/other.ps1': other, 'tests/test_reads.ps1': reads },
		({ lane, said }) => {
			assert.deepEqual(said, []);
			assert.deepEqual(lane.select(PATHS, mutantOf('-ceq', '-cne')), ['tests/test_reads.ps1']);
			assert.deepEqual(lane.select(['c/other.ps1'], { statement: 0 }), []);
		},
		['a/greet.ps1', 'c/other.ps1']
	);
});

test('a mutant is killed twice before it counts, in each copy, and then gone', { skip }, () =>
	withLane({ 'tests/test_slow.ps1': TESTS['tests/test_slow.ps1'] }, async ({ lane, root }) => {
		const tests = ['tests/test_slow.ps1'];
		const run = lane.run.bind(lane);
		const seen = [];
		lane.run = (...args) => {
			seen.push(PATHS.map((file) => fs.readFileSync(path.join(root, file), 'utf8')));
			return run(...args);
		};
		const killed = mutantOf("'who'", '""');
		assert.deepEqual(await judge(lane, root, killed, tests), { state: 'killed', tests });
		const text = applyMutant(SCRIPT, killed);
		assert.deepEqual(seen, [
			[text, text],
			[text, text]
		]);
		for (const file of PATHS) assert.equal(fs.readFileSync(path.join(root, file), 'utf8'), SCRIPT);
		const alive = mutantOf("'hello'", '""');
		assert.deepEqual(await judge(lane, root, alive, tests), { state: 'survived', tests });
	})
);

test('the lane tells which mutants still parse', { skip }, () =>
	withLane({ 'tests/test_you.ps1': TESTS['tests/test_you.ps1'] }, ({ lane }) =>
		assert.deepEqual(lane.loads([SCRIPT, 'if (']), [true, false])
	)
);

test('a lane without a test, or without a green one, is refused', { skip }, async () => {
	await assert.rejects(
		withLane({}, () => {}),
		/the powershell lane selects no test/
	);
	await assert.rejects(
		withLane({ 'tests/test_red.ps1': 'exit 1\n' }, () => {}),
		/no test of the powershell lane is green/
	);
});
