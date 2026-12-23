// tools/lib/french-voice.cjs

/**
 * ==============================================================================
 * MODULE: French Voice of the Site
 * DESCRIPTION:
 * The site's French addresses nobody (maintainer, 2026-12-23): instructions are
 * in the infinitive and the rest is impersonal, so no text says « vous », « tu »
 * or an imperative. The gates of the site's French texts share this rule.
 * ==============================================================================
 */

'use strict';

/** Where a word starts: not after a letter, an apostrophe or a hyphen. */
const EDGE = String.raw`(?<![\p{L}\p{N}’'-])`;
const PERSON = new RegExp(`${EDGE}(?:vous|votre|vos|vôtres?|tu|toi|tes)(?![\\p{L}\\p{N}])`, 'giu');
const IMPERATIVE = new RegExp(`${EDGE}\\p{L}{2,}ez(?:-vous)?(?![\\p{L}\\p{N}])`, 'giu');
/** The words in -ez that are no verb, or no longer one. */
const NO_VERB = Object.freeze(['assez', 'chez', 'nez', 'rez', 'rendez-vous']);

/**
 * The words of a French text that address its reader.
 * @param {string} text The text, without its quotations.
 * @returns {string[]} The words as written, in order.
 */
function addressedWords(text) {
	const verbs = (text.match(IMPERATIVE) ?? []).filter(
		(word) => !NO_VERB.includes(word.toLowerCase())
	);
	return [...(text.match(PERSON) ?? []), ...verbs];
}

module.exports = Object.freeze({ addressedWords });
