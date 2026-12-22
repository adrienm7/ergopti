// tools/test/lib/gate-interruption.cjs

/**
 * ==============================================================================
 * MODULE: Gate Interruption
 * DESCRIPTION:
 * Tells a gate stopped from outside from one that failed on its own.
 * verify-change must end at once with a failing status in the first case, so
 * that an interrupted pre-push hook never lets the push through.
 * ==============================================================================
 */

'use strict';

// The exit status of a run stopped by Ctrl+C or a kill, as a shell reports SIGINT.
const INTERRUPTED_EXIT = 130;
// Exit statuses of a child stopped from outside: 128 + SIGINT, SIGTERM or
// SIGKILL from a POSIX shell, and Windows' STATUS_CONTROL_C_EXIT.
const INTERRUPTED_STATUSES = new Set([INTERRUPTED_EXIT, 137, 143, 0xc000013a]);

/**
 * Whether a gate was stopped from outside.
 * @param {object} result spawnSync-like result.
 * @returns {boolean} Whether the gate was interrupted.
 */
function wasInterrupted(result) {
	return Boolean(result.signal) || INTERRUPTED_STATUSES.has(result.status);
}

module.exports = { INTERRUPTED_EXIT, wasInterrupted };
