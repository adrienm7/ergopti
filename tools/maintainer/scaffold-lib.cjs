// tools/maintainer/scaffold-lib.cjs

/**
 * ==============================================================================
 * MODULE: Scaffold Helpers
 * DESCRIPTION:
 * What the `npm run new:*` scaffolds share: reading the repository files they
 * edit, adding a key to every locale of the shared catalogue at the place
 * en.json's order gives it, recording the pending translations in the
 * identical-to-English allowlist, and writing the planned files formatted as
 * the pre-commit hook would format them.
 *
 * FEATURES & RATIONALE:
 * 1. Plans are pure: every scaffold computes `{rel: text}` from the current
 *    texts first, so its gate plans into memory and checks the result, and
 *    a refusal leaves the tree untouched.
 * 2. No empty translation: the catalogue gate refuses a blank value, so a new
 *    key carries its English text in every locale and its real French text;
 *    the other locales are listed one by one under « pending-translation »,
 *    which the gate refuses for French and for « * ». `npm run i18n:missing`
 *    then lists them for the translators.
 * 3. A key lands after the en.json key that shares the longest dotted prefix
 *    with it, at the same place in all 21 files, so the grouped order of the
 *    catalogues is kept.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

const LOCALES_REL = path.posix.join(repoPaths.rel('i18n.package'), 'locales');
const ALLOWLIST_REL = repoPaths.rel(
	'tools.lint',
	'baselines/locale-identical-to-english-allowlist.json'
);
const ORDER_REL = path.posix.join(
	repoPaths.rel('i18n.package'),
	'catalog',
	'common',
	'locale_order.json'
);
const ENGLISH = 'en';
const FRENCH = 'fr';
const PENDING = 'pending-translation';
const KEY = /^[a-z0-9_]+(?:\.[a-z0-9_]+)+$/;

/**
 * Reads repository files as text.
 * @param {string} root The repository root.
 * @param {string[]} rels The repository-relative paths.
 * @returns {Record<string, string>} Path to text.
 */
function readTexts(root, rels) {
	return Object.fromEntries(
		rels.map((rel) => [rel, fs.readFileSync(path.join(root, rel), 'utf8')])
	);
}

/**
 * Lists the paths a locale-key plan reads.
 * @param {string} root The repository root.
 * @returns {string[]} The order file, every locale and the allowlist.
 */
function localeInputs(root) {
	const order = JSON.parse(fs.readFileSync(path.join(root, ORDER_REL), 'utf8')).order;
	return [ORDER_REL, ...order.map((code) => `${LOCALES_REL}/${code}.json`), ALLOWLIST_REL];
}

/**
 * Counts the shared leading dotted segments of two keys.
 * @param {string} a A key.
 * @param {string} b Another key.
 * @returns {number} The shared segment count.
 */
function sharedSegments(a, b) {
	const x = a.split('.');
	const y = b.split('.');
	let n = 0;
	while (n < x.length && n < y.length && x[n] === y[n]) n++;
	return n;
}

/**
 * Inserts a key into a catalogue object after its closest en.json sibling.
 * @param {Record<string, string>} catalogue The locale catalogue.
 * @param {string[]} englishKeys en.json's keys, in order.
 * @param {string} key The new key.
 * @param {string} value Its value.
 * @returns {Record<string, string>} The new catalogue.
 */
function insertKey(catalogue, englishKeys, key, value) {
	let anchor = null;
	let best = 0;
	for (const existing of englishKeys) {
		const shared = sharedSegments(existing, key);
		if (shared >= best && shared > 0) {
			best = shared;
			anchor = existing;
		}
	}
	const out = {};
	for (const [k, v] of Object.entries(catalogue)) {
		out[k] = v;
		if (k === anchor) out[key] = value;
	}
	// A key of a new group, or of a catalogue without the sibling, goes last.
	if (!Object.hasOwn(out, key)) out[key] = value;
	return out;
}

