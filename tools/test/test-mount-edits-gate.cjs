// tools/test/test-mount-edits-gate.cjs

/**
 * ==============================================================================
 * MODULE: Mount Edit Gate Test
 * DESCRIPTION:
 * Root cause this pins: an edit of a module mount without its package file was
 * accepted by the commit hook (alone, it staged only generated files; beside a
 * package file, the regeneration undid it) and by a cherry-pick, which runs no
 * hook, then vanished from the final tree at the next generation. The test
 * replays each case in a scratch repository and proves
 * check-mount-edits.cjs refuses it, names the back-port tool, and
 * accepts the sound commits: an edit made in the package, an edit carried over
 * later in the range, a file that was no mount at its commit. It also checks
 * that the hook runs the gate before the regeneration and verify-change over
 * the pushed range.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const { matching } = require('../lib/path_pattern.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { mountList, writeMounts } = require('../build/mounts/build-module-mounts.cjs');
const {
	stagedMismatches,
	stagedBase,
	rangeMismatches,
	refusal,
	run
} = require('../lint/check-mount-edits.cjs');

/** What the command prints and returns. */
function said(argv, root) {
	const lines = [];
	const { error } = console;
	console.error = (line) => lines.push(line);
	try {
		return { code: run(argv, { root, mounts: MOUNTS }), lines };
	} finally {
		console.error = error;
	}
}

const MANIFEST = {
	schema: 1,
	roots: { app: 'app', pkg: 'pkg' },
	anchors: {},
	mounts: [
		{ to: '{app}/engine', from: ['{pkg}/src/common'] },
		{ to: '{app}/engine/made.lua', from: ['{pkg}/_generated/made.lua'], generated: true },
		{ to: '{app}/data', from: ['{pkg}/catalog', '{pkg}/src/windows/data'] }
	]
};
const MOUNTS = mountList(MANIFEST);

const files = (list) => list.map(({ file, source }) => [file, source]);

/**
 * Commits an ordinary folder, then its move into a package.
 * @param {object} repository The scratch repository.
 * @returns {string} The commit of the move.
 */
function commitMove({ root, write, commit }) {
	// Before the move, app/engine is an ordinary folder a commit may edit.
	write(repoPaths.MANIFEST_REL, JSON.stringify({ ...MANIFEST, mounts: [] }));
	write('app/engine/core.lua', 'zero\n');
	const start = commit('before the move');
	write('app/engine/core.lua', 'one\n');
	commit('an edit before the move');
	write(repoPaths.MANIFEST_REL, JSON.stringify(MANIFEST));
	write('pkg/src/common/core.lua', 'one\n');
	write('pkg/_generated/made.lua', 'made\n');
	write('pkg/catalog/list.json', '{}\n');
	write('pkg/src/windows/data/list.ahk', '; list\n');
	writeMounts(root, MOUNTS);
	const moved = commit('the move');
	assert.deepEqual(rangeMismatches(root, `${start}..HEAD`), [], 'sound history');
	return moved;
}

/** Commits an image, then an edit of its copy only, whose commit is returned. */
function commitImage({ root, write, commit }) {
	write('pkg/catalog/icon.png', 'a\0');
	writeMounts(root, MOUNTS);
	commit('an image');
	write('app/data/icon.png', 'b\0');
	return commit('edit its copy');
}

withScratchRepository((repository) => {
	const { root, git, write, remove } = repository;
	commitMove(repository);

	// Staged: an edit, a new file and a deletion made in the mount only.
	write('app/engine/core.lua', 'two\n');
	write('app/data/new.json', '{}\n');
	remove('app/data/list.ahk');
	git('add', '-A');
	assert.deepEqual(files(stagedMismatches(root, MOUNTS)), [
		['app/data/list.ahk', 'pkg/src/windows/data/list.ahk'],
		['app/data/new.json', 'pkg/catalog/new.json'],
		['app/engine/core.lua', 'pkg/src/common/core.lua']
	]);
	git('reset', '-q', '--hard');

	// Staged: the package and its regenerated mount agree.
	write('pkg/src/common/core.lua', 'two\n');
	write('pkg/_generated/made.lua', 'made again\n');
	writeMounts(root, MOUNTS);
	git('add', '-A');
	assert.deepEqual(stagedMismatches(root, MOUNTS), []);
	git('reset', '-q', '--hard');
});

