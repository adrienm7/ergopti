// tools/test/test-hotstring-catalogue-regressions.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Hotstring Catalogue Regression Vectors
 * DESCRIPTION:
 * Replays common/tests/corpus/hotstrings/catalogue_regression.cases.json
 * against the SHIPPED catalogue: every rule of the sections a vector names (by
 * default every section « Restore recommended » turns on) is loaded together,
 * then the vector's text is typed key by key through the dependency-free
 * hotstring engine of packages/features/hotstrings/web, which replays the drivers'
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
const { parse } = require('smol-toml');
const {
	catalogueFiles,
	load,
	type,
	matcherClass
} = require('../lib/hotstrings/hotstring-web-replay.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', 'common');
const CORPUS = path.join(
	SHARED,
	'tests',
	'corpus',
	'hotstrings',
	'catalogue_regression.cases.json'
);
const MANIFEST = repoPaths.abs('ergoptia.catalog', 'settings/manifest.toml');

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
	const HotstringMatcher = await matcherClass();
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
