// tools/test/test-go-proxy-relay-gate.cjs

/**
 * ==============================================================================
 * MODULE: Go Proxy Relay Gate Controls
 * DESCRIPTION:
 * Proves the Go relay gate cannot pass vacuously: a missing toolchain, a failed
 * run, a build that reports "no test files" and a transcript missing one
 * required test are failures. Runs without Go through an injected spawn.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { run, missingPasses, REQUIRED_TESTS, WINDOWS_TESTS } = require('./run-go-proxy-relay.cjs');

const passed = (tests) => tests.map((name) => `--- PASS: ${name} (0.00s)`).join('\n') + '\nok\n';
const passing = passed(REQUIRED_TESTS);
const quiet = (action) => {
	const saved = { log: console.log, error: console.error, write: process.stderr.write };
	console.log = console.error = () => {};
	process.stderr.write = () => true;
	try {
		return action();
	} finally {
		console.log = saved.log;
		console.error = saved.error;
		process.stderr.write = saved.write;
	}
};
const gate = (result, platform = 'linux') => quiet(() => run({ spawn: () => result, platform }));

assert.deepEqual(missingPasses(passing), []);
assert.equal(gate({ status: 0, stdout: passing, stderr: '' }), 0, 'every required test passed');
assert.equal(
	gate({ error: Object.assign(new Error('spawn go'), { code: 'ENOENT' }) }),
	1,
	'no toolchain'
);
assert.equal(gate({ status: 1, stdout: passing, stderr: '' }), 1, 'a failed go test');
assert.equal(
	gate({ status: 0, stdout: '?   \tproxyrelay\t[no test files]\n', stderr: '' }),
	1,
	'a build that excludes every test file'
);
const partial = passing.replace(
	`--- PASS: ${REQUIRED_TESTS[0]} (`,
	`--- SKIP: ${REQUIRED_TESTS[0]} (`
);
assert.equal(gate({ status: 0, stdout: partial, stderr: '' }), 1, 'a skipped required test');
assert.deepEqual(missingPasses(partial), [REQUIRED_TESTS[0]]);

// Windows proves its own tests: those of the other systems say nothing there.
const onWindows = passed(WINDOWS_TESTS);
assert.equal(gate({ status: 0, stdout: onWindows, stderr: '' }, 'win32'), 0);
assert.equal(gate({ status: 0, stdout: passing, stderr: '' }, 'win32'), 1);
assert.equal(gate({ status: 0, stdout: onWindows, stderr: '' }), 1);
const asked = (platform) => {
	let given = null;
	const spawn = (_command, args, { env }) => {
		given = { args, cgo: env.CGO_ENABLED };
		return { status: 1 };
	};
	quiet(() => run({ spawn, platform }));
	return given;
};
const posix = asked('darwin');
assert.deepEqual(posix.args.slice(0, 4), ['test', '-count=1', '-v', '-race']);
assert.equal(posix.cgo, '1');
const windows = asked('win32');
assert.equal(windows.cgo, '0', 'no C compiler is asked of Windows');
assert.deepEqual(windows.args.slice(-2), ['./', './proxyrelay/']);
const selection = new RegExp(windows.args[3].slice('-run='.length));
assert.ok(WINDOWS_TESTS.every((name) => selection.test(name)));
assert.ok(!selection.test('TestRelayTunnelsAfterSigningIn'));

console.log('[OK] Go proxy relay gate controls (15 checks).');