withScratchRepository((repository) => {
	const { root, git, write, commit } = repository;
	const moved = commitMove(repository);

	// A branch born before the move edits the old path; its commit cherry-picks cleanly.
	git('checkout', '-q', '-b', 'older', `${moved}^`);
	write('app/engine/core.lua', 'one\nadded by the older branch\n');
	const older = commit('an edit on an older branch');
	git('checkout', '-q', '-b', 'integration', moved);
	git('cherry-pick', older);
	const picked = git('rev-parse', 'HEAD');
	const lost = [['app/engine/core.lua', 'pkg/src/common/core.lua']];
	// The pick ran no hook: amending it, or any commit after it, is refused, since the
	// regeneration of that commit would undo the picked edit without a word.
	assert.deepEqual(files(stagedMismatches(root, MOUNTS)), lost);
	const base = stagedBase(root, stagedMismatches(root, MOUNTS));
	assert.equal(
		git('rev-parse', base),
		moved,
		'the back-port compares with the tree before the pick'
	);
	write('pkg/catalog/other.json', '{}\n');
	git('add', 'pkg');
	assert.ok(files(stagedMismatches(root, MOUNTS)).some(([file]) => file === lost[0][0]));
	git('reset', '-q', '--hard');
	assert.deepEqual(files(rangeMismatches(root, `${moved}..HEAD`)), lost);
	// The regeneration makes the final tree sound and the loss invisible in it.
	writeMounts(root, MOUNTS);
	commit('regenerate');
	const [found] = rangeMismatches(root, `${moved}..HEAD`);
	assert.equal(found.commit, picked, 'the commit that lost its edit is named');
	assert.match(refusal([found], 'x').join('\n'), /backport-mount-edits\.cjs --base=x/);
	// Another edit of the package file, as a folder move makes, carries nothing over.
	write('pkg/src/common/core.lua', 'one\nan edit of its own\n');
	writeMounts(root, MOUNTS);
	commit('change the package file for another reason');
	assert.deepEqual(files(rangeMismatches(root, `${moved}..HEAD`)), lost);
	write('pkg/src/common/core.lua', 'one\n');
	writeMounts(root, MOUNTS);
	commit('and back');
	// Carried over later in the range: nothing is lost.
	write('pkg/src/common/core.lua', 'one\nadded by the older branch\n');
	writeMounts(root, MOUNTS);
	commit('carry it over');
	assert.deepEqual(rangeMismatches(root, `${moved}..HEAD`), []);
	// One commit edits both files, the copy laid out otherwise: the edit is in the package.
	const carried = git('rev-parse', 'HEAD');
	write('pkg/src/common/core.lua', 'one\nf(a, b)\n');
	write('app/engine/core.lua', 'one\nf(\n\ta, b)\n');
	commit('edit both, laid out apart');
	assert.deepEqual(rangeMismatches(root, `${carried}..HEAD`), []);
	// The same difference made in the copy alone is an edit nothing carries over.
	write('app/engine/core.lua', 'one\nf(\n\ta,\n\tb)\n');
	const alone = commit('lay the copy out again');
	assert.deepEqual(files(rangeMismatches(root, `${alone}^..HEAD`)), lost);
	assert.throws(() => rangeMismatches(root, 'HEAD'), /is no <base>\.\.<head> range/);
});

