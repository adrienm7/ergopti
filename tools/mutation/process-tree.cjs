// tools/mutation/process-tree.cjs

/**
 * ==============================================================================
 * MODULE: Process Trees of a Mutation Run
 * DESCRIPTION:
 * Ends a test and everything it started, the processes that left its group too.
 *
 * FEATURES & RATIONALE:
 * 1. A mutant can leave a test waiting on a process started in a group of its
 *    own, which ending the test's group does not reach.
 * 2. The descendants are found while their parents still run: an orphan has no
 *    link left to the test. Each one is frozen before the next look, so that it
 *    cannot start another meanwhile.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');

const LIST_BYTES = 16 * 1024 * 1024;

/** Sends a signal to a process or a group that may have ended already. */
function signal(id, name) {
	try {
		process.kill(id, name);
	} catch (error) {
		if (error.code !== 'ESRCH') throw error;
	}
}

/** Every running process that descends from one. */
function descendants(root) {
	const listed = spawnSync('ps', ['-A', '-o', 'pid=,ppid='], {
		encoding: 'utf8',
		maxBuffer: LIST_BYTES
	});
	if (listed.error) throw listed.error;
	if (listed.status !== 0) throw new Error(`ps cannot list the processes: ${listed.stderr}`);
	const children = new Map();
	for (const row of listed.stdout.split('\n')) {
		const [pid, parent] = row.trim().split(/\s+/).map(Number);
		if (!pid) continue;
		if (!children.has(parent)) children.set(parent, []);
		children.get(parent).push(pid);
	}
	const found = [root];
	for (const pid of found) found.push(...(children.get(pid) || []));
	return found.slice(1);
}

/**
 * Kills a process started in a group of its own, with all its descendants.
 * @param {number} pid The group leader, still running.
 */
function stopTree(pid) {
	if (process.platform === 'win32') {
		// Status 128: it had ended already.
		spawnSync('taskkill', ['/T', '/F', '/PID', String(pid)]);
		return;
	}
	const frozen = new Set();
	signal(-pid, 'SIGSTOP');
	for (let fresh = true; fresh; ) {
		fresh = false;
		for (const child of descendants(pid)) {
			if (frozen.has(child)) continue;
			signal(child, 'SIGSTOP');
			frozen.add(child);
			fresh = true;
		}
	}
	for (const child of frozen) signal(child, 'SIGKILL');
	signal(-pid, 'SIGKILL');
}

module.exports = { stopTree };
