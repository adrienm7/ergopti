// tools/lib/adb-link.cjs

/**
 * ==============================================================================
 * MODULE: Link To An Emulated Phone
 * DESCRIPTION:
 * Runs adb for what drives a phone, and tells a phone that went away from a program
 * that failed.
 *
 * FEATURES & RATIONALE:
 * 1. The link broke for 0.7 s on 2026-12-30 as a log was read, and the red run
 *    looked like a fault of the keyboard. A read is asked once more; what acts on the
 *    phone never is.
 * 2. On 2026-12-31 the phone closed one question of a run before it answered. adb then
 *    leaves with 255 and says nothing, so the error gives that status.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');

/** An emulated phone sometimes freezes; without a limit, adb then waits until the whole run is stopped. */
const FROZEN_MS = 120000;
/** How long the link to the phone may take to come back; it took 0.7 s the day it broke. */
const BACK_MS = 60000;
/** Whether adb no longer reaches the phone: what it failed to do then says nothing of the keyboard. */
function isCut() {
	const { status, stdout } = spawnSync('adb', ['get-state'], { timeout: FROZEN_MS });
	return status !== 0 || stdout.toString().trim() !== 'device';
}

/** Runs adb; its output, or an error that says what it said. */
function adb(args, options = {}) {
	const result = spawnSync('adb', args, {
		maxBuffer: 64 << 20,
		timeout: FROZEN_MS,
		killSignal: 'SIGKILL',
		...options
	});
	if (result.error) throw result.error;
	if (result.status !== 0)
		throw new Error(
			`${isCut() ? 'The link to the emulated phone is cut, which is no fault of the keyboard. ' : ''}` +
				`adb ${args.join(' ')} failed (${result.status}): ${result.stderr}${result.stdout}`
		);
	return result.stdout;
}

/**
 * Asks the phone what it holds, and once more when the link broke meanwhile: reading changes nothing there. What
 * types, taps or installs never comes here, since a second try would hide a fault.
 */
function read(args) {
	try {
		return adb(args).toString();
	} catch (error) {
		const [said] = error.message.split('\n');
		try {
			adb(['wait-for-device'], { timeout: BACK_MS });
		} catch {
			throw new Error(`The emulated phone went away and did not come back: ${said}`);
		}
		console.log(`::warning::The emulated phone did not answer, it is asked once more: ${said}`);
		return adb(args).toString();
	}
}

/**
 * How many times the phone has started: another count is another start, with an empty log. The property
 * ro.boottime.init says it too, but Android 8 hides it until « adb root »: an empty answer then became a
 * value, and a phone that had never stopped was said to have started again.
 */
function starts() {
	const said = read(['shell', 'settings', 'get', 'global', 'boot_count']).trim();
	if (!/^\d+$/.test(said)) throw new Error(`The phone does not say how often it started: ${said}`);
	return Number(said);
}

module.exports = Object.freeze({ adb, read, starts });
