// tools/test/ci_readers/js_suite_spawn.test.cjs

/**
 * ==============================================================================
 * MODULE: JS Suite Spawn Plan Tests
 * DESCRIPTION:
 * lib/js-suite-spawn.cjs starts Node without a shell, where a folder with a space holds it,
 * and leaves npm and node to the shell.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { spawnPlan } = require('../lib/js-suite-spawn.cjs');

const NODE = 'C:\\Program Files\\nodejs\\node.exe';

test('this very Node runs without a shell, the named commands through it', () => {
	const args = ['a b.cjs', '--x'];
	assert.deepEqual(spawnPlan({ id: 'a', cmd: '$NODE_EXECUTABLE', args }, NODE), {
		command: NODE,
		args,
		shell: false
	});
	for (const cmd of ['node', 'npm'])
		assert.deepEqual(spawnPlan({ id: 'a', cmd, args }, NODE), { command: cmd, args, shell: true });
	assert.deepEqual(spawnPlan({ id: 'a', cmd: 'npm', args: [] }, NODE).args, []);
});

test('a check it cannot start is refused by its name', () => {
	for (const node of ['', undefined, 7])
		assert.throws(() => spawnPlan({ id: 'a', cmd: 'npm', args: [] }, node), {
			message: 'A nonempty Node executable path is required.'
		});
	for (const args of [undefined, 'x', ['x', 7]])
		assert.throws(() => spawnPlan({ id: 'a', cmd: 'npm', args }, NODE), {
			message: 'Check a needs a string argument list.'
		});
	for (const cmd of ['bash', undefined, ''])
		assert.throws(() => spawnPlan({ id: 'a', cmd, args: [] }, NODE), {
			message: `Check a names an unsupported command: ${cmd}`
		});
});
