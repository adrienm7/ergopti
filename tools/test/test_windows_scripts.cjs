// tools/test/test_windows_scripts.cjs

/**
 * ==============================================================================
 * MODULE: Shipped PowerShell Scripts Over a Windows in Memory
 * DESCRIPTION:
 * Runs the tests of windows_scripts/, some at a time. Each runs one shipped
 * script from its own file over doubles of what only Windows has.
 *
 * FEATURES & RATIONALE:
 * 1. On a real Windows only the tests of ON_WINDOWS run, under Windows PowerShell
 *    5.1, which is what the application starts there: they ask it for nothing, and
 *    judge what .NET Framework and its parser make of an address. In the others a
 *    call a double missed would write the registry or System32, and most doubles
 *    need what 5.1 does not have (libc, /proc, the .NET of today).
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
const ON_WINDOWS = [
	'test_network_route_plan.ps1',
	'test_network_routes.ps1',
	'test_network_rules.ps1'
];
// One of them gives a lookup little time: on Windows it shares its host with no other.
const TOGETHER =
	process.platform === 'win32' ? 1 : Math.max(1, Math.min(4, os.availableParallelism()));

/** The PowerShell that runs the tests here, and what it needs around it. */
function host(compiled) {
	if (process.platform !== 'win32')
		return { program: 'pwsh', env: { ERGOPTI_COMPILED_DOUBLES: compiled } };
	const home = path.join(process.env.SystemRoot, 'System32', 'WindowsPowerShell', 'v1.0');
	// Started below a PowerShell 7, 5.1 would inherit the folder of modules it cannot load.
	const env = { PSModulePath: path.join(home, 'Modules'), ERGOPTI_SCRIPT_TEST_ASKS_NOTHING: '1' };
	return { program: path.join(home, 'powershell.exe'), env };
}

/** Runs one test; resolves with what is wrong with it, or null. */
function run(file, { program, env: around }) {
	const args = ['-NoProfile', '-NonInteractive', '-File', path.join(FOLDER, file)];
	return new Promise((resolve, reject) => {
		const env = {
			...process.env,
			POWERSHELL_TELEMETRY_OPTOUT: '1',
			...around
		};
		const child = spawn(program, args, { timeout: HANG_BOUND_MS, env });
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
	const all = fs.readdirSync(FOLDER).filter((name) => /^test_.*\.ps1$/.test(name));
	assert.ok(all.length > 0, 'the folder holds tests');
	const files = process.platform === 'win32' ? ON_WINDOWS : all;
	for (const file of ON_WINDOWS) assert.ok(all.includes(file), `${file} is not in the folder`);
	const wrong = [];
	const waiting = files.values();
	const compiled = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-doubles-'));
	try {
		await Promise.all(
			Array.from({ length: TOGETHER }, async () => {
				for (const file of waiting) {
					const why = await run(file, host(compiled));
					if (why) wrong.push(why);
				}
			})
		);
	} finally {
		fs.rmSync(compiled, { recursive: true, force: true });
	}
	assert.deepEqual(wrong, [], wrong.join('\n\n'));
	console.log(`[OK] ${files.length} of ${all.length} tests of the shipped PowerShell scripts.`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
