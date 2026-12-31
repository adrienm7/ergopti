// tools/test/test-merge-check-scans.cjs

/**
 * ==============================================================================
 * TEST MODULE: Merge Of The Record Of What The Checks Read
 * DESCRIPTION:
 * Nearly every merge of dev meets another version of check-scans.json. On 2026-12-27
 * taking one side made each session run hundreds of checks again, 30 to 50 minutes;
 * a merge of the entries one by one ran 32 of them, but ten records then missed files
 * the other side had added, since a side records its checks without those files.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach the scratch repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const Merge = require('../dev/coordinator/merge-check-scans.cjs');
const Scans = require('./lib/check-scans.cjs');
const { recordText } = require('./record-check-scans.cjs');

const TOOL = repoPaths.abs('tools', 'dev', 'coordinator', 'merge-check-scans.cjs');
const RECORD = path.relative(repoPaths.REPO_ROOT, Scans.RECORD).replaceAll(path.sep, '/');

const entry = (source, ...scans) => ({ source, scans });
const recordOf = (known, checks) => ({ description: 'd', known, checks });

// Folders of the repository, since an entry is stale once its folder is gone.
const [CI, DEV, LIB, TESTS] = ['ci', 'dev', 'lib', 'test'].map((name) =>
	repoPaths.rel('tools', name)
);
const OLD = [`${CI}/*.cjs`, `${DEV}/*.cjs`, `${LIB}/*.md`];
const NEW = `${TESTS}/*.cjs`;

// 1/ Check by check: the side that differs from the common version wins, what both
// changed differently has no source and what either read.
const base = recordOf(OLD, {
	same: entry('0', 'a'),
	mine: entry('0', 'a'),
	theirs: entry('0', 'a'),
	both: entry('0', 'a'),
	alike: entry('0', 'a'),
	'gone-here': entry('0', 'a'),
	'gone-there': entry('0', 'a'),
	'gone-and-changed': entry('0', 'a'),
	'changed-and-gone': entry('0', 'a')
});
const ours = recordOf([...OLD, `${TESTS}/*.py`], {
	same: entry('0', 'a'),
	mine: entry('1', 'a', 'b'),
	theirs: entry('0', 'a'),
	both: entry('1', 'b'),
	alike: entry('1', 'c'),
	'gone-there': entry('0', 'a'),
	'gone-and-changed': entry('1', 'b'),
	'new-here': entry('1', 'n')
});
const theirs = recordOf([OLD[0], OLD[1], NEW], {
	same: entry('0', 'a'),
	mine: entry('0', 'a'),
	theirs: entry('2', 'c'),
	both: entry('2', 'c'),
	alike: entry('1', 'c'),
	'gone-here': entry('0', 'a'),
	'changed-and-gone': entry('2', 'c'),
	'new-there': entry('2', 'n')
});
const merged = Merge.mergeRecords(base, ours, theirs, 'blob');
const wait = (was, unseen, ...scans) => ({ source: null, scans, was, unseen });
assert.deepEqual(merged, {
	description: 'd',
	known: [OLD[0], OLD[1], NEW, `${TESTS}/*.py`],
	checks: {
		alike: entry('1', 'c'),
		both: entry(null, 'b', 'c'),
		'gone-and-changed': entry(null, 'b'),
		'changed-and-gone': entry(null, 'c'),
		mine: wait('1', [NEW], 'a', 'b'),
		'new-here': wait('1', [NEW], 'n'),
		'new-there': wait('2', [`${TESTS}/*.py`], 'n'),
		same: entry('0', 'a'),
		theirs: wait('2', [`${TESTS}/*.py`], 'c')
	},
	left: 'blob'
});

// 2/ The next commit of a rebase meets entries that wait: they are not taken for a
// change of the check, and they keep the places of every merge before.
const later = recordOf([...ours.known, `${DEV}/*.md`], {
	...ours.checks,
	theirs: entry('0', 'a'),
	'new-here': entry('3', 'n')
});
const second = Merge.mergeRecords(ours, merged, later, 'version of the branch');
assert.equal(second.left, 'blob', 'the version both sides left first');
assert.deepEqual(second.checks.mine, merged.checks.mine);
assert.deepEqual(second.checks['new-here'], wait('3', [NEW], 'n'));
assert.deepEqual(
	second.checks.theirs,
	wait('2', [`${DEV}/*.md`, `${TESTS}/*.py`], 'c'),
	'what dev recorded never saw the places of two commits'
);

// 3/ The closing step. LISTS names no extension: nothing in its source tells that it
// reads the new place, which is how ten records came to miss files.
const LISTS = "gitPaths(root, ['ls-files', '-z']).forEach(read)";
const SOURCES = {
	everything: LISTS,
	'every-cjs': LISTS,
	named: "readdirSync(folder).filter((name) => name.endsWith('.cjs'))",
	held: LISTS,
	other: LISTS,
	edited: LISTS,
	moved: LISTS,
	beside: LISTS
};
const sourcesOf = ({ id }) => [{ depth: 0, source: SOURCES[id] }];
const hashOf = (id) => Scans.sourceHash(sourcesOf({ id }));
const known = [`${CI}/*.py`, `${DEV}/*.md`, `${LIB}/*.md`, `${DEV}/*.sh`, `${CI}/*.cjs`, NEW];
const pending = (id, ...scans) => wait(hashOf(id), [NEW], ...scans);
const ADDED = `${LIB}/planted-added.md`;
const NEIGHBOURS = [`${LIB}/planted-a.md`, `${LIB}/planted-b.md`];
const settled = Merge.settle(
	{
		...recordOf(known, {
			everything: pending('everything', `${CI}/*.py`, `${DEV}/*.md`, `${LIB}/*.md`),
			'every-cjs': pending('every-cjs', `${CI}/*.cjs`),
			named: pending('named', `${LIB}/planted-a.md`),
			held: pending('held', NEW),
			other: pending('other', `${DEV}/*.sh`),
			edited: wait('another source', [NEW], `${DEV}/*.sh`),
			moved: pending('moved', `${DEV}/planted-gone/*.sh`),
			beside: pending('beside', ...NEIGHBOURS),
			both: entry(null, 'a'),
			untouched: entry('0', 'a'),
			gone: wait('0', [NEW], 'a')
		}),
		left: 'blob'
	},
	Object.keys(SOURCES).map((id) => ({ id })),
	{ addedModules: () => [], beside: new Map([[ADDED, NEIGHBOURS]]) },
	sourcesOf
);
const isRedone = (id) => settled.checks[id].source === null;
assert.ok(isRedone('everything'), 'it reads most places: it reads the new one');
assert.ok(isRedone('every-cjs'), 'it reads each .cjs there was');
assert.ok(isRedone('named'), 'its source lists folders and names .cjs');
assert.ok(isRedone('edited'), 'the merge changed the check itself');
assert.ok(isRedone('moved'), 'a folder it read is gone');
assert.ok(isRedone('both') && isRedone('gone'));
assert.deepEqual(settled.checks.held, entry(hashOf('held'), NEW), 'its entry covers the place');
assert.deepEqual(settled.checks.other, entry(hashOf('other'), `${DEV}/*.sh`), 'it reads no such');
assert.deepEqual(settled.checks.untouched, entry('0', 'a'));
assert.deepEqual(
	settled.checks.beside.scans.map((scan) => repoPaths.expand(scan)).sort(),
	[...NEIGHBOURS, ADDED].sort(),
	'a file added beside those it reads one by one'
);
assert.ok(Merge.isWaiting(merged) && !Merge.isWaiting(settled));

// 4/ Git itself, over a rebase of two commits. As text the two versions meet on no
// line, and the merge says nothing of the place the branch never saw.
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'merge-check-scans-'));
try {
	const git = (...args) => {
		const run = spawnSync('git', args, { cwd: scratch, encoding: 'utf8' });
		assert.equal(run.status, 0, `git ${args.join(' ')}: ${run.stdout}${run.stderr}`);
		return run.stdout.trim();
	};
	const file = path.join(scratch, RECORD);
	const commit = (record, subject) => {
		fs.writeFileSync(file, recordText(record));
		git('add', '-A');
		git('commit', '-q', '-m', subject);
	};
	const changed = (record, places, checks) =>
		recordOf([...record.known, ...places].sort(), { ...record.checks, ...checks });
	const names = Array.from({ length: 20 }, (_, index) => `check-${10 + index}`);
	const first = recordOf(OLD, Object.fromEntries(names.map((id) => [id, entry('0', id)])));
	const branch = [changed(first, [], { 'check-12': entry('1', 'x') })];
	branch.push(changed(branch[0], [], { 'check-12': entry('2', 'y'), 'check-28': entry('1', 'z') }));

	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(path.join(scratch, '.gitattributes'), `${RECORD} merge=${Merge.DRIVER}\n`);
	git('init', '-q', '-b', 'trunk');
	git('config', 'user.name', 'Test');
	git('config', 'user.email', 'test@example.invalid');
	git('config', 'commit.gpgsign', 'false');
	commit(first, 'first');
	const blob = git('rev-parse', `HEAD:${RECORD}`);
	git('checkout', '-q', '-b', 'branch');
	branch.forEach((record, index) => commit(record, `branch ${index}`));
	git('checkout', '-q', 'trunk');
	commit(changed(first, [NEW], { 'check-20': entry('9', 'dev') }), 'trunk');

	const rebased = (name) => {
		git('checkout', '-q', '-b', name, 'branch');
		git('rebase', '-q', 'trunk');
		return JSON.parse(fs.readFileSync(file, 'utf8'));
	};
	const asText = rebased('as-text');
	assert.deepEqual(asText.checks['check-12'], entry('2', 'y'), 'a silent merge');
	assert.ok(!Merge.isWaiting(asText));

	const program = [process.execPath, TOOL].map((part) => `"${part.replaceAll('\\', '/')}"`);
	git('config', `merge.${Merge.DRIVER}.driver`, `${program.join(' ')} --driver %O %A %B`);
	const driven = rebased('driven');
	assert.deepEqual(driven.known, [...OLD, NEW].sort());
	assert.deepEqual(driven.checks['check-12'], wait('2', [NEW], 'y'));
	assert.deepEqual(driven.checks['check-28'], wait('1', [NEW], 'z'));
	assert.deepEqual(driven.checks['check-20'], wait('9', [], 'dev'));
	assert.deepEqual(driven.checks['check-11'], entry('0', 'check-11'));
	assert.equal(driven.left, blob, 'the version both sides left, over both commits');

	// Two branches that each merged the other have two common versions. Git merges those
	// first, and as text what they changed differently stays marked in the common version.
	const crossed = (name, driver) => {
		if (driver) git('config', `merge.${Merge.DRIVER}.driver`, driver);
		else git('config', '--unset', `merge.${Merge.DRIVER}.driver`);
		const [one, two] = [`${name}-one`, `${name}-two`];
		const [ONE, TWO, LATER] = ['py', 'sh', 'json'].map((kind) => `${TESTS}/*.${kind}`);
		const start = { 'check-12': entry('0', 'check-12') };
		const at = (places, checks) => changed(first, places, { ...start, ...checks });
		git('checkout', '-q', '-b', one, blobCommit);
		commit(at([ONE], { 'check-12': entry('1', 'x'), 'check-14': entry('1', 'x') }), one);
		git('checkout', '-q', '-b', two, blobCommit);
		commit(at([TWO], { 'check-12': entry('2', 'y'), 'check-14': entry('2', 'y') }), two);
		const heads = [git('rev-parse', one), git('rev-parse', two)];
		const join = (branch, other, checks, places = []) => {
			git('checkout', '-q', branch);
			spawnSync('git', ['merge', '-q', other], { cwd: scratch });
			commit(at([ONE, TWO, ...places], checks), `${branch} joined`);
		};
		const agreed = { 'check-14': entry('3', 'x', 'y') };
		join(one, heads[1], { ...agreed, 'check-12': entry('3', 'x') });
		join(two, heads[0], { ...agreed, 'check-12': entry('4', 'y'), 'check-20': entry('4', 'z') }, [
			LATER
		]);
		const status = spawnSync('git', ['merge', '-q', one], { cwd: scratch }).status;
		return { status, ONE, TWO, LATER };
	};
	const blobCommit = git('log', '--format=%H', `--find-object=${blob}`, 'trunk').split('\n').pop();
	const expected = ({ ONE, TWO, LATER }, { left, known: places, checks }) => {
		assert.deepEqual(places, [...OLD, ONE, TWO, LATER].sort());
		assert.deepEqual(checks['check-12'], entry(null, 'x', 'y'), 'both changed it again');
		assert.deepEqual(checks['check-14'], entry('3', 'x', 'y'), 'both agree on it');
		assert.deepEqual(checks['check-20'], wait('4', [], 'z'), 'one side alone changed it');
		assert.deepEqual(checks['check-11'], entry('0', 'check-11'));
		return left;
	};

	const torn = crossed('torn', null);
	assert.notEqual(torn.status, 0, 'as text, Git stops');
	const [marked, mine, other] = [1, 2, 3].map((stage) => git('show', `:${stage}:${RECORD}`));
	assert.match(marked, /^<{7,} /m, 'the common version Git made holds conflict marks');
	const common = Merge.readCommon(marked);
	assert.deepEqual(Object.keys(common.checks).length, names.length - 2, 'less the two in conflict');
	expected(torn, Merge.mergeRecords(common, JSON.parse(mine), JSON.parse(other), 'x'));
	assert.deepEqual(Merge.readCommon(mine), JSON.parse(mine), 'one without marks is read as it is');
	git('merge', '--abort');

	const whole = crossed('whole', `${program.join(' ')} --driver %O %A %B`);
	assert.equal(whole.status, 0, 'with the driver, Git does not stop');
	assert.equal(
		expected(whole, JSON.parse(fs.readFileSync(file, 'utf8'))),
		blob,
		'what both sides left is older than the two common versions'
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// 5/ This repository: Git knows the driver by its name, and no merge is left open.
const attribute = spawnSync('git', ['check-attr', 'merge', '--', RECORD], {
	cwd: repoPaths.REPO_ROOT,
	encoding: 'utf8'
});
assert.equal(attribute.stdout.trim(), `${RECORD}: merge: ${Merge.DRIVER}`);
assert.ok(!Merge.isWaiting(Scans.readRecord()), 'run npm run merge:check-scans');

console.log('[OK] The record of what the checks read is merged check by check.');
