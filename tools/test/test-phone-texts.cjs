#!/usr/bin/env node
// tools/test/test-phone-texts.cjs

/**
 * ==============================================================================
 * MODULE: Texts Of The Phones
 * DESCRIPTION:
 * Every language has every text of the phones, with the same names to fill and
 * the forms its own way of counting needs; each rule proven on planted faults.
 *
 * FEATURES & RATIONALE:
 * 1. A phone never falls back on another language: a missing text is a red here.
 * 2. The rules that count are compared with those of ICU, which Node carries.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const Texts = require('../lib/phone-texts.cjs');

const CASES = repoPaths.abs(
	...['packages', 'features', 'touch-keyboard'],
	...['tests', 'android', 'unit', 'languages_vectors.json']
);
/** Every remainder by a hundred is met several times. */
const MOST_COUNTED = 1000;

const rules = Texts.plurals();

/** Each language counts as ICU says. */
function checkPlurals() {
	assert.deepEqual(Object.keys(rules).sort(), [...Texts.languages()].sort());
	for (const [code, rule] of Object.entries(rules)) {
		const icu = new Intl.PluralRules(code);
		for (let count = 0; count <= MOST_COUNTED; count++)
			assert.equal(Texts.formOf(rule, count), icu.select(count), `${code}, ${count}`);
	}
}

/** Each kind of fault is seen, and sound catalogues have none. */
function checkFaults() {
	const given = { codes: ['en', 'fr', 'pl'], rules };
	const sound = () => ({
		en: { 'a.left': { one: 'One word left', other: '{count} words left' }, 'a.of': 'Hold {key}' },
		fr: {
			'a.left': { one: 'Reste {count} mot', other: 'Restent {count} mots' },
			'a.of': '{key} tenue'
		},
		pl: {
			'a.left': { one: 'Jedno słowo', few: '{count} słowa', many: '{count} słów' },
			'a.of': 'Przytrzymaj {key}'
		}
	});
	assert.deepEqual(Texts.faults(sound(), given), []);
	const spoiled = (spoil) => {
		const catalogues = sound();
		spoil(catalogues);
		return Texts.faults(catalogues, given);
	};
	for (const [fault, spoil] of [
		['no catalogue of the language pl', (all) => delete all.pl],
		['de is none of the languages', (all) => (all.de = all.en)],
		['fr: a.of is missing', (all) => delete all.fr['a.of']],
		['fr: b.x is not in en', (all) => (all.fr['b.x'] = 'x')],
		[
			'fr: the keys are not in order',
			(all) => (all.fr = Object.fromEntries(Object.entries(all.fr).reverse()))
		],
		['fr: a.of is empty', (all) => (all.fr['a.of'] = ' ')],
		['fr: a.of lacks {key}', (all) => (all.fr['a.of'] = 'Tenue')],
		['fr: a.of has {touche}, which English has not', (all) => (all.fr['a.of'] = '{key} {touche}')],
		['fr: a.of has a lone brace', (all) => (all.fr['a.of'] = '{key} }')],
		['fr: a.of holds a control character', (all) => (all.fr['a.of'] = '{key}\n!')],
		['fr: a.of begins or ends with a space', (all) => (all.fr['a.of'] = '{key} ')],
		['fr: a.left is counted in English only', (all) => (all.fr['a.left'] = '{count} mots')],
		[
			'fr: a.of is not counted in English',
			(all) => (all.fr['a.of'] = { one: '{key}', other: '{key}' })
		],
		[
			'pl: a.left has the forms one, other instead of one, few, many',
			(all) => (all.pl['a.left'] = { one: 'a', other: '{count}' })
		],
		['pl: a.left (many) lacks {count}', (all) => (all.pl['a.left'].many = 'słów')]
	])
		assert.deepEqual(spoiled(spoil), [fault]);
	assert.deepEqual(Texts.faults({}, given), ['no catalogue of the language en']);
	const wrongKey = { en: { Left: 'x' } };
	assert.deepEqual(Texts.faults(wrongKey, { codes: ['en'], rules }), [
		'en: Left is no key: part.name'
	]);
	const uncounted = { en: { 'a.b': { one: 'x', other: 'y' } } };
	assert.deepEqual(Texts.faults(uncounted, { codes: ['en'], rules }), [
		'en: a.b is counted without {count}'
	]);
}

/** What the readers of both phones are held to (languages_vectors.json) is what the packing writes. */
function checkPacked() {
	const { catalogues, counts, languages } = JSON.parse(fs.readFileSync(CASES, 'utf8'));
	assert.deepEqual(Texts.packLanguages().split('\n'), languages);
	const kinds = new Set(Object.values(rules).map(Texts.packRule));
	assert.deepEqual(new Set(Object.values(catalogues).map(([rule]) => rule)), kinds);
	for (const [code, [, , counted]] of Object.entries(catalogues)) {
		const forms = rules[code].map(({ form }) => form);
		const given = counted.split(Texts.BETWEEN_FORMS);
		const texts = {
			'a.counted': Object.fromEntries(forms.map((form, index) => [form, given[index]])),
			'a.plain': catalogues[code][1]
		};
		const keys = ['a.plain', 'a.counted'];
		assert.deepEqual(Texts.pack(keys, texts, rules[code]).split('\n'), catalogues[code]);
		for (const [count, form] of Object.entries(counts[code]))
			assert.equal(Texts.formOf(rules[code], Number(count)), form, `${code}, ${count}`);
	}
}

checkPlurals();
checkFaults();
checkPacked();
assert.ok(fs.existsSync(Texts.FOLDER), 'the phones have catalogues');
const catalogues = Texts.read();
assert.deepEqual(Texts.faults(catalogues), []);
console.log(
	`phone texts: ok (${Object.keys(catalogues[Texts.REFERENCE]).length} texts in ${Object.keys(catalogues).length} languages)`
);
