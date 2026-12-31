// tools/test/test_windows_scripts.cjs

/**
 * ==============================================================================
 * MODULE: Shipped PowerShell Scripts Over a Windows in Memory
 * DESCRIPTION:
 * Runs the tests of windows_scripts/, some at a time. Each runs one shipped
 * script from its own file over doubles of what only Windows has.
 *
 * FEATURES & RATIONALE:
 * 1. Skipped on a real Windows: a call a double missed would write its registry
 *    or its System32. The tests that need the real one stand on their own.
 * 2. A test ends with « PASS »: one that stopped early with status 0 is red.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');

const FOLDER = path.join(__dirname, 'windows_scripts');
const TOGETHER = Math.max(1, Math.min(4, os.availableParallelism()));

/** Runs one test; resolves with what is wrong with it, or null. */
function run(file, compiled) {
	const args = ['-NoProfile', '-NonInteractive', '-File', path.join(FOLDER, file)];
	return new Promise((resolve, reject) => {
		const env = {
			...process.env,
			POWERSHELL_TELEMETRY_OPTOUT: '1',
			ERGOPTI_COMPILED_DOUBLES: compiled
		};
		const child = spawn('pwsh', args, { timeout: HANG_BOUND_MS, env });
		const said = [];
		for (const stream of [child.stdout, child.stderr]) stream.on('data', (part) => said.push(part));
		child.on('error', reject);
		child.on('close', (status, signal) => {
			const text = Buffer.concat(said).toString('utf8').trim();
			resolve(status === 0 && text === 'PASS' ? null : `${file}: ${signal ?? status}\n${text}`);
		});
	});
}

async function main() {
	if (process.platform === 'win32') {
		console.log('[SKIP] These tests stand for a Windows; a real one has its own.');
		return;
	}
	const files = fs.readdirSync(FOLDER).filter((name) => /^test_.*\.ps1$/.test(name));
	assert.ok(files.length > 0, 'the folder holds tests');
	const wrong = [];
	const waiting = files.values();
	const compiled = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-doubles-'));
	try {
		await Promise.all(
			Array.from({ length: TOGETHER }, async () => {
				for (const file of waiting) {
					const why = await run(file, compiled);
					if (why) wrong.push(why);
				}
			})
		);
	} finally {
		fs.rmSync(compiled, { recursive: true, force: true });
	}
	assert.deepEqual(wrong, [], wrong.join('\n\n'));
	console.log(`[OK] ${files.length} tests of the shipped PowerShell scripts.`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
