// tests/command.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Command Of A Check
 * DESCRIPTION:
 * A check starts wherever Node is installed, and only through a program the runner
 * knows how to start on every system.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { spawnPlan } = require('../src/command.cjs');
const { temporaryFolder } = require('./helpers/temporary_folder.cjs');

test('a Node installed under a folder with a space starts, without a shell', (t) => {
	const root = temporaryFolder(t, 'spawn with space');
	const node = path.join(root, `node with space${path.extname(process.execPath)}`);
	// Windows refuses unprivileged symlinks and hard links into Program Files.
	if (process.platform === 'win32') fs.copyFileSync(process.execPath, node);
	else fs.symlinkSync(process.execPath, node);
	const probe = path.join(root, 'probe arg.cjs');
	fs.writeFileSync(probe, 'process.stdout.write(JSON.stringify(process.argv.slice(2)));\n');
	const args = [probe, 'a b', '&echo injected'];
	const plan = spawnPlan({ id: 'probe', cmd: '$NODE_EXECUTABLE', args }, node);
	assert.deepEqual(plan, { command: node, args, shell: false });
	const { stdout, stderr } = spawnSync(plan.command, plan.args, { encoding: 'utf8' });
	assert.deepEqual([stdout, stderr], ['["a b","&echo injected"]', '']);
});

test('npm and node are found by the shell', () => {
	for (const cmd of ['npm', 'node'])
		assert.deepEqual(spawnPlan({ id: 'n', cmd, args: ['run', 'x'] }, 'node'), {
			command: cmd,
			args: ['run', 'x'],
			shell: true
		});
});

test('a check that cannot be started as asked is refused by name', () => {
	const refused = (check, node, message) =>
		assert.throws(() => spawnPlan({ id: 'one', ...check }, node), { message });
	refused({ cmd: 'python', args: [] }, 'node', 'Check one names an unsupported command: python');
	refused({ cmd: 'node', args: 'x' }, 'node', 'Check one needs a string argument list.');
	refused({ cmd: 'node', args: ['x', 1] }, 'node', 'Check one needs a string argument list.');
	for (const node of ['', null])
		refused({ cmd: 'node', args: [] }, node, 'A nonempty Node executable path is required.');
});
