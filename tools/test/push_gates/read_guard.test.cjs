// tools/test/push_gates/read_guard.test.cjs

/**
 * ==============================================================================
 * MODULE: Guard Of The Files The JS Checks Read Units
 * DESCRIPTION:
 * A check that reads a file no selection runs it for is refused. These hold what is
 * watched, what is judged and what the refusal says.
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

test('the checkout is this one and the one whose packages it links', (t) => {
	const real = t.mock.method(fs, 'realpathSync', () => path.join('main', 'node_modules'));
	const exists = t.mock.method(fs, 'existsSync', () => true);
	assert.deepEqual(Guard.checkouts(), [REPO_ROOT, 'main']);
	assert.deepEqual(real.mock.calls[0].arguments, [path.join(REPO_ROOT, 'node_modules')]);
	exists.mock.mockImplementation(() => false);
	assert.deepEqual(Guard.checkouts(), [REPO_ROOT]);
});

test('a watched process knows the folders of the repository', () => {
	const environment = Guard.watchedEnvironment('here');
	assert.equal(environment[FOLDER_VARIABLE], 'here');
	assert.equal(environment[ROOTS_VARIABLE], Guard.checkouts().join(path.delimiter));
});

test('Git lists the tracked files, and the others when asked', () => {
	assert.ok(Guard.trackedFiles().has('package.json'));
	assert.equal(Guard.trackedFiles().has(''), false);
	assert.ok(Guard.trackedFiles(['--others', '--cached']).has('package.json'));
	assert.equal(Guard.trackedFiles(['--others']).has('package.json'), false);
	assert.equal(Guard.isRead('a/package.json'), false);
	assert.equal(Guard.isRead('a/package.jsonc'), true);
});

test('only the tracked files that would not run the check are omitted, the first five', () => {
	const files = ['own.cjs', 'package.json', 'untracked', 'known', 'a', 'b', 'c', 'd', 'e', 'f'];
	const asked = [];
	const omitted = (names) =>
		Guard.omittedReads({ id: 'x', args: ['own.cjs'] }, names, {
			tracked: new Set(files.filter((file) => file !== 'untracked')),
			selects: (check, file) => {
				asked.push([check.id, file]);
				return file === 'known';
			}
		});
	assert.deepEqual(omitted(files), ['a', 'b', 'c', 'd', 'e']);
	assert.deepEqual(asked[0], ['x', 'known']);
	assert.equal(asked.length, 6, 'the refusal needs no more');
	assert.deepEqual(omitted(['a']), ['a']);
	assert.deepEqual(omitted(['known']), []);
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
