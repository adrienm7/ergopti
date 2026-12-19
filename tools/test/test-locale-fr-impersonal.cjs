// tools/test/test-locale-fr-impersonal.cjs

/**
 * ==============================================================================
 * MODULE: Impersonal French Guard
 * DESCRIPTION:
 * The French catalogue never addresses the person: no « vous », « tu » or
 * their possessives, and no verb in the second person (« Réessayez »,
 * « Vous pouvez glisser… »). An instruction is an infinitive or a noun phrase
 * (« Réessayer. », « Laisser la valeur par défaut », « Glisser-déposer un
 * fichier »), decided by the maintainer on 2026-12-19 after « Laissez la valeur
 * par défaut » in the API key field.
 *
 * WHAT IT READS:
 * Every value of fr.json, word by word: a pronoun or possessive of the second
 * person fails, and so does a word ending in « -ez » unless it is one of the
 * few French words that are not verbs (« assez », « chez », « nez »).
 *
 * USAGE: node tools/test/test-locale-fr-impersonal.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');

// The shared driver folder's anchor, found by its role so its product name stays out.
const SHARED_ID = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.shared'));

const catalogue = JSON.parse(
	fs.readFileSync(repoPaths.abs(SHARED_ID, 'core', 'i18n', 'data', 'locales', 'fr.json'), 'utf8')
);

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

const failures = [];
for (const [key, value] of Object.entries(catalogue)) {
	if (typeof value !== 'string') continue;
	for (const word of words(value)) {
		if (addresses(word)) {
			failures.push(`${key}: « ${word} » in « ${value} »`);
			break;
		}
	}
}

// The guard must be able to fail: each sentence below addresses the person.
for (const sample of [
	'Réessayez.',
	'Vous pouvez glisser un fichier.',
	'Ouvre ton menu.',
	'Laissez la valeur'
]) {
	assert.ok(words(sample).some(addresses), 'the guard misses: ' + sample);
}
assert.ok(!words('ErgoDox EZ').some(addresses), 'a name in capitals is no verb');

assert.deepEqual(
	failures,
	[],
	`${failures.length} French value(s) address the person:\n` + failures.join('\n')
);
console.log(
	`[OK] French catalogue: ${Object.keys(catalogue).length} values, none addresses the person.`
);
