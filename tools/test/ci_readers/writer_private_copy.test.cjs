// tools/test/ci_readers/writer_private_copy.test.cjs

/**
 * ==============================================================================
 * MODULE: Writer In A Private Copy Tests
 * DESCRIPTION:
 * run-writer-in-private-copy.cjs runs a generator in a copy of the tree, with the commit it was
 * copied from, and is as red as the generator.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');

const TOOLS = path.resolve(__dirname, '..', '..');
/** Loaded before the command: the copy is an empty tree, and a generator of ours is in it. */
const PLANT = `
const Module = require('node:module');
const childProcess = require('node:child_process');
const real = Module._load;
Module._load = (name, ...rest) =>
	/test-drift-guard-covers-every-output/.test(name)
		? { runIsolatedCoverage: ({ probe, ...others }) => { console.log('copied', JSON.stringify(others)); return probe({ root: process.env.PLANTED_COPY }); } }
		: real(name, ...rest);
const spawnSync = childProcess.spawnSync;
childProcess.spawnSync = (command, args, options) => {
	if (process.env.TELL_OPTIONS) console.log('started', command === 'git', options.encoding, options.windowsHide, options.stdio);
	if (command !== 'git') return spawnSync(process.env.PLANTED_NODE || command, args, options);
	if (process.env.PLANTED_GIT) return JSON.parse(process.env.PLANTED_GIT);
	console.log('git', args.join(' '), options.cwd);
	return { status: 0, stdout: 'abc123\\n' };
};
`;
const WRITER =
	"console.log('ran', require('path').basename(__filename), process.cwd(), process.env.ERGOPTI_BUILD_COMMIT, process.env.KEPT); if (process.env.ENDS) eval(process.env.ENDS);";

function run(t, args, env = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-writer-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const build = path.join(root, 'copy', rel('tools.build'));
	fs.mkdirSync(build, { recursive: true });
	for (const name of ['gen-all.cjs', 'other.cjs']) fs.writeFileSync(path.join(build, name), WRITER);
	fs.writeFileSync(path.join(root, 'plant.cjs'), PLANT);
	const result = spawnSync(
		process.execPath,
		[
			'--require',
			path.join(root, 'plant.cjs'),
			path.join(TOOLS, 'test', 'run-writer-in-private-copy.cjs'),
			...args
		],
		{
			encoding: 'utf8',
			env: { ...process.env, KEPT: 'kept', PLANTED_COPY: path.join(root, 'copy'), ...env }
		}
	);
	return { ...result, copy: path.join(root, 'copy') };
}

test('every generator runs in the copy, with the commit of the tree', (t) => {
	const { status, stdout, stderr, copy } = run(t, []);
	assert.deepEqual([status, stderr], [0, '']);
	assert.equal(
		stdout,
		`git rev-parse HEAD ${TOOLS}\ncopied {}\nran gen-all.cjs ${copy} abc123 kept\n`
	);
	assert.match(run(t, ['other.cjs']).stdout, /^ran other\.cjs /m);
});

test('the command is as red as the generator, and says why it has no status', (t) => {
	const red = run(t, [], { ENDS: 'process.exit(5)' });
	assert.deepEqual([red.status, red.stderr], [5, '']);
	if (process.platform !== 'win32') {
		const stopped = run(t, ['other.cjs'], {
			ENDS: "process.kill(process.pid, 'SIGKILL'); setTimeout(() => {}, 9e3)"
		});
		assert.deepEqual(
			[stopped.status, stopped.stderr],
			[1, '[ERROR] other.cjs was stopped by SIGKILL.\n']
		);
	}
	const absent = run(t, [], { PLANTED_NODE: path.join(os.tmpdir(), 'no-such-node') });
	assert.equal(absent.status, 1);
	assert.match(absent.stderr, /^\[ERROR\] gen-all\.cjs did not run: .*ENOENT\n$/);
});

test('neither program opens a window, and the commit is read as text', (t) => {
	const { stdout } = run(t, [], { TELL_OPTIONS: '1' });
	assert.deepEqual(stdout.match(/^started .*$/gm), [
		'started true utf8 true undefined',
		'started false undefined true inherit'
	]);
});

test('without the current commit nothing is run', (t) => {
	for (const [answer, why] of [
		[{ status: 128, stderr: 'not a repository' }, 'not a repository'],
		[{ status: null, stderr: null, error: { message: 'no git' } }, 'no git'],
		[{ status: null, stderr: '' }, 'undefined']
	]) {
		const { status, stdout, stderr } = run(t, [], { PLANTED_GIT: JSON.stringify(answer) });
		assert.deepEqual(
			[status, stdout, stderr],
			[1, '', `[ERROR] the current commit cannot be read: ${why}\n`]
		);
	}
});
