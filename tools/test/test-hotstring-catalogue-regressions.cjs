// tools/test/test-hotstring-catalogue-regressions.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Hotstring Catalogue Regression Vectors
 * DESCRIPTION:
 * Replays _shared/tests/corpus/hotstrings/catalogue_regression_vectors.json
 * against the SHIPPED catalogue: every rule of the sections a vector names (by
 * default every section « Restore recommended » turns on) is loaded together,
 * then the vector's text is typed key by key through the dependency-free
 * hotstring engine of packages/features/hotstrings-web, which replays the drivers'
 * shared corpus in its own tests. A vector pins what a sentence becomes, so a
 * rule that fires inside another word (« prochaine » gave « prochaîne ») or a
 * correction that stops working fails here, whichever file the rule moved to.
 * The words of `intact_words` are typed with both apostrophes against every
 * catalogue file alone and all of them together, and come out unharmed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', '_shared');
const CATALOGUE = path.join(SHARED, 'hotstrings', 'data', 'catalogue');
const CORPUS = path.join(
	SHARED,
	'tests',
	'corpus',
	'hotstrings',
	'catalogue_regression_vectors.json'
);
const MANIFEST = path.join(SHARED, 'settings', 'data', 'features', 'manifest.toml');
const MATCHER = repoPaths.abs('hotstrings_web', 'src', 'web', 'matcher.ts');

/**
 * The catalogue files and the feature group each one's rows live under.
 * @returns {{group: string, file: string}[]} One record per catalogue file.
 */
function catalogueFiles() {
	const index = parse(fs.readFileSync(path.join(CATALOGUE, '_index.toml'), 'utf8'));
	const files = index.menu.categories_order.map((stem) => ({
		group: stem === 'magickey' ? 'magic_key' : stem,
		file: path.join(CATALOGUE, `${stem}.toml`)
	}));
	for (const language of index.languages.order)
		for (const stem of index.languages[language].categories_order)
			files.push({
				group: `${language}_${stem}`,
				file: path.join(CATALOGUE, language, `${stem}.toml`)
			});
	return files;
}

/**
 * The sections « Restore recommended » turns on, as "group.section".
 * @returns {Set<string>} Recommended section identities.
 */
function recommendedSections() {
	const text = fs
		.readFileSync(MANIFEST, 'utf8')
		.replace(
			/^\[\[features\.([^\]]+)\]\]$/gm,
			(_match, section) => `[[entries]]\nsection = "${section}"`
		);
	const recommended = new Set();
	for (const entry of parse(text).entries)
		if (entry.section.startsWith('hotstrings.') && entry.recommended?.enabled === true)
			recommended.add(`${entry.section.slice('hotstrings.'.length)}.${entry.id}`);
	return recommended;
}

/**
 * Maps one shipped rule to the engine's hotstring, as the engine's own corpus
 * replay maps a vectors.json mapping.
 * @param {string} trigger The rule's trigger.
 * @param {object} rule The rule's fields.
 * @returns {object} The hotstring.
 */
function hotstringOf(trigger, rule) {
	const hotstring = {
		trigger,
		output: rule.output,
		expand: rule.auto_expand ? 'immediate' : 'terminator',
		terminator: 'echo',
		caseSensitive: rule.is_case_sensitive_strict === true,
		wordStart: rule.is_word === true
	};
	if (rule.is_case_sensitive && !rule.is_case_sensitive_strict) hotstring.conformCase = false;
	return hotstring;
}

/**
 * Loads the rules of the selected sections, in file and section order.
 * @param {(identity: string) => boolean} selected Whether a section loads.
 * @returns {object[]} Hotstrings.
 */
function load(selected) {
	const list = [];
	for (const { group, file } of catalogueFiles()) {
		const document = parse(fs.readFileSync(file, 'utf8'));
		for (const section of document._meta.sections_order ?? []) {
			if (section === '-' || !selected(`${group}.${section}`)) continue;
			for (const block of document[section] ?? [])
				for (const [trigger, rule] of Object.entries(block)) list.push(hotstringOf(trigger, rule));
		}
	}
	return list;
}

