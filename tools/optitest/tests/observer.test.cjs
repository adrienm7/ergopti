// tests/observer.test.cjs

/** Holds what is said of a program that was run to see what it reads. */
'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { observe } = require('../src/observer.cjs');
const { temporaryPrefix } = require('../src/identity.cjs');
const { onPlatform } = require('./helpers/host.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

const HAS_STRACE = spawnSync('strace', ['-V']).status === 0;
const traced = (name, body) => test(name, { skip: !HAS_STRACE && 'it needs strace' }, body);
const LONG_MS = 60000;

/** Observes a Node program written in a folder that holds one file. */
async function observed(t, script, { timeoutMs = LONG_MS, ...more } = {}) {
	const root = fs.realpathSync(temporaryFolder(t, 'observer'));
	fs.writeFileSync(path.join(root, 'data.txt'), 'x');
	fs.writeFileSync(path.join(root, 'run.cjs'), script);
	const program = { command: process.execPath, args: ['run.cjs'], shell: false, ...more };
	const { files, ...found } = await observe(program, { root, roots: [root], timeoutMs });
	return { ...found, files: files.sort(), root };
}
/** What was found, without the folder. */
const said = ({ root: _, ...found }) => found;
const READS = "require('fs').readFileSync('data.txt');";
const OTHER = "require('child_process').execFileSync('cat', ['data.txt']);";

/** Gives a test temporary folders of its own, below a name with a space. */
function ownTemporary(t) {
	const folder = path.join(temporaryFolder(t, 'temporary'), 'with space');
	fs.mkdirSync(folder);
	const own = process.env.TMPDIR;
	process.env.TMPDIR = folder;
	t.after(() => {
		if (own === undefined) delete process.env.TMPDIR;
		else process.env.TMPDIR = own;
	});
	return folder;
}

traced('a trace sees every program, and leaves nothing behind', async (t) => {
	const list =
		"require('fs').writeFileSync('list', require('fs').readdirSync(process.env.TMPDIR)[0]);";
	const root = temporaryFolder(t, 'programs');
	const talks = `${OTHER} ${list} console.log('x'.repeat(1e6));`;
	const folder = ownTemporary(t);
	fs.mkdirSync(root, { recursive: true });
	fs.writeFileSync(path.join(root, 'run.cjs'), talks);
	fs.writeFileSync(path.join(root, 'data.txt'), 'x');
	const real = fs.realpathSync(root);
	const program = { command: process.execPath, args: ['run.cjs'], shell: false };
	const found = await observe(program, { root: real, roots: [real], timeoutMs: LONG_MS });
	assert.deepEqual([found.passed, found.isWhole], [true, true]);
	assert.deepEqual(found.files.sort(), ['data.txt', 'run.cjs']);
	assert.ok(
		fs.readFileSync(path.join(root, 'list'), 'utf8').startsWith(temporaryPrefix('observed'))
	);
	assert.deepEqual(fs.readdirSync(folder), []);
});

traced('a program that does not pass under the trace is run again without it', async (t) => {
	const refusesTrace = `${READS} const s = require('fs').readFileSync('/proc/self/status', 'utf8'); if (!/TracerPid:\\t0/.test(s)) process.exit(1);`;
	const found = await observed(t, refusesTrace);
	assert.deepEqual(said(found), { passed: true, isWhole: false, files: ['data.txt', 'run.cjs'] });
	assert.equal((await observed(t, `${READS} process.exit(3);`)).passed, false);
});

test('where there is no trace, Node itself says what it reads', async (t) => {
	onPlatform(t, 'darwin');
	const found = await observed(t, READS);
	assert.deepEqual(said(found), { passed: true, isWhole: false, files: ['data.txt', 'run.cjs'] });
	await assert.rejects(observed(t, READS, { command: 'no-such-program' }), /ENOENT/);
	const typed = { command: 'exit 3', args: [], shell: true };
	assert.equal((await observed(t, READS, typed)).passed, false);
});

test('Linux without strace is told so', async (t) => {
	onPlatform(t, 'linux');
	const own = process.env.PATH;
	t.after(() => (process.env.PATH = own));
	process.env.PATH = temporaryFolder(t, 'empty');
	await assert.rejects(observed(t, READS), (error) => {
		assert.equal(error.message, 'strace is needed to observe the checks on Linux.');
		assert.equal(error.cause.code, 'ENOENT');
		return true;
	});
});

// It starts another program, and tells the number and the group of both.
const HANGS = `
	const { pid } = require('child_process').spawn(process.execPath, ['-e', 'setInterval(() => {}, 1000)']);
	process.on('SIGTERM', () => {});
	require('fs').writeFileSync('pids', process.pid + ' ' + pid);
	setInterval(() => {}, 1000);`;

/** Whether a program still runs. */
function isAlive(pid) {
	try {
		process.kill(pid, 0);
		return !/^State:\s+Z/m.test(fs.readFileSync(`/proc/${pid}/status`, 'utf8'));
	} catch {
		return false;
	}
}

const onProc = (name, body) => test(name, { skip: !fs.existsSync('/proc/self/stat') }, body);

onProc('a program that never ends is stopped with all it started', async (t) => {
	onPlatform(t, 'darwin');
	const { passed, root } = await observed(t, HANGS, { timeoutMs: 1000 });
	assert.equal(passed, false);
	const pids = fs.readFileSync(path.join(root, 'pids'), 'utf8').split(' ').map(Number);
	for (let turn = 0; turn < 50 && pids.some(isAlive); turn++)
		await new Promise((resolve) => setTimeout(resolve, 20));
	assert.deepEqual(pids.map(isAlive), [false, false]);
});

onProc('Windows has no groups: the program alone is stopped', async (t) => {
	onPlatform(t, 'win32');
	const group = (pid) => fs.readFileSync(`/proc/${pid}/stat`, 'utf8').split(') ')[1].split(' ')[2];
	const { passed, root } = await observed(
		t,
		`const fs = require('fs'); fs.writeFileSync('stat', fs.readFileSync('/proc/self/stat')); setInterval(() => {}, 1000);`,
		{ timeoutMs: 1000 }
	);
	assert.equal(passed, false);
	const own = fs.readFileSync(path.join(root, 'stat'), 'utf8').split(') ')[1].split(' ')[2];
	assert.equal(own, group('self'));
});
