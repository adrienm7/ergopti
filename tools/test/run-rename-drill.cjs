// tools/test/run-rename-drill.cjs

/**
 * ==============================================================================
 * MODULE: Rename Drill Gate
 * DESCRIPTION:
 * Runs on this Linux host, side by side, the two halves of the Rename drill
 * workflow's first job: every movable root moved, and the application renamed to
 * a dummy name with the folder-migration tests of Linux. Two dev runs were red in
 * a gate of the renamed tree that nothing ran before the push.
 *
 * FEATURES & RATIONALE:
 * 1. The drill copies the last commit, so a change not committed yet is not in it.
 * 2. The gates of Windows and macOS stay in CI, and so does the site build of the
 *    moved tree, which Common runs.
 * 3. Each half works in a scratch folder removed at the end, 900 MB each.
 *
 * USAGE: npm run test:rename-drill:linux
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { abs, REPO_ROOT } = require('#paths');

const DRILL = path.join(abs('tools.ci'), 'drills', 'rename-drill.cjs');
const HALVES = {
	'every movable root moved': ['--skip-build'],
	'the application renamed': ['--product', '--platform', 'linux']
};

/**
 * Runs one half and prints what it said once it ends.
 * @param {string} name What it does.
 * @param {string[]} args Arguments of the drill.
 * @param {string} folder The folder of its scratch copy.
 * @returns {Promise<boolean>} Whether it passed.
 */
function half(name, args, folder) {
	const started = Date.now();
	return new Promise((resolve, reject) => {
		const child = spawn(
			process.execPath,
			[DRILL, ...args, '--scratch', path.join(folder, 'tree')],
			{
				cwd: REPO_ROOT,
				stdio: ['ignore', 'pipe', 'pipe']
			}
		);
		const said = [];
		for (const stream of [child.stdout, child.stderr]) stream.on('data', (part) => said.push(part));
		child.on('error', reject);
		child.on('close', (status, signal) => {
			const seconds = ((Date.now() - started) / 1000).toFixed(0);
			if (status !== 0) process.stdout.write(Buffer.concat(said));
			console.log(
				`rename drill, ${name}: ${status === 0 ? 'passed' : `failed (${signal || status})`} in ${seconds} s`
			);
			resolve(status === 0);
		});
	});
}

async function main() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-rename-drill-'));
	try {
		const passed = await Promise.all(
			Object.entries(HALVES).map(([name, args], index) => {
				const own = path.join(folder, String(index));
				fs.mkdirSync(own);
				return half(name, args, own);
			})
		);
		if (!passed.every(Boolean)) process.exitCode = 1;
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
