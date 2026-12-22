// tools/test/lib/ci-lane-needs.cjs

/** What each lane caller of ci.yml waits for, shared by the pipeline contracts. */
'use strict';

/**
 * The jobs of ci.yml a lane caller waits for: the release plan, the formatter
 * and, for Windows alone, the load check of its driver under Wine.
 * @param {string} lane core, windows, macos or linux.
 * @returns {string[]} Job ids in the order ci.yml lists them.
 */
module.exports = function laneNeeds(lane) {
	return ['validate', 'prepare-common', ...(lane === 'windows' ? ['windows-load'] : [])];
};
