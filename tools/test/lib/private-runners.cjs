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
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** The variable that gives a test the owner of its copies. */
const OWNER_VARIABLE = 'ERGOPTI_TEST_RUN_OWNER';
const RUNNER = /^\.ergopti_[a-z_]+_child_(?:wine(\d+)-(\d+)_)?\d+_\d+_\d+\.ahk$/;

/** The owner of what one desktop of this process runs. */
const ownerOf = (desktop) => `wine${process.pid}-${desktop.index}`;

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
		const mine = Number(pid) === process.pid;
		const left = mine
			? stopped !== null && Number(desktop) === stopped.index
			: pid === undefined || !fs.existsSync(path.join('/proc', pid));
		// Another run of the same checkout may have deleted it first.
		if (left) fs.rmSync(path.join(tests, name), { force: true });
		return left;
	});
}

module.exports = { OWNER_VARIABLE, ownerOf, removeLeftRunners };
