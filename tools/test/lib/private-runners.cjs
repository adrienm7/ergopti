// tools/test/lib/private-runners.cjs

/**
 * ==============================================================================
 * MODULE: Private Runners Left Behind
 * DESCRIPTION:
 * Some Windows tests run a copy of run_all.ahk beside it, in a process of their
 * own, and delete it when that process ends. A run stopped by its budget, a stall
 * or a kill never reaches that deletion, and the copy stayed in the checkout.
 *
 * FEATURES & RATIONALE:
 * 1. Each copy names its owner: this process and one Wine desktop. A copy goes
 *    once its desktop is stopped, or once no process answers for it, so a run
 *    beside this one keeps the copies it still needs.
 * 2. A copy without an owner comes from a run started on a real Windows, which
 *    cleans its own (_TestPrivateRunnersSweep), or from a checkout older than
 *    the names: nothing on a Linux host runs it.
 * 3. The test that boots the entry file writes beside it and replaces the user's
 *    forwarding file for the time of a boot. It keeps what it sets aside beside it
 *    and its lock folder names its owner: a stopped boot is put back by the same rule.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** The variable that gives a test the owner of its copies. */
const OWNER_VARIABLE = 'ERGOPTI_TEST_RUN_OWNER';
const RUNNER = /^\.ergopti_[a-z_]+_child_(?:wine(\d+)-(\d+)_)?\d+_\d+_\d+\.ahk$/;

/** What a boot of the entry file changes: the same names as in test_entry_boot.ahk. */
const ENTRY_BOOT = Object.freeze({
	aside: ['ai_off', 'paths.toml', 'personal_shortcuts.ahk'],
	stub: 'personal_shortcuts.ahk',
	placeholder: '; Private test forwarding include.\n',
	scripts: ['.ergopti_entry_probe.tmp', '.ergopti_entry_released.tmp']
});

/** The owner of what one desktop of this process runs. */
const ownerOf = (desktop) => `wine${process.pid}-${desktop.index}`;

/** Whether nothing answers any more for what a desktop of a process left. */
function isLeft(pid, desktop, stopped) {
	if (Number(pid) === process.pid) return stopped !== null && Number(desktop) === stopped.index;
	return !fs.existsSync(path.join('/proc', pid));
}

/**
 * Puts back what a stopped boot of the entry file changed (_EB_Run, test_entry_boot.ahk).
 * @param {string} driver The folder of the entry file.
 * @param {object} [stopped] A desktop of this process where nothing runs.
 * @returns {boolean} Whether there was something to put back.
 */
function putBackEntryBoot(driver, stopped = null) {
	const generated = path.join(driver, '_generated');
	const lock = path.join(generated, 'entry_boot.lock');
	const record = path.join(lock, 'owner');
	// Written first: without it the boot had changed nothing yet, or has just ended.
	const owner = fs.existsSync(record) ? fs.readFileSync(record, 'utf8') : '';
	const [, pid, desktop] = /^wine(\d+)-(\d+)$/.exec(owner) || [];
	if (pid === undefined || !isLeft(pid, desktop, stopped)) return false;
	for (const name of ENTRY_BOOT.aside) {
		const file = path.join(generated, name);
		if (!fs.existsSync(`${file}.kept`)) continue;
		fs.rmSync(file, { recursive: true, force: true });
		fs.renameSync(`${file}.kept`, file);
	}
	const stub = path.join(generated, ENTRY_BOOT.stub);
	if (fs.existsSync(stub) && fs.readFileSync(stub, 'utf8') === ENTRY_BOOT.placeholder)
		fs.rmSync(stub);
	for (const script of ENTRY_BOOT.scripts) fs.rmSync(path.join(driver, script), { force: true });
	fs.rmSync(lock, { recursive: true, force: true });
	return true;
}

/**
 * Deletes the copies nobody runs any more.
 * @param {string} tests The folder of run_all.ahk.
 * @param {object} [stopped] A desktop of this process where nothing runs.
 * @returns {string[]} Their names.
 */
function removeLeftRunners(tests, stopped = null) {
	return fs.readdirSync(tests).filter((name) => {
		const [found, pid, desktop] = RUNNER.exec(name) || [];
		if (!found) return false;
		const left = pid === undefined || isLeft(pid, desktop, stopped);
		// Another run of the same checkout may have deleted it first.
		if (left) fs.rmSync(path.join(tests, name), { force: true });
		return left;
	});
}

module.exports = { OWNER_VARIABLE, ownerOf, putBackEntryBoot, removeLeftRunners };
