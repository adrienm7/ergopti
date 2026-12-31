// tools/lib/word-nouns.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context, The Gender Of Nouns
 * DESCRIPTION:
 * Writes the @nouns section of context.txt: the nouns of the vocabulary whose
 * article or adjective has one sure form, by class. The rules of context.toml
 * say what each class asks of the word before the noun: after « die », an
 * adjective ends in « e » before « Frau » (class f) and in « en » before
 * « Frauen » (class p); « de huis » is « het huis » (class h).
 *
 * WHAT STAYS OUT:
 * A wrong agreement offered is worse than none, so a form gets a class only
 * when every reading of it agrees: a noun of two genders, a form that is also
 * a plural, a word the source lists under another part of speech too, and in
 * German a word the texts write in lower case inside a sentence (« essen »)
 * have none. A word the vocabulary lacks has none either.
 *
 * SOURCES: the nouns input of context_sources.json, pinned by its size and its
 * SHA-256 once decompressed, downloaded from our copy in a release:
 *   - german-nouns: the CSV of the German Wiktionary's nouns;
 *   - kaikki: the JSON lines that wiktextract took from the English
 *     Wiktionary for one language.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline');
const { Readable } = require('node:stream');
const { pipeline } = require('node:stream/promises');
const zlib = require('node:zlib');

const { START, BREAK } = require('./word-context-inputs.cjs');

const INDEX_BASE = 36;
/** The share of the times a word stands inside a sentence that it must be written with a capital, as a German noun. */
const CAPITALIZED_SHARE = 0.9;

// =========================================
// =========================================
// ======= 1/ Sources ======================
// =========================================
// =========================================

/**
 * Downloads an input once, decompressed as it comes when its address ends in .gz, and refuses it unless its size
 * and its digest are the pinned ones.
 * @param {{file: string, url: string, bytes: number, sha256: string}} input The nouns input.
 * @param {string} folder Where the downloads are kept.
 * @returns {Promise<string>} The file.
 */
async function fetched(input, folder) {
	const file = path.join(folder, input.file);
	if (!fs.existsSync(file)) {
		const response = await fetch(input.url);
		if (!response.ok) throw new Error(`${input.url}: HTTP ${response.status}`);
		fs.mkdirSync(folder, { recursive: true });
		// Hundreds of megabytes: written as they come, never held whole.
		const unpacked = input.url.endsWith('.gz') ? [zlib.createGunzip()] : [];
		await pipeline(
			Readable.fromWeb(response.body),
			...unpacked,
			fs.createWriteStream(`${file}.part`)
		);
		fs.renameSync(`${file}.part`, file);
	}
	const { size } = fs.statSync(file);
	if (size !== input.bytes) throw new Error(`${file}: ${size} bytes, pinned ${input.bytes}`);
	const digest = crypto.createHash('sha256');
	await pipeline(fs.createReadStream(file), digest);
	const found = digest.digest('hex');
	if (found !== input.sha256) throw new Error(`${file}: SHA-256 ${found}, pinned ${input.sha256}`);
	return file;
}

/** The lines of a file, one after the other. */
function linesOf(file) {
	return readline.createInterface({
		input: fs.createReadStream(file, 'utf8'),
		crlfDelay: Infinity
	});
}

/** Cuts a CSV line into its fields; a quoted field may hold commas. */
function csvFields(line) {
	const fields = [];
	let field = '';
	let isQuoted = false;
	for (let i = 0; i < line.length; i++) {
		const c = line[i];
		if (isQuoted && c === '"' && line[i + 1] === '"') {
			field += '"';
			i++;
		} else if (c === '"') isQuoted = !isQuoted;
		else if (c === ',' && !isQuoted) {
			fields.push(field);
			field = '';
		} else field += c;
	}
	fields.push(field);
	return fields;
}

const CASES = ['nominativ', 'genitiv', 'dativ', 'akkusativ'];
/** A lemma of two genders numbers its columns: « genus 1 » goes with « nominativ singular 1 ». */
const GENDERS = ['', ' 1', ' 2', ' 3', ' 4'];

