// _shared/ui/hotstring_palette/search.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search
 * DESCRIPTION:
 * The search of the hotstring palette, shared by the three hosts because each
 * one shows the same page (_shared/ui/hotstring_palette). It reads a query the
 * user types and orders the host's hotstrings: by trigger, output, keyword or
 * « #category », ignoring case and accents. It also reads the two commands the
 * field accepts (« #category » pills and « pause 15 ») and keeps the history
 * the up arrow recalls.
 *
 * FEATURES & RATIONALE:
 * 1. Accent-insensitive: « e » finds « é », « oe » finds « œ », so a search
 *    matches what it reads like on every keyboard layout.
 * 2. A trigger is found by its word: « sig » finds « ,sig » and « sig★ », since
 *    the punctuation and the magic key are how a trigger is typed, not how it
 *    is remembered.
 * 3. One order the user can learn: an exact trigger comes first, every other
 *    match keeps the host's order, so the rows never jump while one types.
 *    With an empty query the user's own hotstrings come first.
 * 4. Pure functions over plain data, so the Node tests replay the vectors of
 *    _shared/tests/corpus/hotstring_palette/search_vectors.json in the same vm
 *    context the page runs in (project-shared-ui-logic-is-a-classic-script).
 *
 * The functions live in search/; this script publishes them.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_SEARCH_PARTS */
// eslint-disable-next-line no-unused-vars
var HotstringPaletteSearch = Object.freeze({
	HISTORY_LIMIT: HOTSTRING_PALETTE_SEARCH_PARTS.HISTORY_LIMIT,
	PAUSE_MAX_MINUTES: HOTSTRING_PALETTE_SEARCH_PARTS.PAUSE_MAX_MINUTES,
	fold: HOTSTRING_PALETTE_SEARCH_PARTS.fold,
	triggerWord: HOTSTRING_PALETTE_SEARCH_PARTS.triggerWord,
	parse: HOTSTRING_PALETTE_SEARCH_PARTS.parse,
	search: HOTSTRING_PALETTE_SEARCH_PARTS.search,
	categoryPrefix: HOTSTRING_PALETTE_SEARCH_PARTS.categoryPrefix,
	categorySuggestions: HOTSTRING_PALETTE_SEARCH_PARTS.categorySuggestions,
	acceptCategory: HOTSTRING_PALETTE_SEARCH_PARTS.acceptCategory,
	pauseMinutes: HOTSTRING_PALETTE_SEARCH_PARTS.pauseMinutes,
	remember: HOTSTRING_PALETTE_SEARCH_PARTS.remember
});
