// tools/test/push_gates/read_guard.test.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of The Files The JS Checks Read Units
 * DESCRIPTION:
 * The guard of the check runner asks the record of this repository, then its planner.
 * ==============================================================================
 */

'use strict';

require('../lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const Scans = require('../lib/check-scans.cjs');
const Guard = require('../lib/read-guard.cjs');
const { FOLDER_VARIABLE, ROOTS_VARIABLE } = require('../../optitest/src/watch.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const PLANNER = require.resolve('../verify-change.cjs');
// Two tracked files that no script of this folder reads.
const HERE = 'package-lock.json';
const OTHER = '.node-version';

/** A folder that goes with its test. */
function folder(t) {
	const own = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-guard-')));
	t.after(() => fs.rmSync(own, { recursive: true, force: true }));
	return own;
}

/** A planner whose selection is this one, for the guard that asks it late. */
function planner(t, select) {
	require.cache[PLANNER] = { id: PLANNER, loaded: true, exports: { changeCheckIds: select } };
	t.after(() => delete require.cache[PLANNER]);
}

test('a watched process knows the folders of the repository', () => {
	const environment = Guard.watchedEnvironment('here');
	assert.equal(environment[FOLDER_VARIABLE], 'here');
	assert.equal(environment[ROOTS_VARIABLE], Guard.checkouts().join(path.delimiter));
});

test('Git lists the files of this repository', () => {
	assert.ok(Guard.trackedFiles().has('package.json'));
	assert.equal(Guard.trackedFiles(['--others']).has('package.json'), false);
});

test('a guard judges on Linux alone, where the record is made', () => {
	assert.equal(Guard.createReadGuard('x', 'win32'), null);
	assert.equal(Guard.createReadGuard('x', 'darwin'), null);
	assert.equal(Guard.createReadGuard('x') === null, process.platform !== 'linux');
});

test('a check is refused for a read neither its record nor the planner knows', (t) => {
	const own = folder(t);
	t.mock.method(Scans, 'isRecordedRead', (id, file) => id === 'recorded' && file === HERE);
	const asked = [];
	planner(t, (files, changedText) => {
		asked.push([files, changedText()]);
		return new Set(['planned']);
	});
	const guard = Guard.createReadGuard(own, 'linux');
	/** What the guard says of a check that read these files. */
	const refused = (check, ...files) => {
		const environment = guard.environment(check);
		assert.equal(environment[FOLDER_VARIABLE], path.join(own, 'reads', check.id));
		assert.equal(environment.PATH, process.env.PATH);
		fs.writeFileSync(path.join(environment[FOLDER_VARIABLE], '1.json'), JSON.stringify(files));
		return guard.refusalOf(check);
	};
	const check = (id, rest = {}) => ({ id, args: [], ...rest });
	assert.equal(refused(check('recorded'), HERE), null);
	assert.deepEqual(asked, [], 'the record answers first');
	assert.equal(refused(check('planned'), HERE), null);
	assert.equal(
		refused(check('blind'), HERE, 'package.json', 'untracked/file', OTHER),
		[
			'blind read files whose change would not run it:',
			`  ${HERE}`,
			`  ${OTHER}`,
			'Its record of what it reads is incomplete. Run: npm run record:check-scans -- blind'
		].join('\n')
	);
	assert.deepEqual(asked, [
		[[HERE], ''],
		[[OTHER], '']
	]);
	assert.equal(refused(check('always', { always: true }), OTHER), null);
	assert.deepEqual(fs.readdirSync(path.join(own, 'reads')), ['always'], 'a judged list goes');
});