/**
 * The readings of the German nouns: gender, number and case of each form, in lower case.
 * The adjectival nouns (« der Deutsche », « ein Deutscher »), whose columns say strong or weak, are left out.
 * @param {string} file The CSV.
 * @returns {Promise<Map<string, Set<string>>>} « gender number case » by form.
 */
async function germanReadings(file) {
	const readings = new Map();
	let columns = null;
	for await (const line of linesOf(file)) {
		const fields = csvFields(line);
		if (!columns) {
			columns = new Map(fields.map((name, i) => [name, i]));
			continue;
		}
		const cell = (name) => (columns.has(name) ? fields[columns.get(name)] : '');
		if (!cell('pos').split(',').includes('Substantiv')) continue;
		for (const numbered of GENDERS) {
			const gender = cell(`genus${numbered}`);
			if (!gender) continue;
			for (const grammaticalCase of CASES) {
				for (const number of ['singular', 'plural']) {
					for (const star of ['', '*']) {
						const form = cell(`${grammaticalCase} ${number}${star}${numbered}`).toLowerCase();
						if (!form) continue;
						if (!readings.has(form)) readings.set(form, new Set());
						readings.get(form).add(`${gender} ${number} ${grammaticalCase}`);
					}
				}
			}
		}
	}
	return readings;
}

/**
 * The classes of the German nouns, by what « die » and « ein » ask of an adjective before them.
 * f: a feminine singular and no plural (« die schöne Frau »); p: a plural and no feminine singular (« die
 * schönen Frauen »); m: a masculine nominative and no neuter (« ein schöner Tag »); n: the other way (« ein schönes
 * Haus »).
 * @param {string} file The CSV.
 * @returns {Promise<Map<string, Set<string>>>} The classes of each form.
 */
async function germanClasses(file) {
	const classes = new Map();
	for (const [form, readings] of await germanReadings(file)) {
		const has = (pattern) => [...readings].some((reading) => pattern.test(reading));
		const feminine = has(/^f singular (nominativ|akkusativ)$/);
		const plural = has(/ plural (nominativ|akkusativ)$/);
		const masculine = has(/^m singular nominativ$/);
		const neuter = has(/^n singular (nominativ|akkusativ)$/);
		const found = new Set();
		if (feminine !== plural) found.add(feminine ? 'f' : 'p');
		if (masculine !== neuter) found.add(masculine ? 'm' : 'n');
		if (found.size) classes.set(form, found);
	}
	return classes;
}

/**
 * What the head templates of a Dutch noun tell: « de », « het » or « plural ».
 * @param {object} entry A kaikki.org entry.
 * @returns {Set<string>}
 */
function dutchGenders(entry) {
	const genders = new Set();
	for (const template of entry.head_templates || []) {
		if (template.name !== 'nl-noun') continue;
		for (const told of String(template.args?.['1'] || '').split(/[,/ ]+/)) {
			if (['m', 'f', 'c'].includes(told)) genders.add('de');
			else if (told === 'n') genders.add('het');
			else if (told === 'p' || told === 'pl') genders.add('plural');
		}
	}
	return genders;
}

/**
 * The forms of a Dutch noun of one word, each with what it is: its plurals are plural, its diminutives take
 * « het ».
 * @param {object} entry A kaikki.org entry.
 * @returns {Array<[string, string]>} [form, kind].
 */
function dutchForms(entry) {
	const found = [];
	for (const { form, tags = [] } of entry.forms || []) {
		if (!form || form.includes(' ')) continue;
		if (tags.includes('plural')) found.push([form, 'plural']);
		else if (tags.includes('diminutive')) found.push([form, 'het']);
	}
	return found;
}

/**
 * The classes of the Dutch nouns: h for a singular whose every reading takes « het » (« het huis », « het huisje »).
 * A form the source also lists as another part of speech, or as a plural, has none.
 * @param {string} file The JSON lines of the Dutch words.
 * @returns {Promise<Map<string, Set<string>>>} The classes of each form.
 */
