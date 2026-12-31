// tools/test/mutation/tools/mutation-lanes/isolate.test.js

/**
 * ==============================================================================
 * MODULE: A Mutant Cannot Signal Everyone
 * DESCRIPTION:
 * A test command is refused a signal to every process of the user where the host can
 * refuse it, and the run says it where it cannot. No case sends a real signal that way:
 * with the refusal gone, it would reach every program of who runs the tests.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

import isolate from '../../../../mutation/isolate.cjs';
import lua from '../../../../mutation/lua-lane.cjs';

const { isolator } = isolate;
const SCRIPT = fileURLToPath(new URL('../../../../mutation/isolate.lua', import.meta.url));

/** What an isolator made of two commands on a host that answers this, with what it tried and said. */
function on(platform, answer) {
	const tried = [];
	const said = [];
	const apart = isolator({
		platform,
		attempt: (program, args) => (tried.push([program, ...args]), answer),
		say: (line) => said.push(line)
	});
	return { made: [apart(['a', '1']), apart(['b'])], tried, said };
}

test('a command runs behind the script, which the host is asked for once', () => {
	const { made, tried, said } = on('linux', { status: 0, stdout: '/opt/luajit\n' });
	assert.deepEqual(made, [
		['/opt/luajit', '-E', SCRIPT, 'a', '1'],
		['/opt/luajit', '-E', SCRIPT, 'b']
	]);
	assert.equal(tried.length, 1);
	assert.equal(tried[0].at(-1), SCRIPT);
	assert.deepEqual(said, []);
});

test('a host that cannot refuse it is named once, and the command runs as it is', () => {
	const words = '  a mutant can signal every process of this user here: ';
	for (const [platform, answer, why] of [
		['linux', { status: 125, stderr: 'isolate.lua: no filter\n' }, 'isolate.lua: no filter'],
		['linux', { status: 127, stderr: '' }, 'LuaJIT is not installed'],
		['linux', { status: null, error: new Error('spawn sh ENOENT') }, 'spawn sh ENOENT'],
		['darwin', null, 'darwin cannot refuse it']
	]) {
		const { made, tried, said } = on(platform, answer);
		assert.deepEqual(made, [['a', '1'], ['b']], why);
		assert.deepEqual(said, [words + why]);
		assert.equal(tried.length, platform === 'linux' ? 1 : 0);
	}
});

const skip =
	(process.platform !== 'linux' && 'only Linux refuses it') ||
	(spawnSync('luajit', ['-v']).error && 'needs luajit');
const LIMIT = { timeoutMs: 20000 };
const bash = (script, options = {}) => lua.run('bash', ['-c', script], { ...LIMIT, ...options });

test('a Lua or Go run reaches its own processes, never every one', { skip }, async () => {
	// Signal 0 only asks whether there is a process to signal.
	const asks = 'kill -0 -1 2>&1 || echo refused; kill -0 $$ && echo itself';
	const { status, output } = await bash(
		`${asks}; sleep 9 & kill $! && echo child; bash -c "${asks}"`
	);
	assert.equal(status, 0);
	assert.match(output, /refused\nitself\nchild\n[^\n]*\n?refused\nitself\n$/, output);
});

test('the run ends as its command does, whatever its PATH and its hooks', { skip }, async () => {
	assert.equal((await bash('exit 7')).status, 7);
	assert.notEqual((await bash('kill -TERM $$; exit 0')).status, 0);
	const env = { PATH: path.dirname(process.execPath), LUA_INIT: 'print("hook")' };
	const asks = 'console.log(process.env.LUA_INIT)';
	const { status, output } = await lua.run(process.execPath, ['-e', asks], { ...LIMIT, env });
	assert.deepEqual([status, output], [0, 'print("hook")\n'], 'the hook is for the command alone');
});

test('the script says which command it cannot run', { skip }, () => {
	const { status, stderr } = spawnSync('luajit', ['-E', SCRIPT, 'no-such-command'], {
		encoding: 'utf8'
	});
	assert.equal(status, 125);
	assert.equal(stderr, 'isolate.lua: no-such-command: No such file or directory\n');
});