/**
 * Plans the addition of keys to every locale.
 * @param {Record<string, string>} texts The texts of localeInputs().
 * @param {{key: string, en: string, fr: string}[]} entries The keys and their texts.
 * @returns {Record<string, string>} The changed files.
 */
function planLocaleKeys(texts, entries) {
	const order = JSON.parse(texts[ORDER_REL]).order;
	const catalogues = Object.fromEntries(
		order.map((code) => [code, JSON.parse(texts[`${LOCALES_REL}/${code}.json`])])
	);
	const allow = JSON.parse(texts[ALLOWLIST_REL]);
	const pendingLocales = order.filter((code) => code !== ENGLISH && code !== FRENCH).sort();
	for (const { key, en, fr } of entries) {
		if (!KEY.test(key))
			throw new Error(
				`key « ${key} »: write dotted lowercase snake_case, such as menu.section.label`
			);
		if (Object.hasOwn(catalogues[ENGLISH], key))
			throw new Error(`key « ${key} » already exists in en.json`);
		for (const [name, text] of [
			['English', en],
			['French', fr]
		])
			if (typeof text !== 'string' || text.trim() === '')
				throw new Error(`key « ${key} »: give its ${name} text (a locale value is never empty)`);
		if (en === fr)
			throw new Error(`key « ${key} »: the French text equals the English one; translate it`);
		const englishKeys = Object.keys(catalogues[ENGLISH]);
		for (const code of order)
			catalogues[code] = insertKey(catalogues[code], englishKeys, key, code === FRENCH ? fr : en);
		allow.entries[key] = { reason: PENDING, locales: pendingLocales };
	}
	const files = {};
	for (const code of order)
		files[`${LOCALES_REL}/${code}.json`] = `${JSON.stringify(catalogues[code], null, '\t')}\n`;
	files[ALLOWLIST_REL] = `${JSON.stringify(allow, null, '\t')}\n`;
	return files;
}

/**
 * Writes planned files, formatting each one Prettier formats as the
 * pre-commit hook would, so a scaffold leaves no formatting diff.
 * @param {string} root The repository root.
 * @param {Record<string, string>} files Path to text.
 * @returns {Promise<void>}
 */
async function writeFiles(root, files) {
	const prettier = require('prettier');
	for (const [rel, text] of Object.entries(files)) {
		const file = path.join(root, rel);
		const info = await prettier.getFileInfo(file, {
			ignorePath: path.join(root, '.prettierignore')
		});
		let out = text;
		if (!info.ignored && info.inferredParser) {
			const options = (await prettier.resolveConfig(file)) || {};
			out = await prettier.format(text, { ...options, filepath: file });
		}
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, out, 'utf8');
	}
}

/**
 * Parses `--name value` options and positional words.
 * @param {string[]} argv The arguments.
 * @param {string[]} flags The boolean flags.
 * @returns {{options: Record<string, string|true>, words: string[]}} The parsed arguments.
 */
function parseArgs(argv, flags = []) {
	const options = {};
	const words = [];
	for (let i = 0; i < argv.length; i++) {
		const arg = argv[i];
		if (!arg.startsWith('--')) {
			words.push(arg);
			continue;
		}
		const name = arg.slice(2);
		if (flags.includes(name)) options[name] = true;
		else {
			if (i + 1 >= argv.length) throw new Error(`${arg} needs a value`);
			options[name] = argv[++i];
		}
	}
	return { options, words };
}

/**
 * Runs a scaffold's main and reports a refusal the way new:module does.
 * @param {string} name The npm script name.
 * @param {() => Promise<void>|void} main The scaffold.
 * @returns {void}
 */
function run(name, main) {
	Promise.resolve()
		.then(main)
		.catch((error) => {
			console.error(`${name}: ${error.message}`);
			process.exitCode = 1;
		});
}

module.exports = Object.freeze({
	ALLOWLIST_REL,
	LOCALES_REL,
	ORDER_REL,
	PENDING,
	insertKey,
	localeInputs,
	parseArgs,
	planLocaleKeys,
	readTexts,
	run,
	writeFiles
});
