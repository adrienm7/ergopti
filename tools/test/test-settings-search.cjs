// tools/test/test-settings-search.cjs

/**
 * ==============================================================================
 * MODULE: Settings Search Proof
 * DESCRIPTION:
 * Asks the questions written for the settings of the phones
 * ({packages}/features/touch-keyboard/tests/common/integration/settings_search) to the
 * search, and holds what it finds to recorded floors: the right setting first,
 * among the first three, and how often a question nobody can answer gets an
 * answer that claims to be sure.
 *
 * FEATURES & RATIONALE:
 * 1. The questions were written before the engine was tuned. Those of the
 *    « tune » files may be read to improve the search. Those of the « held »
 *    files must not: only their totals are printed, whatever the option. The
 *    « later » ones are someone else's, written to tune what the search is sure of.
 * 2. The words alone are measured beside the words with what people call each
 *    setting, so that each layer shows what it brings.
 *
 * USAGE:
 *     node {tools}/test/test-settings-search.cjs            # the totals, and the floors
 *     node {tools}/test/test-settings-search.cjs --missed   # the open questions it misses too
 *     node {tools}/test/test-settings-search.cjs --record   # raise the floors to what is measured
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	FEATURE,
	entriesOf,
	namesFile,
	questions,
	questionsFile,
	rows
} = require('../lib/settings-search.cjs');

const ENGINE = repoPaths.abs('search.package', 'src', 'node', 'index.js');
const { createIndex } = require(ENGINE);
const FLOORS = path.join(
	FEATURE,
	'tests',
	'common',
	'integration',
	'settings_search',
	'floors.json'
);
const NEAR_TOP = 3;

/** What an index answers to questions, counted. */
function measure(index, asked) {
	const counts = {
		questions: 0,
		first: 0,
		three: 0,
		sure: 0,
		sure_wrong: 0,
		nothing: 0,
		nonsense: 0
	};
	const missed = [];
	for (const { query, expect } of asked) {
		const found = index.search(query);
		const sure = found[0]?.sure === true;
		if (expect.length === 0) {
			counts.nothing += 1;
			counts.nonsense += sure;
			if (sure) missed.push(`« ${query} » has no answer, got ${found[0].id}`);
			continue;
		}
		const place = found.findIndex(({ id }) => expect.includes(id));
		counts.questions += 1;
		counts.first += place === 0;
		counts.three += place >= 0 && place < NEAR_TOP;
		counts.sure += sure;
		counts.sure_wrong += sure && place !== 0;
		if (place !== 0)
			missed.push(`« ${query} » wants ${expect[0]}, got ${found[0]?.id ?? 'nothing'}`);
	}
	return { counts, missed };
}

/** Checks that each setting is called something in each language, and each question names settings that exist. */
function checkData() {
	const known = rows().map(({ id }) => id);
	const { rows: called, others } = JSON.parse(
		fs.readFileSync(path.join(FEATURE, 'catalog', 'common', 'settings', 'search.json'), 'utf8')
	);
	assert.deepEqual(
		Object.keys(called).sort(),
		[...known].sort(),
		'search.json: one line a setting'
	);
	const labels = rows().map(({ label }) => label);
	for (const [label, { label: translated }] of Object.entries(others)) {
		assert.ok(!labels.includes(label), `search.json: « ${label} » is a setting, name it in rows`);
		assert.ok(translated.en, `search.json: « ${label} » has no English label`);
	}
	const all = [
		...Object.entries(called),
		...Object.entries(others).map(([name, { label: _label, ...named }]) => [name, named])
	];
	for (const [id, languages] of all)
		for (const [language, texts] of Object.entries(languages)) {
			assert.ok(texts.length > 0, `search.json: ${id} has nothing in ${language}`);
			assert.equal(
				new Set(texts).size,
				texts.length,
				`search.json: ${id} repeats a text in ${language}`
			);
		}
	for (const language of ['fr', 'en'])
		for (const { expect } of questions(language, SETS))
			for (const id of expect)
				assert.ok(known.includes(id), `a question expects ${id}, which is gone`);
}

/** Checks the files the phones read: a wrong number of columns would move the names to another language. */
function checkFiles() {
	const names = namesFile().slice(0, -1).split('\n');
	for (const row of names) assert.equal(row.split('\t').length, 4, row);
	const labels = new Set(names.map((row) => row.split('\t')[0]));
	assert.ok(labels.has('Thème'), 'a line outside the shared pages is named too');
	const asked = questionsFile().slice(0, -1).split('\n');
	assert.equal(asked.length, questions('fr').length + questions('en').length);
	for (const row of asked)
		for (const label of row.split('\t')[1].split('|').filter(Boolean))
			assert.ok(labels.has(label), `a question waits for « ${label} », which has no names`);
}

/** The questions, by when they were written and what they are for. */
const SETS = ['tune', 'held', 'later'];

const line = (name, { questions: all, first, three, sure, sure_wrong, nothing, nonsense }) => {
	const share = (count) => `${((100 * count) / all).toFixed(0)} %`.padStart(5);
	return `${name.padEnd(22)} first ${share(first)}, in three ${share(three)}; sure ${sure}/${all}, wrongly ${sure_wrong}; nonsense ${nonsense}/${nothing}`;
};

checkData();
checkFiles();
const measured = {};
for (const language of ['fr', 'en']) {
	const layers = {
		words: createIndex(entriesOf(language, { synonyms: false })),
		'words+synonyms': createIndex(entriesOf(language))
	};
	for (const set of SETS)
		for (const [layer, index] of Object.entries(layers)) {
			const { counts, missed } = measure(index, questions(language, [set]));
			console.log(line(`${language} ${set} ${layer}`, counts));
			if (layer !== 'words+synonyms') continue;
			measured[`${language}_${set}`] = counts;
			if (set !== 'held' && process.argv.includes('--missed'))
				console.log(`  ${missed.join('\n  ')}`);
		}
}

if (process.argv.includes('--record')) {
	const kept = Object.entries(measured).map(([name, { first, three, nonsense }]) => [
		name,
		{ first, three, nonsense }
	]);
	const _comment =
		'What the search of the settings reaches at least, in questions: right first, right in the first three, and at most, sure of an answer where there is none. test-settings-search.cjs --record writes it; it only improves.';
	fs.writeFileSync(
		FLOORS,
		`${JSON.stringify({ _comment, ...Object.fromEntries(kept) }, null, '\t')}\n`
	);
}
const floors = JSON.parse(fs.readFileSync(FLOORS, 'utf8'));
for (const [name, { first, three, nonsense }] of Object.entries(measured)) {
	assert.ok(
		first >= floors[name].first,
		`${name}: ${first} right first, ${floors[name].first} before`
	);
	assert.ok(
		three >= floors[name].three,
		`${name}: ${three} in three, ${floors[name].three} before`
	);
	assert.ok(nonsense <= floors[name].nonsense, `${name}: ${nonsense} sure of nothing`);
}
