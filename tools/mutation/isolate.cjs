// tools/mutation/isolate.cjs

/**
 * ==============================================================================
 * MODULE: Commands That Cannot Signal Everyone
 * DESCRIPTION:
 * Puts a test command behind isolate.lua, so that no mutant ends the programs of the
 * user who runs the measure.
 *
 * FEATURES & RATIONALE:
 * 1. A source that ends a child sends a signal to its number. A mutant can make that
 *    number -1, which stands for every process of the user: the measure, its other
 *    workers and whatever else runs under that name (sqlite_child.lua did it).
 * 2. A process space of its own would do it too, but a normal user gets one only
 *    where the files of root belong to nobody: the Linux driver then trusts no
 *    program, and 66 of its test files fail.
 * 3. Linux alone can refuse one call, here through LuaJIT. Elsewhere the run goes on
 *    as it is and says so once: it is not safe beside other work of that user.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');

const SCRIPT = path.join(__dirname, 'isolate.lua');
// Tells where LuaJIT is, once it could run a command behind the script: a run may have a PATH of its own.
const PROBE = 'at=$(command -v luajit) && "$at" -E "$1" true && echo "$at"';

/**
 * Makes the function that puts commands behind the script; it tries the host once, when first asked.
 * @param {{platform?: string, attempt?: typeof spawnSync, say?: (line: string) => void}} [host]
 * @returns {(command: string[]) => string[]} The command to run in place of another.
 */
function isolator({ platform = process.platform, attempt = spawnSync, say = console.log } = {}) {
	let guard;
	const find = () => {
		if (platform !== 'linux') return { why: `${platform} cannot refuse it` };
		const { status, error, stdout, stderr } = attempt('sh', ['-c', PROBE, 'sh', SCRIPT], {
			encoding: 'utf8'
		});
		if (status === 0) return { before: [stdout.trim(), '-E', SCRIPT] };
		return { why: error?.message || stderr.trim() || 'LuaJIT is not installed' };
	};
	return (command) => {
		if (!guard) {
			guard = find();
			if (guard.why) say(`  a mutant can signal every process of this user here: ${guard.why}`);
		}
		return [...(guard.before || []), ...command];
	};
}

module.exports = { isolated: isolator(), isolator };
