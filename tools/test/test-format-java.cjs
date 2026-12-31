// tools/test/test-format-java.cjs

/**
 * ==============================================================================
 * MODULE: Java Formatter
 * DESCRIPTION:
 * Java is formatted by a Prettier of its own, in the folders that opted in: each
 * command of format.cjs reads, writes or refuses their files and leaves the others.
 *
 * ROOT CAUSE ENCODED:
 * The Android sources were formatted by hand, with a Prettier newer than the
 * repository's. Its Java plugin crashes on two of them with the older one, so a
 * shared Prettier could not check them.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const format = require('../lint/format.cjs');

const MESSY = 'class A {\n    int  x = 1;\n}\n';
const CLEAN = 'class A {\n\n\tint x = 1;\n}\n';
const OPTIONS = '{ "useTabs": true, "printWidth": 120 }\n';

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'format-java-'));
const git = (...args) => childProcess.execFileSync('git', args, { cwd: root, encoding: 'utf8' });
const at = (file) => path.join(root, file);
const read = (file) => fs.readFileSync(at(file), 'utf8');
function write(file, text) {
	fs.mkdirSync(path.dirname(at(file)), { recursive: true });
	fs.writeFileSync(at(file), text);
}
/** Checks the named files as the pre-push gate does. */
function checkChanged(files, { main } = format) {
	const scope = path.join(root, '.git', 'scope');
	fs.writeFileSync(scope, files.map((file) => `${file}\0`).join(''));
	return main(['--check-changed'], { root, env: { VERIFY_CHANGE_SCOPE: scope } });
}

/** A tracked Java file deleted from the folder is not given to its formatter. */
async function wholeTree() {
	const ruff = [process.execPath, at('ruff-stand-in')];
	write('ruff-stand-in', `console.log('ruff ${format.RUFF_VERSION}');\n`);
	write('app/src/Gone.java', CLEAN);
	git('add', '-A');
	fs.rmSync(at('app/src/Gone.java'));
	assert.equal(await format.main(['--check'], { root, ruff }), 0);
	write('app/src/A.java', MESSY);
	assert.equal(await format.main(['--check'], { root, ruff }), 1, 'the files that stay are read');
	assert.equal(await format.main(['--write'], { root, ruff }), 0);
	assert.equal(read('app/src/A.java'), CLEAN);
	git('rm', '-q', '--cached', 'app/src/Gone.java');
}

/** What a check says when the system kills the formatter of Java, which then has no status. */
function killed(check) {
	const { spawnSync } = childProcess;
	childProcess.spawnSync = (command, args, options) =>
		args.some((arg) => arg.includes('prettier-java'))
			? { status: null, signal: 'SIGKILL' }
			: spawnSync(command, args, options);
	const formatPath = require.resolve('../lint/format.cjs');
	const { [formatPath]: loaded } = require.cache;
	delete require.cache[formatPath];
	try {
		return check(require(formatPath));
	} finally {
		childProcess.spawnSync = spawnSync;
		require.cache[formatPath] = loaded;
	}
}

/** Every command, on the planted checkout. */
async function run() {
	git('init', '-q');
	git('config', 'user.email', 'test@example.invalid');
	git('config', 'user.name', 'test');
	write('app/.java-format.json', OPTIONS);
	write('app/src/A.java', MESSY);
	write('other/A.java', MESSY);
	// A file no formatter knows, in the folder that opted in.
	write('app/src/notes.txt', MESSY);
	git('add', '-A');

	assert.equal(
		checkChanged(['app/src/A.java']),
		1,
		'A messy file of an opted-in folder is refused'
	);
	assert.equal(checkChanged(['other/A.java']), 0, 'A folder that did not opt in is left alone');

	assert.equal(format.main(['--staged'], { root }), 0);
	assert.equal(read('app/src/A.java'), CLEAN, 'The options of the folder above hold');
	assert.equal(git('show', ':app/src/A.java'), CLEAN, 'The index holds the formatted file');
	assert.equal(read('other/A.java'), MESSY);
	assert.equal(checkChanged(['app/src/A.java', 'other/A.java']), 0);

	await wholeTree();
	// A formatter that a signal ends has no status, and has checked nothing.
	const dying = at('dying.cjs');
	fs.writeFileSync(
		dying,
		"if (/prettier-java/.test(process.argv[1])) process.kill(process.pid, 'SIGKILL');"
	);
	const options = process.env.NODE_OPTIONS;
	process.env.NODE_OPTIONS = `${options ?? ''} --require ${JSON.stringify(dying)}`;
	try {
		assert.equal(checkChanged('app/src/A.java'), 1, 'A killed formatter is no success');
	} finally {
		if (options === undefined) delete process.env.NODE_OPTIONS;
		else process.env.NODE_OPTIONS = options;
	}

	write('app/src/A.java', MESSY);
	assert.equal(format.main(['--staged'], { root }), 1, 'A partly staged Java file is refused');
	assert.equal(read('app/src/A.java'), MESSY, 'and is not rewritten');

	// A file its plugin cannot parse stops the commit, and nothing more is staged.
	write('app/src/A.java', 'class A {');
	git('add', '-A');
	assert.notEqual(format.main(['--staged'], { root }), 0, 'A Java file with an error is refused');
	assert.equal(git('show', ':app/src/A.java'), 'class A {');

	write('app/src/A.java', CLEAN);
	assert.equal(checkChanged(['app/src/A.java']), 0);
	assert.equal(
		killed((again) => checkChanged(['app/src/A.java'], again)),
		1,
		'A killed formatter is no success'
	);
}

run()
	.finally(() => fs.rmSync(root, { recursive: true, force: true }))
	.then(() => console.log('Java formatter: opted-in folders alone, checked and staged OK'))
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
