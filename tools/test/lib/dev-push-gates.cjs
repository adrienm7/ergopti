// tools/test/lib/dev-push-gates.cjs

/**
 * ==============================================================================
 * MODULE: Gates A Dev Push Ran First
 * DESCRIPTION:
 * When verify-change builds the site and moves the roots: the checks that only a dev push
 * ran, and that turned most dev runs red.
 *
 * FEATURES & RATIONALE:
 * 1. The drill is chosen by the filter of its workflow, read from the same file, so the
 *    push and the CI never disagree on what it covers.
 * 2. The site is built only for a file its pages are built from (page-sources.cjs).
 * ==============================================================================
 */

'use strict';

const { expand } = require('#paths');
const { globToRegExp } = require('../../lib/quality/literal-ratchet.cjs');
const { pageSources } = require('../../ci/scope/page-sources.cjs');
const FILTERS = require('../../ci/scope/workflow-path-filters.json');

const DRILL_FILES = FILTERS['rename-drill.yml']['rename-drill'].map((glob) =>
	globToRegExp(expand(glob))
);

/** The rule of the rename drill, in the shape of verify-change's RULES. */
const RENAME_DRILL_RULE = {
	gate: 'rename-drill',
	why: 'the manifests, the maintainer movers or the drill changed: every root is moved and the application renamed in a copy',
	match: (file) => DRILL_FILES.some((pattern) => pattern.test(file))
};

/** The commands of the two gates, in the shape of verify-change's GATE_COMMANDS. */
const DEV_PUSH_COMMANDS = {
	site: { npm: 'test:site' },
	'rename-drill': { npm: 'test:rename-drill:linux', platform: 'linux' }
};

/**
 * Adds the site to a selection when a file its pages are built from changed. Kept out
 * of the selection itself, a table of rules many checks read: what the pages read is
 * searched in the whole checkout, which takes seconds and Git.
 * @param {(files: string[], options?: object) => Map<string, object>} selectGates The
 *   selection of verify-change.
 * @param {object} planner change-impact.cjs, which loads verify-change itself.
 * @returns {(files: string[], options?: object) => Map<string, object>}
 */
function withSiteGate(selectGates, planner) {
	return (files, options) => {
		const selected = selectGates(files, options);
		const pages = pageSources(files, planner);
		if (pages.length > 0)
			selected.set('site', {
				why: "a file the site's pages are built from changed; CI walks and measures the built site",
				sample: pages.slice(0, 3)
			});
		return selected;
	};
}

module.exports = { DEV_PUSH_COMMANDS, RENAME_DRILL_RULE, withSiteGate };
