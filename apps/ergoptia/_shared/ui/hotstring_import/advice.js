// _shared/ui/hotstring_import/advice.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Advice
 * DESCRIPTION:
 * What a migration teaches beyond the import itself (maintainer, 2026-12-21,
 * from the testimonials of users who carried years of snippets): duplicates
 * to clean up and triggers that will fire at the wrong time, each with a
 * better trigger to consider. It reads a plan (core.js plan()) and the
 * user's hotstrings, and never changes either: the dialog shows the advice
 * and the user decides.
 *
 * FEATURES & RATIONALE:
 * 1. Duplicates: the same text under several triggers (in the import, or
 *    already in the app), and near-duplicates whose texts differ only by
 *    case, spacing or final punctuation.
 * 2. Wrong-time triggers: a word trigger that is a common French or English
 *    word fires whenever that word is typed; an instant trigger that starts
 *    a common word fires inside it. The word list is the frequent words of
 *    the shipped dictionaries (_shared/dictionary/data/dictionaries), above
 *    the frequency of import_sources.json [advice], generated into
 *    _shared/ui/_generated/hotstring_import_words.js.
 * 3. Better triggers: the app's own convention ends a trigger with the
 *    magic key (★), which no word contains; a too-short instant trigger is
 *    flagged too.
 * 4. Lost triggers: an entry another one fires before, with the imported one
 *    of the two to turn off.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT, HOTSTRING_IMPORT_PARTS */
HOTSTRING_IMPORT.registerAdvisor((planned, data, words, settings) => [
	...HOTSTRING_IMPORT_PARTS.adviseTexts(planned, data),
	...HOTSTRING_IMPORT_PARTS.adviseTriggers(planned, words, settings),
	...HOTSTRING_IMPORT_PARTS.adviseLosses(planned, data)
]);
