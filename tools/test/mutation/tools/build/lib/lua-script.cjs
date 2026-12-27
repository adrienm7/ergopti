// tools/test/mutation/tools/build/lib/lua-script.cjs

/**
 * ==============================================================================
 * MODULE: Run a Lua Tool
 * DESCRIPTION:
 * Runs a .lua script of the tools with the first Lua runtime on PATH, the order
 * the Node generators that call Lua use. A host without one fails the test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const path = require('node:path');

const REPO = path.resolve(__dirname, '../../../../../..');
const RUNTIMES = ['luajit', 'lua5.4', 'lua'];

/** The first Lua runtime that answers. */
function luaRuntime() {
	const found = RUNTIMES.find((name) => spawnSync(name, ['-v']).status === 0);
	assert.ok(found, `one of ${RUNTIMES.join(', ')} must be on PATH`);
	return found;
}

/**
 * Runs a script.
 * @param {string[]} args The script and its arguments.
 * @param {string} [cwd] The working directory.
 * @returns {{status: number, stdout: string, stderr: string}}
 */
function runLua(args, cwd = REPO) {
	const { status, stdout, stderr } = spawnSync(luaRuntime(), args, {
		cwd,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	return { status, stdout, stderr };
}

module.exports = { REPO, luaRuntime, runLua };
