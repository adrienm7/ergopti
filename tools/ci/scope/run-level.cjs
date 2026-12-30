// tools/ci/scope/run-level.cjs

/**
 * ==============================================================================
 * MODULE: CI Run Level
 * DESCRIPTION:
 * Decides whether a CI run may keep to what its changes reach or runs
 * everything. The change impact planner decides with it, and the persisted plan
 * is checked against it before anything is published.
 *
 * FEATURES & RATIONALE:
 * 1. A manual run of a branch chooses: `changed` compares the branch with the
 *    point where it left its base, so several branches are proven at once, each
 *    by its own tests alone; `complete` leaves nothing out.
 * 2. main, dev started by hand and every publishing run are complete whatever
 *    was chosen: a narrowed run proves nothing of what it did not run.
 * ==============================================================================
 */

'use strict';

const CHANGED = 'changed';
const COMPLETE = 'complete';
const SCOPES = Object.freeze([CHANGED, COMPLETE]);
const BRANCH = /^refs\/heads\//;
/** The branches a release leaves from: their manual runs are proofs of dev and main. */
const RELEASE_REFS = Object.freeze(['refs/heads/dev', 'refs/heads/main']);

/**
 * Whether a run may narrow to its changes.
 * @param {{event: string, ref: string, release: string, scope?: string}} run
 *   scope: the choice of a manual run, which alone reads it.
 * @returns {{narrow: boolean, reason: string}}
 */
function narrowing({ event, ref, release, scope }) {
	if (release !== 'false') return { narrow: false, reason: 'a publishing run runs every lane' };
	if (event === 'pull_request') return { narrow: true, reason: 'pull request' };
	if (event === 'push' && ref === 'refs/heads/dev') return { narrow: true, reason: 'dev push' };
	if (event !== 'workflow_dispatch')
		return { narrow: false, reason: 'only a dev push or a pull request narrows the lanes' };
	if (!SCOPES.includes(scope)) throw new Error('Invalid manual CI scope: ' + scope);
	if (scope === COMPLETE) return { narrow: false, reason: 'a complete manual run' };
	if (!BRANCH.test(ref) || RELEASE_REFS.includes(ref))
		return { narrow: false, reason: 'only the manual run of a working branch narrows the lanes' };
	return { narrow: true, reason: 'manual run of a branch' };
}

module.exports = { CHANGED, COMPLETE, narrowing };
