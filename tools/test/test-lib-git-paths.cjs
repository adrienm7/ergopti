// tools/test/test-lib-git-paths.cjs

/**
 * ==============================================================================
 * MODULE: Git Path Inventory Bounds Test
 * DESCRIPTION:
 * Reads the inventories a planted git answers: long, cut at any byte, empty, refused
 * or unfinished, and checks what it leaves on the disk.
 *
 * ROOT CAUSE ENCODED:
 * Every tracked-file scan starts here. A path cut at a read boundary, or a failed
 * git taken for an empty repository, makes a gate pass on files it never saw.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const calls = [];
let answer;
const real = childProcess.spawnSync;
childProcess.spawnSync = (command, args, options) => {
	calls.push({ command, args, options });
	if (answer.look) answer.look(options);
	if (answer.output !== undefined) fs.writeSync(options.stdio[1], answer.output);
	return { status: 0, signal: null, stderr: '', ...answer.result };
};
const { gitPaths } = require('../lib/host/git-paths.cjs');
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-git-paths-test-'));
const read = (output, result) => {
	answer = { output, result };
	return gitPaths('/planted', ['ls-files', '-z'], { temporaryRoot: temporary });
};
try {
	for (const [output, expected] of [
		['', []],
		['a\0', ['a']],
		['b b\0\0a\nc\0 é \0', ['b b', 'a\nc', ' é ']]
	])
		assert.deepEqual(read(output), expected, JSON.stringify(output));
	// 65535, 65536 and 65537 put a character of two bytes on the read boundary.
	for (const length of [65534, 65535, 65536, 65537, 131071])
		assert.deepEqual(read(`${'x'.repeat(length)}é\0last\0`), [`${'x'.repeat(length)}é`, 'last']);
	for (const output of ['a\0b', 'a', Buffer.from([0x61, 0, 0xc3])])
		assert.throws(() => read(output), /without its final NUL/);

	assert.throws(
		() => read('a\0', { status: 128, stderr: ' fatal: no\n' }),
		/refused \(status=128, signal=null\): fatal: no$/
	);
	assert.throws(() => read('a\0', { status: 0, signal: 'SIGTERM' }), /status=0, signal=SIGTERM/);
	assert.throws(() => read('a\0', { status: 1, stderr: null }), /status=1, signal=null\): $/);
	const cause = new Error('spawn git ENOENT');
	assert.throws(
		() => read(undefined, { error: cause, status: null }),
		(error) => error.message.includes(cause.message) && error.cause === cause
	);
	for (const { options } of calls)
		assert.throws(() => fs.fstatSync(options.stdio[1]), { code: 'EBADF' }, 'the capture is closed');
	const { openSync } = fs;
	fs.openSync = () => {
		throw Object.assign(new Error('too many'), { code: 'EMFILE' });
	};
	try {
		assert.throws(() => read(''), { code: 'EMFILE' }, 'the first failure is the one reported');
	} finally {
		fs.openSync = openSync;
	}
	assert.deepEqual(fs.readdirSync(temporary), [], 'no capture is left, refused or not');

	answer = {
		output: '',
		look: ({ stdio, windowsHide }) => {
			assert.deepEqual([stdio[2], windowsHide], ['pipe', true], 'git opens no window');
			const [folder, ...others] = fs.readdirSync(temporary);
			assert.deepEqual(others, []);
			assert.match(folder, /^ergopti-git-paths-./, 'the folder says whose it is');
			const [capture] = fs.readdirSync(path.join(temporary, folder));
			const { mode } = fs.statSync(path.join(temporary, folder, capture));
			if (process.platform !== 'win32')
				assert.equal(mode & 0o777, 0o600, 'only its owner reads it');
		}
	};
	assert.deepEqual(gitPaths('/planted', ['ls-files', '-z'], { temporaryRoot: temporary }), []);

	const count = calls.length;
	for (const args of [['ls-files'], 'ls-files -z', undefined])
		assert.throws(() => gitPaths('/planted', args), TypeError);
	assert.equal(calls.length, count, 'an ambiguous request starts no git');

	answer = { output: 'a\0' };
	const env = { PATH: '/planted' };
	const args = ['diff', '-z'];
	assert.deepEqual(gitPaths('/planted', args, { env }), ['a'], 'the system folder is the default');
	const { command, args: given, options } = calls.at(-1);
	assert.deepEqual([command, given, options.cwd, options.env], ['git', args, '/planted', env]);
	assert.equal(options.stdio[0], 'ignore', 'git cannot wait for an answer');
} finally {
	childProcess.spawnSync = real;
	fs.rmSync(temporary, { recursive: true, force: true });
}
console.log('[OK] git path inventories: complete to the last NUL, or refused.');
