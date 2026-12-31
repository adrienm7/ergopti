// tools/ci/scope/complete-only.cjs

/**
 * ==============================================================================
 * MODULE: What Only a Complete Run Checks
 * DESCRIPTION:
 * The checks a narrowed run leaves to the complete run of CI: main, a prerelease
 * and a manual run whose scope is complete. The run summary of a push names them, so that nothing is
 * left out silently (maintainer, 2026-12-24).
 * ==============================================================================
 */

'use strict';

/** Each check left out, as the summary shows it. */
const COMPLETE_ONLY = Object.freeze([
	'Screen readers: NVDA, VoiceOver and Orca',
	'The real Windows driver used as a person does: menus, dialogs, keys, a pause, a reload',
	'Rename drill on the three systems',
	'Linux layout installer on every distribution',
	'Update of the published macOS applications',
	'Slow macOS cells: archive update controls and lease silence (when started by hand)',
	'Linux on the other distributions, and the package formats beside .deb, AppImage and archive',
	'Unstable tests: every suite, several times, in random order'
]);

module.exports = { COMPLETE_ONLY };