// The command, and the cases a commit can hide.
withScratchRepository(({ root, git, write, remove, commit }) => {
	const files = (list) => list.map(({ file, source }) => [file, source]);
	write(repoPaths.MANIFEST_REL, JSON.stringify(MANIFEST));
	write('pkg/src/common/core.lua', 'one\n');
	write('pkg/src/common/é.lua', 'accent\n');
	write('pkg/catalog/list.json', '{}\n');
	write('pkg/_generated/made.lua', 'made\n');
	write('pkg/src/windows/data/list.ahk', '; list\n');
	writeMounts(root, MOUNTS);
	const moved = commit('the mounts');
	assert.deepEqual(said(['--staged'], root), { code: 0, lines: [] });
	assert.equal(run(['--staged'], { root }), 0, "without a list, this repository's mounts");
	assert.deepEqual(said([`--range=${moved}..HEAD`], root), { code: 0, lines: [] });

	// A generated file mount inside a folder mount answers for its own file.
	write('app/engine/made.lua', 'edited\n');
	write('app/engine/é.lua', 'edited\n');
	write('app/data/list.ahk', '; edited\n');
	git('mv', 'app/engine/core.lua', 'elsewhere.lua');
	git('add', '-A');
	const lost = [
		['app/data/list.ahk', 'pkg/src/windows/data/list.ahk'],
		['app/engine/core.lua', 'pkg/src/common/core.lua'],
		['app/engine/made.lua', 'pkg/_generated/made.lua'],
		['app/engine/é.lua', 'pkg/src/common/é.lua']
	];
	assert.deepEqual(files(stagedMismatches(root, MOUNTS)), lost);
	const report = (found, base) => [
		'an edit of a generated module mount is not in its package, so the next generation undoes it:',
		...found,
		`Carry it over with: node ${repoPaths.rel('tools', 'dev', 'coordinator', 'backport-mount-edits.cjs')} --base=${base}`,
		'then add the package files it writes. If the package is the newer side, run npm run gen instead.'
	];
	const line = ([file, source]) => `   - ${file} (package file: ${source})`;
	assert.deepEqual(said(['--staged'], root), { code: 1, lines: report(lost.map(line), 'HEAD') });

	// A range names each losing commit, and the tool compares with the parent of the oldest.
	git('reset', '-q');
	git('add', 'app/data/list.ahk');
	git('commit', '-q', '-m', 'the first loss');
	const first = git('rev-parse', 'HEAD');
	const second = commit('the second loss');
	const named = (sha, pair) => `   - ${sha.slice(0, 10)} ${pair[0]} (package file: ${pair[1]})`;
	assert.deepEqual(said([`--range=${moved}...HEAD`], root), {
		code: 1,
		lines: report(
			[...lost.slice(1).map((pair) => named(second, pair)), named(first, lost[0])],
			`${first.slice(0, 10)}^`
		)
	});
	// A head that declares no mount has nothing a generation could undo.
	write(repoPaths.MANIFEST_REL, JSON.stringify({ ...MANIFEST, mounts: [] }));
	commit('no mount any more');
	assert.deepEqual(rangeMismatches(root, `${moved}..HEAD`), []);

	// A first commit of a history brought into the range is read too.
	git('checkout', '-q', '--orphan', 'grafted');
	write(repoPaths.MANIFEST_REL, JSON.stringify(MANIFEST));
	write('app/engine/core.lua', 'never in the package\n');
	remove('app/engine/made.lua');
	remove('app/engine/é.lua');
	remove('app/data/list.ahk');
	remove('pkg/_generated/made.lua');
	remove('pkg/src/common/é.lua');
	remove('pkg/src/windows/data/list.ahk');
	const orphan = commit('another history');
	assert.deepEqual(
		rangeMismatches(root, `${moved}..${orphan}`).map((found) => [found.commit, found.file]),
		[[orphan, 'app/engine/core.lua']]
	);
});

// Two copies of one added line are two lines to carry over, and a deleted copy is lost
// even when the same commit edits the package file.
withScratchRepository((repository) => {
	const { root, write, remove, commit } = repository;
	const pair = ['app/engine/core.lua', 'pkg/src/common/core.lua'];
	commitMove(repository);
	write('app/engine/core.lua', 'one\ntwice\ntwice\n');
	const edited = commit('add a line twice, in the copy only');
	const range = `${edited}^..HEAD`;
	write('pkg/src/common/core.lua', 'one\ntwice\n');
	writeMounts(root, MOUNTS);
	commit('carry over one of them');
	assert.deepEqual(files(rangeMismatches(root, range)), [pair]);
	write('pkg/src/common/core.lua', 'one\n');
	writeMounts(root, MOUNTS);
	commit('and back');
	write('pkg/src/common/core.lua', 'one\ntwice\ntwice\n');
	writeMounts(root, MOUNTS);
	commit('carry over both');
	assert.deepEqual(rangeMismatches(root, range), []);

	// A file that is no text has no line to compare: any edit of its package file carries it.
	const image = commitImage(repository);
	assert.deepEqual(files(rangeMismatches(root, `${image}^..HEAD`)), [
		['app/data/icon.png', 'pkg/catalog/icon.png']
	]);
	write('pkg/catalog/icon.png', 'b\0');
	commit('carry the image over');
	assert.deepEqual(rangeMismatches(root, `${image}^..HEAD`), []);

	remove('app/engine/core.lua');
	write('pkg/src/common/core.lua', 'three\n');
	const deleted = commit('delete the copy, edit the package file');
	assert.deepEqual(files(rangeMismatches(root, `${deleted}^..HEAD`)), [pair]);
});

