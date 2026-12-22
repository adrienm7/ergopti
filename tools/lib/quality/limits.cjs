// tools/lib/quality/limits.cjs

/**
 * ==============================================================================
 * MODULE: Code Quality Limits
 * DESCRIPTION:
 * The one declaration of the structural thresholds of skill quality-bar that
 * the code quality ratchet measures. The ratchet holds today's counts, so a
 * lower threshold later re-baselines instead of passing silently.
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({
	/** Lines above which a file is long; each further LONG_FILE_STEP lines counts once more. */
	FILE_LINES: 500,
	LONG_FILE_STEP: 100,
	/** Lines above which a function is long. */
	FUNCTION_LINES: 80,
	/** McCabe complexity above which a function is complex. */
	FUNCTION_COMPLEXITY: 15,
	/** Tokens a duplicated run must span to count as a clone. */
	CLONE_TOKENS: 80,
	/** Characters of one clone-window hash (48 bits of SHA-1: no collision across the tree). */
	HASH_CHARS: 8
});
