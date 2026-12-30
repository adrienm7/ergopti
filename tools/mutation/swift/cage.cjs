// tools/mutation/swift/cage.cjs

/**
 * ==============================================================================
 * MODULE: Caged Launcher Tests
 * DESCRIPTION:
 * Lays a build of the launcher's tests out as Xcode does and runs some of its
 * tests in cage.sh, with what the run left beside the program.
 * ==============================================================================
 */

'use strict';

const { spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const CAGE = path.join(__dirname, 'cage.sh');
const TEST_PROGRAM = 'Tests.xctest/tests';
const ACTIVE = 'mutation-active';
const REACHED = 'mutation-reached';
const NEEDS_MAC = 'mutation-needs-mac';
const OUTPUT_BYTES = 64 * 1024 * 1024;
// One byte per part of the woven sources, far above the 30,000 of the launcher.
const REACHED_BYTES = 1024 * 1024;

/** Turns a mutant on, or every mutant off with zero. */
function activate(folder, id) {
	fs.writeFileSync(path.join(folder, ACTIVE), String(id));
}

/** Asks a staged build to note the parts it goes through, from none. */
function watchReached(folder) {
	fs.writeFileSync(path.join(folder, REACHED), Buffer.alloc(REACHED_BYTES));
}

/** The parts a staged build went through since. */
function readReached(folder) {
	const parts = [];
	fs.readFileSync(path.join(folder, REACHED)).forEach((ran, site) => ran && parts.push(site));
	return parts;
}

/** Copies the programs of a build beside each other and beside their switch. */
function stage(products, folder, { program, bundle }) {
	fs.mkdirSync(path.join(folder, path.dirname(TEST_PROGRAM)), { recursive: true });
	for (const [name, own] of [
		[program, program],
		[bundle, TEST_PROGRAM]
	]) {
		fs.copyFileSync(path.join(products, name), path.join(folder, own));
		// As a build leaves it on a Mac: the launcher refuses a program its group may change.
		fs.chmodSync(path.join(folder, own), 0o755);
	}
	activate(folder, 0);
	return folder;
}

/** Every test of a staged build, as the program names them. */
function listTests(folder) {
	const { status, stdout } = spawnSync(path.join(folder, TEST_PROGRAM), ['--list-tests'], {
		encoding: 'utf8',
		maxBuffer: OUTPUT_BYTES
	});
	const names = (stdout || '').match(/^\w+\.\w+\/\w+$/gm);
	if (status !== 0 || !names) throw new Error('the test program lists no test');
	return names;
}

/**
 * Runs some tests of a staged build.
 * @param {string} folder The staged build.
 * @param {string[]} tests Their names.
 * @param {number} timeoutMs
 * @param {{reach?: boolean}} [options] Whether to keep the mutants the tests reach.
 * @returns {Promise<{status: number|null, timedOut: boolean, needsMac: boolean, output: string, reached: number[]}>}
 */
function caged(folder, tests, timeoutMs, { reach = false } = {}) {
	const reached = path.join(folder, REACHED);
	const mark = path.join(folder, NEEDS_MAC);
	fs.rmSync(mark, { force: true });
	if (reach) watchReached(folder);
	else fs.rmSync(reached, { force: true });
	return new Promise((resolve, reject) => {
		const child = spawn(CAGE, [folder, path.join(folder, TEST_PROGRAM), tests.join(',')], {
			stdio: ['ignore', 'pipe', 'pipe']
		});
		let output = '';
		for (const stream of [child.stdout, child.stderr])
			stream.on('data', (text) => {
				if (output.length < OUTPUT_BYTES) output += text;
			});
		let timedOut = false;
		const timer = setTimeout(() => {
			timedOut = true;
			// Everything in the cage dies with it.
			child.kill('SIGKILL');
		}, timeoutMs);
		child.on('error', reject);
		child.on('close', (status) => {
			clearTimeout(timer);
			resolve({
				status,
				timedOut,
				needsMac: fs.existsSync(mark),
				output,
				reached: reach ? readReached(folder) : []
			});
		});
	});
}

module.exports = { REACHED, activate, caged, listTests, readReached, stage, watchReached };
