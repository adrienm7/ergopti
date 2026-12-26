// tools/test/test-ci-changesets-command.cjs

/**
 * ==============================================================================
 * MODULE: Package Changeset Command Tests
 * DESCRIPTION:
 * Runs the changeset check on a planted repository: the waiting files it reads,
 * the changes of a range it asks a changeset for, and what it prints and exits
 * with.
 *
 * ROOT CAUSE ENCODED:
 * The rules had tests on ready values; the reading of the repository and the
 * command had only the state of the real branch, which is normally clean.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Changesets = require('../ci/publishing/package-changesets.cjs');
const { plantedRepo } = require('./lib/planted-repo.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/publishing/package-changesets.cjs');
const NAME = '@ergopti/zz';
const changeset = (kind) => `---\n"${NAME}": ${kind}\n---\n\nSays what changed.\n`;

function aPackageShipsOnlyItsFiles() {
	const files = ['lib/', 'CHANGELOG.md', 'LICENSE', 'README.md', 'main.js', '!lib/dev/'];
	for (const shipped of ['lib/a.js', 'main.js']) assert.ok(Changesets.ships(files, shipped));
	for (const kept of ['CHANGELOG.md', 'LICENSE', 'README.md', 'lib/dev/a.js', 'main.jsx'])
		assert.ok(!Changesets.ships(files, kept), kept);
	const read = () => JSON.stringify({ name: NAME, files });
	assert.deepEqual(Changesets.publishedPackages([{ dir: 'a', kind: 'app' }], read), []);
	// A neighbor folder of the same length is another package's.
	const packages = [{ name: NAME, dir: 'p/public', files }];
	assert.deepEqual(Changesets.undocumented(packages, ['p/pxblic/lib/a.js'], []), []);
	const windows = changeset('patch').replaceAll('\n', '\r\n');
	assert.deepEqual(Changesets.readChangeset('a.md', windows, new Set([NAME])).problems, []);
}

/** The command on a planted repository, and what it must say of it. */
function commandOn(stub) {
	const command = (...args) =>
		spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], {
			encoding: 'utf8',
			env: isolatedGitEnv()
		});
	const passes = (args, waiting) => {
		const done = command(...args);
		assert.equal(done.status, 0, done.stderr);
		assert.equal(done.stdout, `package-changesets: OK (${waiting} waiting).\n`);
	};
	const refuses = (args, ...problems) => {
		const done = command(...args);
		assert.equal(done.status, 1, done.stdout);
		assert.equal(done.stderr, `package-changesets: refused.\n  ${problems.join('\n  ')}\n`);
		assert.equal(done.stdout, '');
	};
	return { command, passes, refuses };
}

/** A repository with one published package and waiting files beside it. */
function theCommandChecksTheRepository() {
	const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'changesets-'));
	const stubs = fs.mkdtempSync(path.join(os.tmpdir(), 'changesets-stub-'));
	try {
		const { git, write, commit } = plantedRepo(root);
		git('init', '-q');
		write('p/public/package.json', JSON.stringify({ name: NAME, files: ['lib'] }));
		write('p/public/lib/a.js', '1\n');
		write(`${Changesets.FOLDER}/README.md`, 'How to write one.\n');
		write(`${Changesets.FOLDER}/notes.txt`, 'not a changeset\n');
		const base = commit('start');
		const stub = path.join(stubs, 'stub.cjs');
		const modules = JSON.stringify([
			{ dir: 'p/public', kind: 'package' },
			{ dir: 'p/absent', kind: 'package' }
		]);
		fs.writeFileSync(
			stub,
			preloadPatch([
				[require.resolve('../lib/repo-paths.cjs'), `{ REPO_ROOT: ${JSON.stringify(root)} }`],
				[require.resolve('../lib/modules/modules.cjs'), `{ loadModules: () => ${modules} }`]
			])
		);
		const { command, passes, refuses } = commandOn(stub);
		passes([], 0);
		passes(['--range', `${base}..HEAD`], 0);
		write('p/public/lib/a.js', '2\n');
		const changed = commit('change');
		const range = ['--range', `${base}..${changed}`];
		passes([], 0);
		refuses(range, `${NAME}: p/public/lib/a.js changed without a changeset; run npm run changeset`);
		write(`${Changesets.FOLDER}/a.md`, changeset('major'));
		write(`${Changesets.FOLDER}/b.md`, changeset('huge'));
		commit('changesets');
		const bad = `${Changesets.FOLDER}/b.md: a line is not « "@ergopti/name": patch|minor|major »`;
		refuses([], bad);
		refuses(['--range', `${base}..HEAD`], bad);
		fs.rmSync(path.join(root, Changesets.FOLDER, 'b.md'));
		write(`${Changesets.FOLDER}/c.md`, `---\n"@ergopti/a": patch\n"@ergopti/b": patch\n---\n`);
		refuses(
			[],
			`${Changesets.FOLDER}/c.md: not a published package: @ergopti/a, @ergopti/b`,
			`${Changesets.FOLDER}/c.md: says nothing about the change`
		);
		fs.rmSync(path.join(root, Changesets.FOLDER, 'c.md'));
		passes(['--range', `${base}..HEAD`], 1);
		for (const args of [['--range'], ['--all'], ['--all', 'x'], ['--range', 'a..b', 'more']]) {
			const usage = command(...args);
			assert.equal(usage.status, 2, args.join(' '));
			assert.equal(usage.stderr, 'usage: package-changesets.cjs [--range <base>..<head>]\n');
		}
		const read = spawnSync(
			process.execPath,
			[
				'--require',
				stub,
				'-e',
				`console.log([...require(${JSON.stringify(SCRIPT)}).check().majors])`
			],
			{ encoding: 'utf8' }
		);
		assert.equal(read.stdout, `[ '${NAME}' ]\n`, read.stderr);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
		fs.rmSync(stubs, { recursive: true, force: true });
	}
}

aPackageShipsOnlyItsFiles();
theCommandChecksTheRepository();
assertSilentImport(SCRIPT);
console.log('PASS package changesets: the command reads the repository and says what is missing');