/**
 * Types a text key by key, applying every expansion as an editor would.
 * @param {object} matcher The engine.
 * @param {string} text The keys.
 * @returns {string} The resulting line.
 */
function type(matcher, text) {
	let line = '';
	for (const key of Array.from(text)) {
		const expansion = matcher.match(line, key);
		if (expansion) {
			line = line.slice(0, line.length - expansion.deleteCount) + expansion.insert;
			if (!expansion.consumedKey) line += key;
		} else line += key;
	}
	return line;
}

/**
 * Types every apostrophe word against each catalogue and lists the damaged ones.
 * @param {Function} HotstringMatcher The engine's class.
 * @param {string[]} words Words written with the typographic apostrophe.
 * @returns {{typed: number, failures: string[]}} How many texts were typed, and what broke.
 */
function damagedWords(HotstringMatcher, words) {
	const loads = new Map([['every catalogue', () => true]]);
	for (const { group } of catalogueFiles())
		loads.set(group, (identity) => identity.startsWith(`${group}.`));
	const failures = [];
	let typed = 0;
	for (const [name, selected] of loads) {
		const matcher = new HotstringMatcher(load(selected));
		for (const word of words)
			for (const cased of [word, word[0].toUpperCase() + word.slice(1), word.toUpperCase()])
				for (const apostrophe of ['’', "'"])
					for (const end of [' ', ',', '.']) {
						const text = `a ${cased.replaceAll('’', apostrophe)}${end}`;
						const actual = type(matcher, text);
						typed += 1;
						if (actual.replaceAll("'", '’') !== `a ${cased}${end}`)
							failures.push(
								`${name}: typed ${JSON.stringify(text)} gave ${JSON.stringify(actual)}`
							);
					}
	}
	return { typed, failures };
}

async function main() {
	const { HotstringMatcher } = await import(pathToFileURL(MATCHER).href);
	const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
	assert.ok(Array.isArray(corpus.vectors) && corpus.vectors.length > 0, 'the corpus has vectors');
	const recommended = recommendedSections();
	const known = new Set(
		catalogueFiles().flatMap(({ group, file }) =>
			(parse(fs.readFileSync(file, 'utf8'))._meta.sections_order ?? [])
				.filter((section) => section !== '-')
				.map((section) => `${group}.${section}`)
		)
	);
	const engines = new Map();
	const failures = [];
	const ids = new Set();
	for (const vector of corpus.vectors) {
		assert.ok(typeof vector.id === 'string' && !ids.has(vector.id), `vector id ${vector.id}`);
		ids.add(vector.id);
		const sections = vector.sections ?? 'recommended';
		if (Array.isArray(sections))
			for (const identity of sections)
				assert.ok(known.has(identity), `${vector.id}: ${identity} is no shipped section`);
		const key = JSON.stringify(sections);
		if (!engines.has(key)) {
			const selected =
				sections === 'recommended'
					? (identity) => recommended.has(identity)
					: (identity) => sections.includes(identity);
			engines.set(key, new HotstringMatcher(load(selected)));
		}
		const actual = type(engines.get(key), vector.typed);
		if (actual !== vector.expected)
			failures.push(
				`${vector.id}: typed ${JSON.stringify(vector.typed)} gave ${JSON.stringify(actual)}, ` +
					`expected ${JSON.stringify(vector.expected)}`
			);
	}
	const words = corpus.intact_words?.words;
	assert.ok(Array.isArray(words) && words.length > 0, 'the corpus lists intact words');
	for (const word of words) assert.ok(word.includes('’'), `${word} holds a typographic apostrophe`);
	const intact = damagedWords(HotstringMatcher, words);
	failures.push(...intact.failures);
	if (failures.length) {
		console.error('\x1b[31m[FAIL] shipped hotstring catalogue regressions:\x1b[0m');
		for (const failure of failures) console.error('    - ' + failure);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] ${corpus.vectors.length} catalogue regression vector(s) type as expected on the shipped data; ` +
			`${intact.typed} apostrophe word(s) typed unharmed.\x1b[0m`
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
