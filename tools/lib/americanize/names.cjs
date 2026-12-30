// tools/lib/americanize/names.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, Names
 * DESCRIPTION:
 * Which British names of the code take their American form, and why the others stay.
 *
 * FEATURES & RATIONALE:
 * 1. A name of several words is one name in the whole tree: every file or none.
 * 2. A name of one word is too common for that: it is free when no text and no data
 *    holds it, and else only the variables of a file are respelled.
 * ==============================================================================
 */

'use strict';

const { list } = require('../american-english.cjs');
const { americanName, britishNames, isOneWord } = require('../english-names.cjs');
const {
	DATA,
	FOLLOWS,
	HELD_BY,
	KEPT,
	isCode,
	isLocale,
	isProduct,
	isText,
	matches
} = require('./surfaces.cjs');

/** Where each British name of several words stands, and the files that hold it. */
function readNames(facts) {
	const british = new Map();
	for (const [file, { names }] of facts)
		for (const { name, american, inComment } of names) {
			if (isOneWord(name)) continue;
			if (!british.has(name)) british.set(name, { american, files: new Set(), holders: new Set() });
			british.get(name).files.add(file);
			// A comment repeats a name, it does not hold it.
			if (!inComment && !matches(FOLLOWS, file)) british.get(name).holders.add(file);
		}
	return british;
}

