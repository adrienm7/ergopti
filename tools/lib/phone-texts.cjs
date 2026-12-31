// tools/lib/phone-texts.cjs

/**
 * ==============================================================================
 * MODULE: Texts Of The Phones
 * DESCRIPTION:
 * Reads, checks and packs what the Android and iOS applications say in each of
 * the languages of the project: one flat catalogue per language, English first.
 *
 * FEATURES & RATIONALE:
 * 1. The phones have a set of their own: the computers load nothing of it, and
 *    the phones carry no text of the computers.
 * 2. A counted text holds one form for each way its language counts
 *    (spoken.json), so Polish has three where English has two.
 * 3. A packed catalogue is how the language counts, then one line for each key in
 *    the order of the keys of English: a phone finds a text by its number, and
 *    decodes only what it shows (Catalogue.java, Catalogue.swift).
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const PHONES = repoPaths.abs('packages', 'features', 'touch-keyboard');
/** The folder of the catalogues, one file for each language. */
const FOLDER = path.join(PHONES, 'locales');
const SPOKEN = Object.freeze(readJson(path.join(PHONES, 'catalog', 'common', 'spoken.json')));
/** The catalogue whose keys the others must have, and what a phone in another language shows. */
const REFERENCE = SPOKEN.fallback;
/** Between two forms of a counted text, in a packed line. */
const BETWEEN_FORMS = '\u001f';
/** A name the code fills. */
const FILLED = /\{([a-z][A-Za-z0-9]*)\}/g;
/** The number a counted text is chosen by. */
const COUNT = 'count';
/** The forms a sentence may write in letters, or not at all: « one word », « no word ». */
const IN_LETTERS = new Set(['zero', 'one', 'two']);
const KEY = /^[a-z][A-Za-z0-9]*(?:\.[a-z0-9][A-Za-z0-9_-]*)+$/;

const isCounted = (value) => value !== null && typeof value === 'object' && !Array.isArray(value);
const namesIn = (text) => [...new Set([...text.matchAll(FILLED)].map(([, name]) => name))].sort();

/** @returns {string[]} The languages, in the order of the menus. */
const languages = () =>
	readJson(repoPaths.abs('i18n.package', 'catalog', 'common', 'locale_order.json')).order;

/** @returns {Record<string, {form: string, tests?: object[]}[]>} How each language counts. */
function plurals() {
	const { rules, languages: named } = SPOKEN;
	return Object.fromEntries(Object.entries(named).map(([code, name]) => [code, rules[name]]));
}

/** Whether a test holds for a number. */
function holds({ mod, in: inside, out }, count) {
	const left = mod ? count % mod : count;
	const isIn = ([from, to]) => left >= from && left <= to;
	return (!inside || isIn(inside)) && (!out || !isIn(out));
}

/**
 * The form a language takes for a number.
 * @param {{form: string, tests?: object[]}[]} rule How it counts.
 * @param {number} count A whole number, zero or more.
 * @returns {string} The name of the form.
 */
const formOf = (rule, count) =>
	rule.find(({ tests }) => !tests || tests.every((test) => holds(test, count))).form;

/** @returns {Record<string, Record<string, string|Record<string, string>>>} Each catalogue, by its language. */
function read(folder = FOLDER) {
	return Object.fromEntries(
		fs
			.readdirSync(folder)
			.filter((name) => name.endsWith('.json'))
			.map((name) => [path.basename(name, '.json'), readJson(path.join(folder, name))])
	);
}

/** What is wrong with one text, its names compared with those of English. */
function textFaults(text, expected, form) {
	if (typeof text !== 'string' || text.trim() === '') return ['is empty'];
	const faults = [];
	if (/\p{Cc}/u.test(text)) faults.push('holds a control character');
	if (text !== text.trim()) faults.push('begins or ends with a space');
	const names = namesIn(text);
	const missing = expected.filter(
		(name) => !names.includes(name) && !(name === COUNT && IN_LETTERS.has(form))
	);
	const unknown = names.filter((name) => !expected.includes(name));
	if (missing.length > 0) faults.push(`lacks {${missing.join('}, {')}}`);
	if (unknown.length > 0) faults.push(`has {${unknown.join('}, {')}}, which English has not`);
	if (/[{}]/.test(text.replace(FILLED, ''))) faults.push('has a lone brace');
	return faults;
}

