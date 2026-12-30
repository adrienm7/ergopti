// tools/test/lib/ci-beside-jobs.cjs

/**
 * ==============================================================================
 * MODULE: Jobs Beside The Lanes
 * DESCRIPTION:
 * What ci.yml runs beside its lanes and the release, written apart from the
 * workflow: the checks and the watch a complete run adds, and the site a dev push
 * sends, and the phone keyboards. The tests of the run's graph read it.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../../lib/repo-paths.cjs');
const { matching } = require('../../lib/path_pattern.cjs');

const COMPLETE = "needs.validate.outputs.complete == 'true' && (inputs.os_lanes || 'all') == 'all'";

/** Each job: its display name, what it needs, when it runs, and whether Release waits for it. */
const BESIDE = Object.freeze({
	complete: { name: 'Complete checks', needs: ['validate'], when: COMPLETE, awaited: true },
	// A test red in some rounds only is no fault of the commit.
	unstable: { name: 'Unstable tests', needs: ['validate'], when: COMPLETE, awaited: false },
	// The ledger was measured on another host than the one that compares.
	'lua-coverage': { name: 'Lua coverage', needs: ['validate'], when: COMPLETE, awaited: false },
	// Its red is the run's, and the next push carries it; the other systems still publish.
	android: {
		name: 'Android',
		needs: ['validate'],
		when: "needs.validate.outputs.android == 'true'",
		awaited: false
	},
	ios: {
		name: 'iOS',
		needs: ['validate'],
		when: "needs.validate.outputs.ios == 'true'",
		awaited: false
	},
	// It starts a watch that outlives the run, and must not hold it.
	follow: {
		name: 'Watch for jobs GitHub never starts',
		needs: ['validate'],
		when: "needs.validate.outputs.complete == 'true'",
		awaited: false
	},
	'dev-site': {
		name: 'Publish the development site',
		needs: ['validate', 'core'],
		when: "github.event_name == 'push' && github.ref == 'refs/heads/dev'",
		awaited: false
	}
});
const isBeside = (id) => Object.hasOwn(BESIDE, id);

/** When each of them runs, by job. */
const CONDITIONS = Object.freeze(
	Object.fromEntries(Object.entries(BESIDE).map(([id, { when }]) => [id, when]))
);

/**
 * The workflows those jobs call. Each also runs by itself and has a test of its own;
 * they hold no stage of a lane, so the lookups of the pipeline leave them out.
 */
const WORKFLOWS = Object.freeze(
	['ci-complete.yml', 'unstable-tests.yml', 'lua-coverage.yml'].map((name) =>
		repoPaths.rel('github.workflows', name)
	)
);

/**
 * They saw that every pause of the Windows driver was refused while nothing waited
 * for them (2026-12-26): Release waits for the complete checks, so they belong there.
 * @param {Record<string, object>} jobs The jobs of the complete checks.
 * @returns {string[]} Why a release could go out without the live checks.
 */
function liveCheckProblems(jobs) {
	const live = jobs['windows-live'] || {};
	const drives = (live.steps || []).filter((step) =>
		matching`^node {tools.maintainer}/windows-live-checks\.cjs(?= ).* --strict$`.test(
			step.run || ''
		)
	);
	const unconditional = [live, ...drives].every(
		(part) => part.if === undefined && part['continue-on-error'] === undefined
	);
	return /^windows-/.test(live['runs-on'] || '') && drives.length === 1 && unconditional
		? []
		: ['a release must wait for the live checks of the real Windows driver'];
}

module.exports = { BESIDE, CONDITIONS, WORKFLOWS, isBeside, liveCheckProblems };