async function dutchClasses(file) {
	const kinds = new Map();
	const add = (form, kind) => {
		if (!kinds.has(form)) kinds.set(form, new Set());
		kinds.get(form).add(kind);
	};
	const other = new Set();
	for await (const line of linesOf(file)) {
		const entry = JSON.parse(line);
		const forms = [entry.word, ...(entry.forms || []).map(({ form }) => form)].filter(Boolean);
		if (entry.pos === 'name') continue;
		if (entry.pos !== 'noun') {
			for (const form of forms) other.add(form.toLowerCase());
			continue;
		}
		const genders = dutchGenders(entry);
		if (!entry.word || !genders.size) continue;
		for (const gender of genders) add(entry.word, gender);
		for (const [form, kind] of dutchForms(entry)) add(form, kind);
	}
	const classes = new Map();
	for (const [form, kind] of kinds) {
		// « Nederland » is a name: only a word the source writes in lower case is a noun of the texts.
		if (form === form.toLowerCase() && kind.size === 1 && kind.has('het') && !other.has(form)) {
			classes.set(form, new Set(['h']));
		}
	}
	return classes;
}

const READERS = Object.freeze({ 'german-nouns': germanClasses, kaikki: dutchClasses });

// =========================================
// =========================================
// ======= 2/ Section ======================
// =========================================
// =========================================

/**
 * The words the texts write with a capital nearly every time they stand inside a sentence: a German noun.
 * @param {{tokens: string[]}[]} sentences The learned sentences.
 * @returns {(word: string) => boolean} Whether a word in lower case is one; a word the texts lack is.
 */
function capitalizedIn(sentences) {
	const capitals = new Map();
	const lower = new Map();
	for (const { tokens } of sentences) {
		for (let i = 1; i < tokens.length; i++) {
			const token = tokens[i];
			const before = tokens[i - 1];
			// The first word of a sentence, or after a quote or a number, has its capital for that.
			if (before === START || before === BREAK || token === START || token === BREAK) continue;
			const counts = token[0] === token[0].toLowerCase() ? lower : capitals;
			const word = token.toLowerCase();
			counts.set(word, (counts.get(word) || 0) + 1);
		}
	}
	return (word) => {
		const written = capitals.get(word) || 0;
		const total = written + (lower.get(word) || 0);
		return total === 0 || written >= CAPITALIZED_SHARE * total;
	};
}

/**
 * Writes the @nouns section of a language: a line by class, its words by their place, in base 36.
 * @param {object|undefined} input The nouns input of the language's record, if it has one.
 * @param {string} folder Where the downloads are kept.
 * @param {Map<string, number>} places The place of each word, as the engines number them.
 * @param {{tokens: string[]}[]} sentences The learned sentences.
 * @param {boolean} capitalized Whether the language writes its nouns with a capital (German).
 * @returns {Promise<string[]>} The lines, from « @nouns ».
 */
async function nounSections(input, folder, places, sentences, capitalized) {
	const lines = ['@nouns'];
	if (!input) return lines;
	const read = READERS[input.reader];
	if (!read) throw new Error(`${input.file}: no reader « ${input.reader} »`);
	const classes = await read(await fetched(input, folder));
	const isNoun = capitalized ? capitalizedIn(sentences) : () => true;
	const byClass = new Map();
	for (const [form, found] of classes) {
		const place = places.get(form);
		if (place === undefined || !isNoun(form)) continue;
		for (const name of found) {
			if (!byClass.has(name)) byClass.set(name, []);
			byClass.get(name).push(place);
		}
	}
	for (const name of [...byClass.keys()].sort()) {
		const sorted = byClass.get(name).sort((a, b) => a - b);
		lines.push(`${name}\t${sorted.map((place) => place.toString(INDEX_BASE)).join(' ')}`);
	}
	return lines;
}

module.exports = { csvFields, nounSections };