/** What is wrong with one value: a text, or the forms of a counted one. */
function valueFaults(value, reference, rule) {
	if (isCounted(value) !== isCounted(reference))
		return [isCounted(reference) ? 'is counted in English only' : 'is not counted in English'];
	if (!isCounted(value)) return textFaults(value, namesIn(String(reference)));
	const wanted = rule.map(({ form }) => form);
	const given = Object.keys(value);
	if (given.join() !== wanted.join())
		return [`has the forms ${given.join(', ')} instead of ${wanted.join(', ')}`];
	const expected = namesIn(Object.values(reference).join(' '));
	if (!expected.includes(COUNT)) return [`is counted without {${COUNT}}`];
	return given.flatMap((form) =>
		textFaults(value[form], expected, form).map((fault) => `(${form}) ${fault}`)
	);
}

/**
 * Names all that is wrong in the catalogues.
 * @param {ReturnType<typeof read>} catalogues Each one, by its language.
 * @param {{codes?: string[], rules?: ReturnType<typeof plurals>}} [given] The languages asked for and how they count.
 * @returns {string[]} One line for each fault, none when every phone can speak every language.
 */
function faults(catalogues, { codes = languages(), rules = plurals() } = {}) {
	const reference = catalogues[REFERENCE];
	if (!reference) return [`no catalogue of the language ${REFERENCE}`];
	const keys = Object.keys(reference);
	const found = keys
		.filter((key) => !KEY.test(key))
		.map((key) => `${REFERENCE}: ${key} is no key: part.name`);
	for (const code of codes.filter((one) => !catalogues[one]))
		found.push(`no catalogue of the language ${code}`);
	for (const [code, texts] of Object.entries(catalogues)) {
		if (!codes.includes(code)) {
			found.push(`${code} is none of the languages`);
			continue;
		}
		for (const key of Object.keys(texts))
			if (!(key in reference)) found.push(`${code}: ${key} is not in ${REFERENCE}`);
		if (Object.keys(texts).join() !== [...Object.keys(texts)].sort().join())
			found.push(`${code}: the keys are not in order`);
		for (const key of keys) {
			if (!(key in texts)) found.push(`${code}: ${key} is missing`);
			else
				for (const fault of valueFaults(texts[key], reference[key], rules[code]))
					found.push(`${code}: ${key} ${fault}`);
		}
	}
	return found;
}

/**
 * How a language counts, on one line: its forms between « ; », the tests of a form
 * between « & », each « 10=2-4 » (what is left after a division by ten is two to
 * four) or « 100!12-14 » (is not). Zero stands for no division.
 * @param {{form: string, tests?: object[]}[]} rule How it counts.
 * @returns {string} The line.
 */
const packRule = (rule) =>
	rule
		.map(({ tests = [] }) =>
			tests
				.map(
					({ mod = 0, in: inside, out }) =>
						`${mod}${inside ? '=' : '!'}${(inside ?? out).join('-')}`
				)
				.join('&')
		)
		.join(';');

/** @returns {string} Each language on its line, before the other codes a phone gives it, the fallback first. */
function packLanguages(codes = languages()) {
	const others = Object.entries(SPOKEN.aliases);
	const ordered = [REFERENCE, ...codes.filter((code) => code !== REFERENCE)];
	return ordered
		.map((code) =>
			[code, ...others.filter(([, to]) => to === code).map(([from]) => from)].join(' ')
		)
		.join('\n');
}

/**
 * One catalogue as the phones read it.
 * @param {string[]} keys Every key, in its order.
 * @param {Record<string, string|Record<string, string>>} texts The catalogue.
 * @param {{form: string, tests?: object[]}[]} rule How the language counts.
 * @returns {string} The rule, then one line for each key.
 */
const pack = (keys, texts, rule) =>
	[
		packRule(rule),
		...keys.map((key) =>
			isCounted(texts[key]) ? Object.values(texts[key]).join(BETWEEN_FORMS) : texts[key]
		)
	].join('\n');

module.exports = Object.freeze({
	...{ BETWEEN_FORMS, FOLDER, REFERENCE },
	...{ faults, formOf, languages, pack, packLanguages, packRule, plurals, read }
});
