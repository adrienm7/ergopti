// packages/features/touch-keyboard/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/touch-keyboard (emojis, the installed entry)
 * DESCRIPTION:
 * Every emoji of Unicode by group, and the search that finds one by a word of
 * seven languages, ranked as on the phones, for a picker or a keyboard. The other data of the phone
 * keyboards (shapes, colors, settings) is JSON, which the package exports as is.
 *
 * FEATURES & RATIONALE:
 * 1. Two files, one list: list.txt gives the emojis and words.txt, in the same
 *    order, what finds them; a line too many in either is refused.
 * 2. The search is the classic script the emoji picker of the computers loads
 *    (../common/emoji_catalogue.js), run in a function so it defines no global.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const COMMON = path.join(__dirname, '..', '..', 'catalog', 'common');
const SCRIPT = path.join(__dirname, '..', 'common', 'emoji_catalogue.js');
/** The languages a search may be written in. */
const LANGUAGES = Object.freeze(['fr', 'en', 'de', 'es', 'it', 'pt', 'nl']);
const DEFAULT_LIMIT = 20;

/**
 * @typedef {object} Emoji
 * @property {string} emoji The emoji itself.
 * @property {string} group The group of Unicode, in English.
 * @property {string} title Its French name, as one writes it.
 * @property {string[]} tones The same with each skin tone, when it has some.
 * @property {string[]} names Its names in the languages of LANGUAGES, without accents nor capitals;
 *   one that several languages share comes once.
 */

/** The emojis are asked by a program, which has used none. */
const unused = () => 0;

/** @type {{catalogue: any, emojis: Emoji[]}|null} */
let kept = null;

/** Reads the files, once. */
function read() {
	if (kept) return kept;
	const text = (/** @type {string[]} */ ...file) =>
		fs.readFileSync(path.join(COMMON, ...file), 'utf8');
	const script = fs.readFileSync(SCRIPT, 'utf8');
	const { create } = vm.runInThisContext(`(function () {${script}\nreturn EMOJI_CATALOGUE; })`, {
		filename: SCRIPT
	})();
	const catalogue = create({
		list: text('emoji', 'list.txt'),
		words: text('emoji', 'words.txt'),
		usual: JSON.parse(text('emoji.json')).usual
	});
	const emojis = catalogue.all.map((/** @type {any} */ one) => ({
		emoji: one.text,
		group: one.group,
		title: one.title,
		tones: one.tones,
		names: one.names.split(';').map((/** @type {string} */ name) => name.trim())
	}));
	return (kept = { catalogue, emojis });
}

/**
 * Lists every emoji, in the order of Unicode.
 * @returns {Emoji[]}
 */
function listEmoji() {
	return read().emojis.slice();
}

/**
 * Finds emojis by what they show, in any of the seven languages.
 * @param {string} text One or more words, all of which must match.
 * @param {number} [limit] The most emojis to give, 20 unless told.
 * @returns {Emoji[]} The best first: whole words, then the usual emojis, then the shortest name.
 */
function searchEmoji(text, limit = DEFAULT_LIMIT) {
	const { catalogue, emojis } = read();
	return catalogue
		.find(text, unused)
		.slice(0, limit)
		.map((/** @type {{at: number}} */ { at }) => emojis[at]);
}

module.exports = { LANGUAGES, listEmoji, searchEmoji };