/** The names, and the one-word keys and values, of the files compared with the code. */
function comparedNames(compared) {
	const names = new Map();
	for (const [file, text] of compared)
		for (const { index, name } of britishNames(text)) {
			const isKey = /["']/.test(text[index - 1]) && text[index - 1] === text[index + name.length];
			if (!isOneWord(name)) names.set(name, file);
			else if (isKey) names.set(name.toLowerCase(), file);
		}
	return names;
}

/** Why a name keeps its spelling, or null when it takes the American one. */
function heldReason(name, use, { stems, staying, comparing, texts }) {
	const { american, files } = use;
	if (KEPT.has(name)) return list.names.kept[name];
	if (staying.has(name)) return `the name of ${staying.get(name)}, which stays`;
	if (comparing.has(name) && !stems.has(name)) return `held by ${comparing.get(name)}`;
	const holders = [...use.holders];
	const holder = holders.find((file) => matches(HELD_BY, file) && !isLocale(file));
	if (holder && !stems.has(name)) return `held by ${holder}`;
	const code = holders.filter((file) => !file.endsWith('.md') && !isLocale(file));
	// A text key that no code names in full is put together from pieces.
	if (code.length === 0 && holders.some(isLocale)) return 'a text key put together by the code';
	if (holders.length > 0 && code.length === 0 && !stems.has(name))
		return 'an address, an anchor or a quotation in a document';
	const taken = new RegExp(`(?<![\\w-])${american}(?![\\w-])`);
	const twice = [...files].find((file) => taken.test(texts.get(file)));
	if (twice) return `${american} already stands beside it in ${twice}`;
	return null;
}

const MARKUP = /\.(?:html|css|svelte|xml)$/;

/** The one-word names a data file holds as a key or a value; markup holds each of its words. */
function wordsOfData(file, text, words) {
	const held = MARKUP.test(file) ? words.map(({ name }) => name) : [];
	for (const [, quoted, key] of text.matchAll(/["']([A-Za-z]+)["']|^\s*([A-Za-z]+)\s*[=:]/gm)) {
		const name = quoted ?? key;
		if (americanName(name) !== name) held.push(name);
	}
	return held;
}

/** The one-word names a text of the code holds as a value: alone, or against a sign. */
function wordsOfText(value) {
	const isValue = ({ index, name }) => {
		const around = (value[index - 1] ?? ' ') + (value[index + name.length] ?? ' ');
		return value.trim() === name || /[^\s,;!?()…]/.test(around.replace(/\.$/, ''));
	};
	return britishNames(value)
		.filter((word) => isOneWord(word.name) && isValue(word))
		.map(({ name }) => name);
}

/** The variables a text of a shell, Python or Swift takes in: « $name », « {name} », « \(name) ». */
const wordsTakenIn = (value) =>
	britishNames(value)
		.filter(({ index }) => /(?:[$@{]|\\\()$/.test(value.slice(0, index)))
		.map(({ name }) => name);

/** The one-word names a file stores, sends or shows as a value: lower case. */
function heldWords(file, text, words, parts) {
	if (!isCode(file) && matches(FOLLOWS, file)) return new Set();
	const texts = parts.filter(isText);
	const wordsOf = isProduct(file) ? wordsOfText : wordsTakenIn;
	const held = DATA.test(file)
		? wordsOfData(file, text, words)
		: texts.flatMap(({ start, end }) => wordsOf(text.slice(start, end)));
	return new Set(held.map((name) => name.toLowerCase()));
}

/** « `view_${name}` », « 'view-' .. name »: the start or the end the code adds to a value. */
const ADDED_BEFORE =
	/([A-Za-z][\w-]{2,}[_-])(?:\$\{|\{|%[sq]|["'`]\s*(?:\+|\.\.?|&)?\s*[A-Za-z(])/g;
const ADDED_AFTER = /(?:\}|%[sq]|[\w)]\s*(?:\+|\.\.?|&)?\s*["'`])([_-][A-Za-z]{4,})(?![\w-])/g;

/** The starts and the ends a file adds to values to build names. */
const buildersOf = (text) => ({
	before: [...new Set([...text.matchAll(ADDED_BEFORE)].map(([, start]) => start))],
	after: [
		...new Set(
			[...text.matchAll(ADDED_AFTER)]
				.map(([, end]) => end)
				.filter((end) => americanName(end) !== end)
		)
	]
});

/** Tells how a name is built, for one the code puts together from a word that stays. */
function builtFrom(facts, free) {
	const before = new Set();
	const after = new Set();
	for (const { built } of facts.values()) {
		for (const start of built.before) before.add(start);
		for (const end of built.after) after.add(end);
	}
	return (name) => {
		const [, start, word] = name.match(/^(.*[_-])([A-Za-z]+)$/) ?? [];
		if (!start || americanName(word) === word || free.has(word.toLowerCase())) return null;
		if (before.has(start) && americanName(start) === start) return `${start}…`;
		return after.has(name.at(start.length - 1) + word)
			? `…${name.at(start.length - 1)}${word}`
			: null;
	};
}

/** The free words of a file whose American form it already gives to a name. */
const clashingWords = (text, words) =>
	[...new Set(words.map(({ name }) => name.toLowerCase()))].filter((word) =>
		new RegExp(`(?<![\\w-])${americanName(word)}(?![\\w-])\\s*(?:[=:(.,)\\]]|$)`, 'im').test(text)
	);

/**
 * The one-word names of the code that no text and no data holds, so that a field is
 * as free as a variable: « cancelled » is stored and sent, « initialised » is not.
 */
function freeWords(facts, comparing) {
	const free = new Set();
	for (const [file, { words }] of facts)
		if (isCode(file)) for (const { name } of words) free.add(name.toLowerCase());
	for (const name of [...KEPT, ...comparing.keys()]) free.delete(name.toLowerCase());
	for (const { held, clashing } of facts.values())
		for (const word of [...held, ...clashing]) free.delete(word);
	return free;
}

/** AutoHotkey ignores the case and shares its globals: a word taken in one file stays in all. */
function ahkCollisions(facts) {
	const taken = new Set();
	for (const [file, { variables, clashing }] of facts) {
		if (!file.endsWith('.ahk')) continue;
		const own = new Set(variables.map(({ name }) => name.toLowerCase()));
		for (const word of clashing) if (own.has(word)) taken.add(word);
	}
	return taken;
}

/** One name in any writing: `INSTALL_CANCELLED`, `install-cancelled`, `installCancelled`. */
const oneWriting = (name) =>
	name
		.replace(/([a-z\d])([A-Z])/g, '$1_$2')
		.replaceAll('-', '_')
		.toLowerCase();

/** The names respelled and those kept, each with its reason. */
function chooseNames(facts, { texts, stems, staying, comparing, free }, wantsAll) {
	const builder = builtFrom(facts, free);
	// « agent_behaviour » opens the name of « agent_behaviour_contract.lua » too.
	const opened = [...stems].map((stem) => stem.replace(/[_-][A-Za-z]+$/, ''));
	const namesAFile = (name) => stems.has(name) || opened.includes(name);
	const renamed = new Map();
	const kept = new Map();
	for (const [name, use] of readNames(facts)) {
		if (!wantsAll && !stems.has(name)) continue;
		const reason = heldReason(name, use, { stems, staying, comparing, texts });
		const built = namesAFile(name) ? null : builder(name);
		if (reason) kept.set(name, reason);
		else if (built)
			kept.set(name, `the code puts it together from « ${built} » and a word that stays`);
		else renamed.set(name, use.american);
	}
	// A constant is often built from the value a file holds: FAILURE_ and « auth_cancelled ».
	const held = new Map(
		[...kept]
			.filter(([, why]) => why.startsWith('held by'))
			.map(([name]) => [oneWriting(name), name])
	);
	for (const name of renamed.keys()) {
		const pieces = oneWriting(name).split('_');
		const value = pieces.map((_, i) => held.get(pieces.slice(i).join('_'))).find(Boolean);
		if (value === undefined || stems.has(name)) continue;
		renamed.delete(name);
		kept.set(name, `another writing of ${value}, ${kept.get(value)}`);
	}
	return { renamed, kept };
}

module.exports = {
	ahkCollisions,
	buildersOf,
	chooseNames,
	clashingWords,
	comparedNames,
	freeWords,
	heldWords
};
