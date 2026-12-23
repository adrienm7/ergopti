// tools/test/lib/updater-run-end.cjs

/**
 * ==============================================================================
 * MODULE: End of a Native Updater Run
 * DESCRIPTION:
 * The one way the native updater runners end: signal handlers off, copies of
 * the source removed, evidence kept.
 *
 * FEATURES & RATIONALE:
 * 1. One owner: the archive and the temporary-file runners make the same two
 *    copies, so they give them back through the same function.
 * 2. Outside the managed HTTP runner, which other tests load alone from a
 *    snapshot and which therefore requires no repository module.
 * ==============================================================================
 */

'use strict';

const { hasRetainedPhases } = require('../run-linux-managed-http-native.cjs');
const { discardCopies } = require('./scratch-copies.cjs');

/**
 * Ends the run of an updater runner. While a phase is still held, its signal
 * handler and every file stay: only the phase owner retires them. Otherwise the
 * two source copies go (the receipts name their commit); all evidence stays.
 * @param {() => void} cancel The signal handler of the run.
 * @param {string} [work] Its private work folder, when the run made one.
 */
function endUpdaterRun(cancel, work) {
	if (hasRetainedPhases()) return;
	process.removeListener('SIGTERM', cancel);
	process.removeListener('SIGINT', cancel);
	if (work) discardCopies(work, ['repository', 'snapshot']);
}

module.exports = { endUpdaterRun };