// What carries an edit over is the text itself: blank lines, binary files, file modes.
withScratchRepository(({ root, git, write, remove, commit }) => {
	const [copy, source] = ['app/engine/core.lua', 'pkg/src/common/core.lua'];
	const lost = [[copy, source]];
	const since = (start) => files(rangeMismatches(root, `${start}..HEAD`));
	write(repoPaths.MANIFEST_REL, JSON.stringify(MANIFEST));
	for (const file of [copy, source]) write(file, 'one\n');
	let start = commit('the mount');

	write(copy, 'one\nadded\n\n');
	commit('a line and a blank one in the copy');
	write(source, 'one\nadded\n');
	commit('the line alone in the package');
	assert.deepEqual(since(start), [], 'a blank line is no edit to carry over');

	for (const file of [copy, source]) write(file, '\0one');
	start = commit('both turn binary');
	write(copy, '\0two');
	commit('a binary edit of the copy');
	git('update-index', '--chmod=+x', source);
	git('commit', '-q', '-m', 'a mode of the package file');
	assert.deepEqual(since(start), lost, 'a change of mode carries no bytes over');
	write(source, '\0two');
	git('commit', '-q', '-m', 'the binary edit', '--', source);
	assert.deepEqual(since(start), []);

	start = git('rev-parse', 'HEAD');
	remove(copy);
	write(source, '\0three');
	commit('the copy goes while the package changes');
	assert.deepEqual(since(start), lost, 'a copy that is gone equals no package file');
});

// Git is asked for English, whatever the user's language. The stand-in is a shell script.
if (process.platform !== 'win32')
	withScratchRepository(({ root, write }) => {
		write('bin/git', '#!/bin/sh\necho "language $LC_ALL" >&2\nexit 9\n');
		fs.chmodSync(path.join(root, 'bin', 'git'), 0o755);
		const { PATH } = process.env;
		process.env.PATH = `${path.join(root, 'bin')}${path.delimiter}${PATH}`;
		try {
			assert.throws(() => rangeMismatches(root, 'a..b'), {
				message: 'git show failed: language C'
			});
		} finally {
			process.env.PATH = PATH;
		}
	});

// A refused command line, and git's own words when it fails.
const usage = 'check-mount-edits: usage: check-mount-edits.cjs --staged | --range=<base>..<head>';
for (const argv of [[], ['--bogus'], ['--staged', 'x'], ['--range=a..b', 'x'], ['x--range=a..b']])
	assert.deepEqual(said(argv, '.'), { code: 2, lines: [usage] }, argv.join(' '));
assert.deepEqual(said(['--range=HEAD'], '.'), {
	code: 2,
	lines: ['check-mount-edits: "HEAD" is no <base>..<head> range.']
});
assert.throws(() => stagedMismatches(path.join(__dirname, 'zz-no-such-folder'), MOUNTS), /ENOENT/);
withScratchRepository(({ root }) => {
	// Git translates its words: only the frame and the refused object are fixed.
	assert.throws(
		() => rangeMismatches(root, 'zz..HEAD'),
		/^Error: git show failed: [^\n]*'HEAD'[^\n]*$/
	);
});
const cli = spawnSync(process.execPath, [require.resolve('../lint/check-mount-edits.cjs')], {
	encoding: 'utf8'
});
assert.deepEqual([cli.status, cli.stderr], [2, `${usage}\n`]);
// The command judges this repository, from whatever folder it is started.
const elsewhere = spawnSync(
	process.execPath,
	[require.resolve('../lint/check-mount-edits.cjs'), '--range=HEAD..HEAD'],
	{ encoding: 'utf8', cwd: require('node:os').tmpdir() }
);
assert.deepEqual([elsewhere.status, elsewhere.stderr], [0, '']);

// The wiring: before the regeneration in the hook, over the range in verify-change.
const hook = readSpelled(path.join(repoPaths.REPO_ROOT, '.husky', 'pre-commit'));
const gateAt = hook.search(
	matching.m`^node {tools.lint}/check-mount-edits\.cjs --staged \|\| exit 1$`
);
const regenAt = hook.search(matching.m`^node {tools}/dev/regen-staged\.cjs`);
assert.ok(gateAt !== -1 && regenAt !== -1, 'the commit hook runs the gate and the regeneration');
assert.ok(gateAt < regenAt, 'the gate reads the staged mounts before they are regenerated');
const verify = fs.readFileSync(repoPaths.abs('tools.test', 'verify-change.cjs'), 'utf8');
assert.match(verify, /MountEdits\.rangeMismatches\(REPO_ROOT, range\)/);

console.log('mount-edits-gate: OK');
