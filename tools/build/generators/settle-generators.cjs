// tools/build/generators/settle-generators.cjs

/**
 * ==============================================================================
 * MODULE: Generators At Once
 * DESCRIPTION:
 * Runs every registered generator, as many at once as the host has cores, and
 * tells whether that proves the generated files current. `npm run gen` and the
 * no-drift guard ask it first, and run the registry in its order when it does not.
 *
 * FEATURES & RATIONALE:
 * 1. No list of what each generator reads from another, which would fall behind.
 *    A pass where every generator ends well and no output is touched proves the
 *    result of the declared order: each of them read the files that order gives
 *    it, and had nothing to write.
 * 2. A pass that writes proves nothing: a generator may have read a file before
 *    another one wrote it. The next pass starts from what it left.
 * 3. An output is touched when its inode, size or a date changes, so a file
 *    written and put back within one pass counts. generated-writes.cjs leaves an
 *    identical file alone.
 * 4. A failure is judged by the ordered run, which also prints it.
 *
 * USAGE: node settle-generators.cjs, exit code 0 when all is current
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile, execFileSync } = require('node:child_process');
const { promisify } = require('node:util');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { GENERATORS, allOutputs } = require('./generators.cjs');
const { generatorCommand } = require('./run-generator.cjs');

// One pass writes what is stale, the next one finds nothing left to write.
const PASSES = 2;
const UNSETTLED = 3;

/**
 * What tells that a file was written since.
 * @param {string[]} files Repository-relative paths.
 * @param {string} root The checkout.
 * @returns {string}
 */
function signature(files, root) {
	return files
		.map((file) => {
			const stat = fs.statSync(path.join(root, file), { bigint: true, throwIfNoEntry: false });
			return stat ? [stat.ino, stat.size, stat.mtimeNs, stat.ctimeNs].join(' ') : 'absent';
		})
		.join('\n');
}

/**
 * Runs every generator once; whether each ended well.
 * @param {string[]} scripts Paths relative to the tools folder.
 * @param {(script: string) => Promise<unknown>} start Runs one.
 * @param {number} jobs How many at once.
 * @returns {Promise<boolean>}
 */
async function passes(scripts, start, jobs) {
	const waiting = [...scripts];
	let isWell = true;
	const worker = async () => {
		for (let script = waiting.shift(); script; script = waiting.shift())
			await start(script).catch(() => {
				isWell = false;
			});
	};
	await Promise.all(Array.from({ length: jobs }, worker));
	return isWell;
}

/**
 * Runs the generators until a pass changes nothing.
 * @param {object} [io] Boundaries, the repository's own by default.
 * @param {string[]} [io.scripts] Generators, relative to the tools folder.
 * @param {string[]} [io.outputs] The files they write.
 * @param {(script: string) => Promise<unknown>} [io.start] Runs one.
 * @param {string} [io.root] The checkout.
 * @param {number} [io.jobs] How many at once.
 * @returns {Promise<boolean>} Whether the outputs are proved current.
 */
async function settle({
	scripts = GENERATORS.map(({ script }) => script),
	outputs = allOutputs(),
	start = (script) => promisify(execFile)(...generatorCommand(script)),
	root = REPO_ROOT,
	jobs = os.availableParallelism()
} = {}) {
	for (let pass = 0; pass < PASSES; pass++) {
		const before = signature(outputs, root);
		const isWell = await passes(scripts, start, jobs);
		if (!isWell) return false;
		if (signature(outputs, root) === before) return true;
	}
	return false;
}

/**
 * Runs the generators at once from a synchronous script.
 * @returns {boolean} Whether the outputs are proved current; if not, run them in order.
 */
function settleGenerators() {
	try {
		execFileSync(process.execPath, [__filename], { cwd: REPO_ROOT, stdio: 'pipe' });
		return true;
	} catch (error) {
		if (error.status === UNSETTLED) return false;
		throw error;
	}
}

module.exports = { settle, settleGenerators };

if (require.main === module)
	settle().then((isSettled) => {
		process.exitCode = isSettled ? 0 : UNSETTLED;
	});
