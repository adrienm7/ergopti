// tools/test/lib/french-impersonal.cjs

/**
 * ==============================================================================
 * MODULE: Impersonal French Detector
 * DESCRIPTION:
 * Finds where a French text addresses the person: a pronoun or possessive of
 * the second person, or a verb in the second person plural (« Réessayez »).
 * The site's and the app's French is impersonal (maintainer, 2026-12-19); the
 * driver catalogue guard and the film captions gate read it from here.
 * ==============================================================================
 */

'use strict';

/** Second-person pronouns and possessives, singular and plural. */
const PERSONAL = new Set([
	'vous',
	'votre',
	'vos',
	'tu',
	'toi',
	'ton',
	'ta',
	'tes',
	'te',
	't’',
	"t'"
]);
/** Words ending in « -ez » that are not a verb in the second person. */
const NOT_VERBS = new Set(['assez', 'chez', 'nez', 'rez', 'rez-de-chaussée']);

/**
 * The words of a value: placeholders, code spans and key names are left out.
 * @param {string} text
 * @returns {string[]}
 */
function words(text) {
	const prose = text
		.replace(/\{[^}]*\}/g, ' ')
		.replace(/`[^`]*`/g, ' ')
		.replace(/<[^>]*>/g, ' ');
	// A word written in capitals is a name (« ErgoDox EZ », the « EZ » roll), not a verb.
	const tokens = prose.match(/[a-zA-ZàâäçéèêëîïôöûùüÿœæÀÂÄÇÉÈÊËÎÏÔÖÛÙÜŸŒÆ’']+/g) || [];
	return tokens
		.filter((token) => token.length < 2 || token !== token.toUpperCase())
		.map((token) => token.toLowerCase());
}

/**
 * Whether one word addresses the person.
 * @param {string} word Lower-case word.
 * @returns {boolean}
 */
function addresses(word) {
	const elided = /^t[’']/.test(word) && word.length > 2;
	return PERSONAL.has(word) || elided || (word.endsWith('ez') && !NOT_VERBS.has(word));
}

/**
 * The first word of a French text that addresses the person.
 * @param {string} text
 * @returns {string} The word, or '' for an impersonal text.
 */
function secondPersonWord(text) {
	return words(text).find(addresses) ?? '';
}

module.exports = { addresses, secondPersonWord, words };
