// tools/mutation/go-wine.cjs

/**
 * ==============================================================================
 * MODULE: Windows Tests Of Go Under Wine
 * DESCRIPTION:
 * Runs the test binaries Go compiles for Windows on a Linux host.
 *
 * FEATURES & RATIONALE:
 * 1. Go compiles for Windows from any system, and Wine runs what it compiled: the
 *    files only Windows builds get a verdict without a Windows computer.
 * 2. The Wine folder is the lane's own and goes with it: no setting of the user's
 *    decides a verdict, and nothing a test leaves reaches another run of the tool.
 * 3. Wine keeps the temporary folder of its own registry whatever the environment
 *    says, so the runs of one lane share it. A test must take a folder of its own
 *    there (`t.TempDir()`).
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const path = require('node:path');
const { reachesWindows, wineServer, wineVersion } = require('../test/lib/wine-host.cjs');

const BOOT_TIMEOUT_MS = 180000;

/** The Wine of this host, or null when nothing here runs a Windows program. */
const wineHere = () => (process.platform === 'linux' ? wineVersion() : null);

/** One Wine folder, for the time a lane is open. */
class GoWine {
	/** @param {string} folder Where the Wine folder is made. */
	constructor(folder) {
		const inherited = Object.entries(process.env).filter(([name]) => reachesWindows(name));
		this.env = {
			...Object.fromEntries(inherited),
			WINEPREFIX: path.join(folder, 'wine'),
			WINEDEBUG: '-all',
			// No Mono, Gecko or menu of the desktop: no test needs them.
			WINEDLLOVERRIDES: 'mscoree=;mshtml=;winemenubuilder.exe='
		};
		this.must('wineboot', ['--init'], { timeout: BOOT_TIMEOUT_MS });
	}

	/** Runs a command to its end and returns its output, or fails with what it said. */
	must(command, args, options = {}) {
		const result = spawnSync(command, args, { encoding: 'utf8', ...options, env: this.env });
		if (result.error) throw new Error(`${command} could not run: ${result.error.message}`);
		if (result.status !== 0)
			throw new Error(`${command} ${args[0]} failed:\n${result.stdout}${result.stderr}`);
		return result.stdout;
	}

	/** Ends every Windows program of the folder. */
	close() {
		// Nothing to tell: it fails when none is left.
		spawnSync(wineServer(), ['--kill'], { env: this.env, stdio: 'ignore' });
	}
}

module.exports = { GoWine, wineHere };
