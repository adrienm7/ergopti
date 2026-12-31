// tools/test/test-scratch-copies.cjs

/**
 * Tests that the updater tests give back the repository copies they make in the
 * temporary folder and keep their receipts. Each run of the native archive test
 * left 1.2 GB there, and the disk of a machine filled up.
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();
const assert = require('node:assert/strict');
const { plantPaths } = require('./lib/planted-paths.cjs');
const cp = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { discardCopies } = require('./lib/scratch-copies.cjs');
const archive = require('./run-linux-updater-archive-native.cjs');

const REPO_ROOT = path.resolve(__dirname, '../..');
const LIBRARY = path.join(__dirname, 'lib/scratch-copies.cjs');

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-scratch-copies-'));

/** Runs a program that owns a scratch folder holding one copy and one receipt. */
function endOf(name, ending) {
	const folder = path.join(scratch, name);
	fs.mkdirSync(path.join(folder, 'copy/nested'), { recursive: true });
	fs.writeFileSync(path.join(folder, 'copy/nested/source.txt'), 'source');
	fs.writeFileSync(path.join(folder, 'receipt.json'), '{}');
	const program = `require(process.argv[1]).discardFoldersAtExit(process.argv[2]); ${ending}`;
	const child = cp.spawnSync(process.execPath, ['-e', program, LIBRARY, folder], {
		stdio: 'ignore'
	});
	return { status: child.status, left: fs.readdirSync(folder) };
}

/** Runs the native archive test on a small repository its build step refuses. */
async function refusedArchiveRun() {
	const root = path.join(scratch, 'repository');
	for (const relative of archive.OWNER_INPUTS) {
		fs.mkdirSync(path.dirname(path.join(root, relative)), { recursive: true });
		fs.copyFileSync(path.join(REPO_ROOT, relative), path.join(root, relative));
	}
	plantPaths(root);
	const git = (...args) => cp.execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' });
	git('init', '-q');
	git('config', 'user.name', 'Scratch copies');
	git('config', 'user.email', 'scratch@example.invalid');
	git('config', 'core.hooksPath', os.devNull);
	git('add', '--all');
	git('commit', '-qm', 'Fixture');
	const temporary = path.join(scratch, 'tmp');
	fs.mkdirSync(temporary);
	const previous = process.env.TMPDIR;
	process.env.TMPDIR = temporary;
	try {
		const status = await archive.run({
			root,
			environment: {
				PATH: process.env.PATH,
				TMPDIR: temporary,
				ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: git('rev-parse', 'HEAD').trim()
			},
			log: () => {},
			error: () => {}
		});
		const [work] = fs.readdirSync(temporary);
		return { status, left: fs.readdirSync(path.join(temporary, work)) };
	} finally {
		if (previous === undefined) delete process.env.TMPDIR;
		else process.env.TMPDIR = previous;
	}
}

async function main() {
	assert.deepEqual(endOf('passed', ''), { status: 0, left: ['receipt.json'] });
	assert.deepEqual(endOf('crashed', 'throw new Error("refused");'), {
		status: 1,
		left: ['receipt.json']
	});

	const named = path.join(scratch, 'named');
	for (const name of ['repository', 'cases'])
		fs.mkdirSync(path.join(named, name), { recursive: true });
	discardCopies(named, ['repository', 'snapshot']);
	assert.deepEqual(fs.readdirSync(named), ['cases'], 'only the named copies go');

	if (process.platform === 'linux') {
		const { status, left } = await refusedArchiveRun();
		assert.equal(status, 1, 'the fixture repository cannot pass the native run');
		assert.ok(left.includes('03.stderr'), `the run stopped before its clone: ${left}`);
		assert.ok(left.includes('owner'), 'the evidence of a refused run stays');
		assert.ok(!left.includes('repository'), 'the clone stayed in the temporary folder');
		assert.ok(!left.includes('snapshot'), 'the snapshot stayed in the temporary folder');
	}
	console.log('scratch-copies: the updater tests keep receipts and give back their copies.');
}

main().finally(() => fs.rmSync(scratch, { recursive: true, force: true }));
