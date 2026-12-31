// tools/test/lib/ahk-live-driver.cjs

/**
 * ==============================================================================
 * MODULE: The Real Windows Driver Beside A Script That Strikes Keys
 * DESCRIPTION:
 * Boots a copy of the driver under Wine, runs a second script beside it on the same
 * desktop, and gives back what that script wrote down.
 *
 * FEATURES & RATIONALE:
 * 1. The keys must come from another process: the driver ignores what it sends.
 * 2. Files tell the two scripts apart, named after one ledger both find in their
 *    environment: `.end` stops the driver, `.report` is what the test reads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { createDriver } = require('../../dev/ahk/bench-ahk-reload.cjs');
const {
	interpreterPath,
	launchCommand,
	removeStart
} = require('../../dev/ahk/bench-ahk-keystroke.cjs');
const { STARTUP_SCRATCH_REMOVAL } = require('./ahk-startup-fixture.cjs');

const TRAY_ICON = '\n\t\tA_IconHidden := false';

/** Runs one script in a folder of its own, and resolves once it ended. */
function runScript({ ahk, desktop, scratch, folder, variables }, wrapper) {
	const own = fs.mkdtempSync(path.join(scratch, 'run-'));
	const { command, args } = launchCommand({ ahk, wrapper, scratch: own, wine: true }, variables);
	const child = spawn(command, args, {
		cwd: folder,
		env: { ...process.env, ...desktop, ...variables },
		stdio: 'inherit'
	});
	return new Promise((resolve, reject) => child.once('exit', resolve).once('error', reject));
}

/**
 * @param {{ahk: string, desktop: NodeJS.ProcessEnv, ledger: string, driver: string,
 *   beside: string, configure: (folder: string) => void,
 *   explain: (fixture: string, ledger: string) => string}} options The variable that
 *   names the ledger, the text of the two scripts, what writes the configuration, and
 *   what says why there is no report.
 * @returns {Promise<string[]>} The lines of the report.
 */
async function besideTheDriver({ ahk, desktop, ledger, driver, beside, configure, explain }) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-live-driver-'));
	const { code, fixture } = createDriver(scratch, { wine: true });
	try {
		removeStart(code.windows, TRAY_ICON);
		configure(path.join(fixture, 'config', 'autohotkey'));
		const scripts = [
			[path.join(code.windows, '.ergopti_live_driver.ahk'), driver],
			[path.join(scratch, 'beside.ahk'), beside]
		];
		for (const [file, text] of scripts) fs.writeFileSync(file, text);
		const base = path.join(scratch, 'ledger');
		const variables = {
			LOCALAPPDATA: interpreterPath(fixture, true),
			[ledger]: interpreterPath(base, true)
		};
		const run = { ahk, desktop, scratch, folder: code.windows, variables };
		await Promise.all(scripts.map(([file]) => runScript(run, file)));
		assert(fs.existsSync(`${base}.report`), explain(fixture, base));
		return fs.readFileSync(`${base}.report`, 'utf8').trim().split('\n');
	} finally {
		code.close();
		// Delete only the exact fresh mkdtemp tree owned by this invocation.
		await fs.promises.rm(scratch, STARTUP_SCRATCH_REMOVAL);
	}
}

module.exports = { besideTheDriver };
