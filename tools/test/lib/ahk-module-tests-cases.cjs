// tools/test/lib/ahk-module-tests-cases.cjs

/**
 * ==============================================================================
 * MODULE: Tests Kept Beside Their Module, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the AutoHotkey lane for the tests a
 * module keeps in its own folder: the suite reports them under the name they would
 * have in the driver, and the lane has to find the tracked file again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { runnerPath, testFolders } = require('../../lib/drivers/driver-tests.cjs');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const { BatchJudge } = require('../../mutation/ahk-batch.cjs');
const { Coverage } = require('../../mutation/ahk-coverage.cjs');
const { readKillStates } = require('../../mutation/ahk-kill-state.cjs');
const { AhkLane } = require('../../mutation/ahk-lane.cjs');
const { holds } = require('../../mutation/verdicts.cjs');
const { parts } = require('./ahk-fitness-cases.cjs');

const SUITE = path.posix.join(rel('ergoptia.windows'), 'tests');

/** One tracked test a module keeps, with its path from the suite and its name there. */
function keptTest() {
	const folder = testFolders().find((name) => name.endsWith('/windows/unit'));
	const test = fs
		.readdirSync(path.join(REPO_ROOT, folder), { recursive: true })
		.find((name) => /(?:^|[\\/])test_[^\\/]+\.ahk$/.test(name));
	const file = `${folder}/${test.split(path.sep).join('/')}`;
	const from = (at) => path.posix.relative(SUITE, at);
	return { file, raw: from(file), name: from(runnerPath(file)) };
}

/** Its coverage is kept under its tracked file, with what it enters as it loads. */
function checkCoverage({ file, raw, name }) {
	const coverage = new Coverage({ suite: SUITE });
	const reached = { tests: new Map([[1, [4]]]), files: new Map([[raw, [7]]]) };
	const [settled] = coverage.settle([{ file: name, test: 't', status: 'pass', ms: 3 }], reached);
	assert.deepEqual(settled, { file, test: 't', ms: 3, reached: [4, 7] });
	const said = [];
	const { log } = console;
	console.log = (line) => said.push(line);
	try {
		coverage.noteFailing({ file: name, test: 't', detail: 'why' });
	} finally {
		console.log = log;
	}
	assert.deepEqual([...coverage.failing.keys()], [file]);
	assert.equal(said.length, 1);
}

/** A batch includes the tracked file and asks for the test by the name the suite gives it. */
function checkBatch({ file, raw, name }) {
	const batches = new BatchJudge(parts([], SUITE));
	const listed = batches.listed({ file, test: 't', ms: 3 });
	assert.deepEqual(listed, { file: raw, name, test: 't', ms: 3 });
	assert.match(name, /^unit\//);
	assert.notEqual(raw, name);
}

/** A kill depends on it as on any other test, and it is no part of the driver. */
function checkState({ raw }) {
	const stateWith = (body) =>
		readKillStates(
			new Map([
				['run_all.ahk', 'RunTests()\n'],
				[raw, `Test("t", () => ${body})\n`],
				['unit/test_beside.ahk', 'Helper() {\n}\n']
			]),
			'run_all.ahk',
			[],
			new Map()
		).state(raw);
	assert.equal(stateWith('Helper()'), stateWith('Helper()'));
	assert.notEqual(stateWith('Helper()'), stateWith('Other()'));
}

/** What was kept of a test before its module took it still holds: it is the same test. */
async function checkMoved({ file }) {
	const before = runnerPath(file);
	assert.notEqual(before, file);
	const lane = new AhkLane({
		suite: SUITE,
		hashes: new Map([[file, 'wide']]),
		killStates: (at) => (at === file ? 'narrow' : 'another'),
		cache: { get: () => undefined }
	});
	const known = (state) => ({ state: 'killed', tests: [[before, state]] });
	const holdsNow = (verdict) =>
		holds(
			verdict,
			[file],
			() => 'wide',
			(at) => lane.killStateOf(at)
		);
	assert.equal(holdsNow(known('narrow')), true, 'its kill');
	assert.equal(holdsNow(known('changed')), false, 'unless it changed on the way');
	assert.equal(lane.killStateOf(`${before}.gone`), undefined);
	lane.hashes.set(before, 'wide');
	assert.equal(lane.killStateOf(before), 'another', 'one the driver has too is its own');
	lane.hashes.delete(before);

	const kept = new Map();
	const measure = async (at) => {
		const coverage = new Coverage({
			cache: { get: (key) => kept.get(key), set: (key, value) => kept.set(key, value) },
			hashes: { get: () => 'wide' },
			killStates: () => 'narrow'
		});
		let measured = 0;
		coverage.fill = async (left, _sources, keep) => {
			measured = left.length;
			for (const one of left) keep(one, [{ file: one, test: 't', ms: 1, reached: [1] }], []);
		};
		const source = {
			source: 'F() {\n}\n',
			functions: [{ name: 'F', start: 0, end: 7 }],
			ids: [1],
			paths: []
		};
		await coverage.measure([at], new Map([['f.ahk', source]]), ['f.ahk']);
		return { measured, file: coverage.tests.get(1)[0].file };
	};
	assert.deepEqual(await measure(before), { measured: 1, file: before });
	assert.deepEqual(
		await measure(file),
		{ measured: 0, file },
		'and its coverage, under its new place'
	);
}

/** Runs every case. */
async function checkModuleTests() {
	const kept = keptTest();
	checkCoverage(kept);
	checkBatch(kept);
	checkState(kept);
	await checkMoved(kept);
}

module.exports = { checkModuleTests };
