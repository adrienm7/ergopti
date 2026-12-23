// tools/test/test-hotstring-english-words.cjs

/**
 * ==============================================================================
 * MODULE: Recommended Hotstrings Leave English Words Alone
 * DESCRIPTION:
 * Someone who writes French and English says so with « I also type in English »
 * (hotstrings.typed_languages); the drivers then skip every entry tagged with
 * English. This gate types the common English words through the shipped engine
 * with the recommended sections on and holds that promise on the data:
 *   - the recommended set chooses English, and no word then changes but for its
 *     capitals (ram, RAM);
 *   - without it, every rule that changes one carries the English tag, so the
 *     choice is enough whatever the catalogue gains.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { parse } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');
const Replay = require('../lib/hotstring-web-replay.cjs');
const tagger = require('../build/tag-hotstring-conflicts.cjs');

const LANGUAGE = 'en';
const FREQUENCY = path.join(
	repoPaths.abs('corpus'),
	'catalog/languages/english/frequency/opensubtitles_2018/en_50k.txt'
);
// The most frequent words of the list: rarer ones are mostly names.
const COMMON = 20000;

/** The [[features.hotstrings]] rows of the settings manifest. */
function manifestRows() {
	const file = repoPaths.abs('ergoptia.shared', 'settings/data/features/manifest.toml');
	return parse(fs.readFileSync(file, 'utf8')).features.hotstrings;
}

/** The languages the recommended set says are typed too. */
function recommendedLanguages() {
	return manifestRows().find((row) => row.id === 'typed_languages').recommended;
}

/** The hotstring sections the recommended set turns on, as group.section. */
function recommendedSections() {
	const on = new Set();
	for (const row of manifestRows())
		for (const [group, sections] of Object.entries(row))
			for (const section of Array.isArray(sections) ? sections : [])
				if (section.recommended?.enabled === true) on.add(`${group}.${section.id}`);
	return on;
}

/** The recommended rules as [trigger, rule], in the engine's load order. */
function recommendedRules() {
	const on = recommendedSections();
	return Replay.catalogueFiles().flatMap(({ group, file }) => {
		const document = parse(fs.readFileSync(file, 'utf8'));
		return (document._meta.sections_order ?? [])
			.filter((section) => on.has(`${group}.${section}`))
			.flatMap((section) => (document[section] ?? []).flatMap((block) => Object.entries(block)));
	});
}

async function main() {
	const Matcher = await Replay.matcherClass();
	const dictionary = tagger.wordList(LANGUAGE).words;
	const words = fs
		.readFileSync(FREQUENCY, 'utf8')
		.split('\n')
		.slice(0, COMMON)
		.map((line) => line.split(' ')[0])
		.filter((word) => /^[a-z']+$/.test(word) && dictionary.has(word));
	assert.ok(words.length > 10000, `${words.length} common English words`);
	assert.ok(
		recommendedLanguages().includes(LANGUAGE),
		'the recommended set chooses English (maintainer, 2026-12-23)'
	);
	const rules = recommendedRules();
	const tagged = rules.filter(([, rule]) => rule.conflicts?.includes(LANGUAGE));
	const matcherOf = (list) =>
		new Matcher(list.map(([trigger, rule]) => Replay.hotstringOf(trigger, rule)));
	const changedBy = (list) => {
		const matcher = matcherOf(list);
		return words
			.map((word) => [word, Replay.type(matcher, `${word} `).trim()])
			.filter(([word, typed]) => typed.toLowerCase() !== word);
	};

	const chosen = rules.filter((rule) => !tagged.includes(rule));
	assert.deepEqual(changedBy(chosen), [], 'a word changes although English is chosen');

	// The probe can fail: the same words, without the choice, are corrected.
	const unprotected = changedBy(rules).map(([word]) => word);
	assert.ok(unprotected.includes('theatre'), 'the tagged rules still fire without the choice');

	console.log(
		`[OK] ${words.length} common English words stay as typed under ${rules.length} recommended ` +
			`rules once English is chosen; ${tagged.length} tagged rules, ${unprotected.length} words protected.`
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
