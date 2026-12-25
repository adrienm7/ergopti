// tools/audit/hotstring-accent-gaps.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Accent Gap Census
 * DESCRIPTION:
 * Lists the frequent French words with â, ê, î, ô, û, ï, ë, ü, ÿ or œ that
 * the shipped neutral and French autocorrection rules leave uncorrected when
 * typed without the accent, from the OpenSubtitles 2018 frequency lists under
 * the corpus frequency folders. Each word is typed key by key through the engine of
 * packages/features/hotstrings-web with every rule of both files loaded, as the
 * catalogue regression test does. A word whose unaccented spelling is a French
 * or common English word too is listed as skipped, with the reason, and never
 * as a candidate. The census only reports: a maintainer reviews it and adds
 * the rules to _shared/hotstrings/data/catalogue/french/autocorrection.toml.
 *
 * USAGE:
 *     node tools/audit/hotstring-accent-gaps.cjs [--min=300]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { parse } = require('smol-toml');

const repoPaths = require('../lib/repo-paths.cjs');

const MATCHER = repoPaths.abs('hotstrings_web', 'src', 'web', 'matcher.ts');
const RULE_FILES = ['autocorrection.toml', path.join('french', 'autocorrection.toml')];

const ACCENTED = /[âêîôûïëüÿœ]/;
const LETTERS = /^[a-zàâäçéèêëîïôöùûüÿœæ]+$/;
const FOLD = { â: 'a', ê: 'e', î: 'i', ô: 'o', û: 'u', ï: 'i', ë: 'e', ü: 'u', ÿ: 'y', œ: 'oe' };
// The English count above which an unaccented spelling is an English word a
// French-pack writer still types, measured on the same subtitle corpus.
const ENGLISH_WORD_COUNT = 2000;
// Words a maintainer reviewed and rejected (2026-12-04), so a census lists only new gaps.
const REVIEWED = new Map([
	['pêché', '« peché » is « péché » (sin) typed without its accent'],
	['pêchés', '« pechés » is « péchés » (sins) typed without its accent'],
	['mûre', '« mure » is a form of « murer »'],
	['mûres', '« mures » is a form of « murer »'],
	['tâchez', '« tachez » is a form of « tacher » (to stain)'],
	['ailô', 'subtitle noise, no French word'],
	['câlisse', 'Quebec swear word, not a catalogue rule']
]);

/**
 * Reads one "word count" frequency list.
 * @param {string} root The checkout read.
 * @param {string} language The corpus language folder (french, english).
 * @param {string} name The file under its OpenSubtitles 2018 frequency folder.
 * @returns {Map<string, number>} Counts by word.
 */
function frequencies(root, language, name) {
	const folder = path.join(root, repoPaths.rel('corpus.languages'), language, 'frequency');
	const counts = new Map();
	for (const line of fs
		.readFileSync(path.join(folder, 'opensubtitles_2018', name), 'utf8')
		.split('\n')) {
		const [word, count] = line.trim().split(/\s+/);
		if (word && count) counts.set(word, Number(count));
	}
	return counts;
}

/**
 * Every rule of the neutral and French autocorrection files, as engine hotstrings.
 * @param {string} root The checkout read.
 * @returns {{hotstrings: object[], triggers: Set<string>}} The rules and their triggers.
 */
function rules(root) {
	const catalogue = path.join(root, repoPaths.rel('ergoptia.shared'), 'hotstrings/data/catalogue');
	const hotstrings = [];
	const triggers = new Set();
	for (const file of RULE_FILES) {
		const document = parse(fs.readFileSync(path.join(catalogue, file), 'utf8'));
		for (const section of document._meta.sections_order) {
			if (section === '-') continue;
			for (const block of document[section] ?? [])
				for (const [trigger, rule] of Object.entries(block)) {
					triggers.add(trigger.toLowerCase());
					// The words typed are lower case, so only the strict form of case matters.
					const hotstring = {
						trigger,
						output: rule.output,
						expand: rule.auto_expand ? 'immediate' : 'terminator',
						terminator: 'echo',
						caseSensitive: rule.is_case_sensitive_strict === true,
						wordStart: rule.is_word === true
					};
					hotstrings.push(hotstring);
				}
		}
	}
	return { hotstrings, triggers };
}

/**
 * Types a word and a space key by key, applying every expansion.
 * @param {object} matcher The engine.
 * @param {string} text The keys.
 * @returns {string} The resulting line.
 */
function type(matcher, text) {
	let line = '';
	for (const key of Array.from(text)) {
		const expansion = matcher.match(line, key);
		if (!expansion) {
			line += key;
			continue;
		}
		// An expansion on a typed character writes that character itself when it keeps it.
		line = line.slice(0, line.length - expansion.deleteCount) + expansion.insert;
	}
	return line;
}

/**
 * Prints the census.
 * @param {string[]} [argv] The command line.
 * @param {{root?: string}} [input] The checkout read, this repository by default.
 */
async function main(argv = process.argv.slice(2), { root = repoPaths.REPO_ROOT } = {}) {
	const minimum = Number((argv.find((a) => a.startsWith('--min=')) ?? '--min=300').slice(6));
	if (!Number.isSafeInteger(minimum) || minimum < 1)
		throw new Error('--min needs a positive integer');
	const { HotstringMatcher } = await import(pathToFileURL(MATCHER).href);
	const french = frequencies(root, 'french', 'fr_50k.txt');
	const english = frequencies(root, 'english', 'en_50k.txt');
	const { hotstrings, triggers } = rules(root);
	const matcher = new HotstringMatcher(hotstrings);
	const candidates = [];
	const skipped = [];
	for (const [word, count] of french) {
		if (count < minimum || word.length < 3 || !ACCENTED.test(word) || !LETTERS.test(word)) continue;
		const typed = Array.from(word, (ch) => FOLD[ch] ?? ch).join('');
		if (type(matcher, `${typed} `) === `${word} `) continue;
		if (REVIEWED.has(word)) skipped.push([typed, word, REVIEWED.get(word)]);
		else if (triggers.has(typed))
			skipped.push([typed, word, 'a rule of that trigger writes something else']);
		else if ((french.get(typed) ?? 0) >= Math.max(100, Math.floor(count / 5)))
			skipped.push([typed, word, `« ${typed} » is a French word too (${french.get(typed)})`]);
		else if ((english.get(typed) ?? 0) >= ENGLISH_WORD_COUNT)
			skipped.push([typed, word, `« ${typed} » is an English word (${english.get(typed)})`]);
		else candidates.push([typed, word, count]);
	}
	console.log(`# ${candidates.length} candidate(s), French count >= ${minimum}`);
	for (const [typed, word, count] of candidates) console.log(`add\t${typed}\t${word}\t${count}`);
	console.log(`# ${skipped.length} skipped`);
	for (const [typed, word, reason] of skipped) console.log(`skip\t${typed}\t${word}\t${reason}`);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exit(1);
	});

module.exports = { main };
