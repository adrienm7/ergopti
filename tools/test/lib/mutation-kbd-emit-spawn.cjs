// tools/test/lib/mutation-kbd-emit-spawn.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL Tool Stand-In
 * DESCRIPTION:
 * Loads a Windows DLL build module with child_process.spawnSync answered by the
 * test, so the tests see each tool call and choose its result: a missing tool,
 * a refused compile, or another release, on any OS and without the toolchain.
 * ==============================================================================
 */

'use strict';

const childProcess = require('node:child_process');
const { windowsBuild } = require('../../lib/layouts/generator.cjs');

const OK = Object.freeze({ status: 0, stdout: '', stderr: '' });

/**
 * @param {string} name A module of the Windows build, such as 'build.cjs'.
 * @param {(tool: string, args: string[], options: object) => (object|undefined)} answer
 *   The result of one call; nothing means success.
 * @returns {{module: object, calls: object[]}} A fresh instance and its calls.
 */
function loadWithTools(name, answer = () => undefined) {
	const calls = [];
	const real = childProcess.spawnSync;
	const cached = { ...require.cache };
	childProcess.spawnSync = (tool, args, options) => {
		calls.push({ tool, args, options });
		return answer(tool, args, options) || OK;
	};
	try {
		for (const key of Object.keys(require.cache)) if (key.endsWith(name)) delete require.cache[key];
		return { module: windowsBuild(name), calls };
	} finally {
		childProcess.spawnSync = real;
		Object.assign(require.cache, cached);
	}
}

module.exports = { loadWithTools };
