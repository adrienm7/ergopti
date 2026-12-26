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
const { killStates } = require('../../mutation/ahk-kill-state.cjs');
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
		killStates(
			new Map([
				['run_all.ahk', 'RunTests()\n'],
				[raw, `Test("t", () => ${body})\n`],
				['unit/test_beside.ahk', 'Helper() {\n}\n']
			]),
			'run_all.ahk',
			[],
			new Map()
		)(raw);
	assert.equal(stateWith('Helper()'), stateWith('Helper()'));
	assert.notEqual(stateWith('Helper()'), stateWith('Other()'));
}

/** Runs every case. */
function checkModuleTests() {
	const kept = keptTest();
	checkCoverage(kept);
	checkBatch(kept);
	checkState(kept);
}

module.exports = { checkModuleTests };
