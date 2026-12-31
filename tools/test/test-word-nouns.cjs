// tools/test/test-word-nouns.cjs

/**
 * ==============================================================================
 * MODULE: Words In Context, The Gender Of Nouns
 * DESCRIPTION:
 * Writes the @nouns section of a few German and Dutch nouns small enough to be
 * read, and checks what word-nouns.cjs hands to the engines: a class only where
 * every reading of a form agrees, never for a word the texts write in lower case
 * or the source also lists as another part of speech, and never for one the
 * vocabulary lacks. An input of another digest is refused.
 *
 * USAGE: npm run test:word-nouns
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');

const { csvFields, nounSections } = require('../lib/word-nouns.cjs');
const { START } = require('../lib/word-context-inputs.cjs');

const HEADER = [
	'lemma',
	'pos',
	'genus',
	'genus 1',
	'genus 2',
	'nominativ singular',
	'nominativ singular 1',
	'nominativ singular 2',
	'nominativ plural',
	'akkusativ singular',
	'nominativ singular stark'
];
/** Each row by its columns; « Teil » is masculine and neuter, « Deutsche » an adjectival noun. */
const GERMAN = [
	{
		lemma: 'Frau',
		pos: 'Substantiv',
		genus: 'f',
		'nominativ singular': 'Frau',
		'nominativ plural': 'Frauen'
	},
	{
		lemma: 'Tag',
		pos: 'Substantiv',
		genus: 'm',
		'nominativ singular': 'Tag',
		'nominativ plural': 'Tage'
	},
	{ lemma: 'Haus', pos: '"Substantiv,Toponym"', genus: 'n', 'nominativ singular': 'Haus' },
	{
		lemma: 'Lehrer',
		pos: 'Substantiv',
		genus: 'm',
		'nominativ singular': 'Lehrer',
		'nominativ plural': 'Lehrer'
	},
	{
		lemma: 'Teil',
		pos: 'Substantiv',
		'genus 1': 'm',
		'genus 2': 'n',
		'nominativ singular 1': 'Teil',
		'nominativ singular 2': 'Teil'
	},
	{ lemma: 'Essen', pos: 'Substantiv', genus: 'n', 'nominativ singular': 'Essen' },
	{ lemma: 'Deutsche', pos: 'Substantiv', genus: 'f', 'nominativ singular stark': 'Deutsche' },
	// « die Kiefer » is a tree and « die Kiefer » the jaws: « die » tells nothing.
	{ lemma: 'Kiefer', pos: 'Substantiv', genus: 'f', 'nominativ singular': 'Kiefer' },
	{
		lemma: 'Kiefer',
		pos: 'Substantiv',
		genus: 'm',
		'nominativ singular': 'Kiefer',
		'nominativ plural': 'Kiefer'
	},
	{ lemma: 'Kuh', pos: 'Substantiv', genus: 'f', 'nominativ singular': 'Kuh' },
	{ lemma: 'schön', pos: 'Adjektiv', genus: 'f', 'nominativ singular': 'Schöne' }
];
const DUTCH = [
	{
		word: 'huis',
		pos: 'noun',
		head_templates: [{ name: 'nl-noun', args: { 1: 'n' } }],
		forms: [
			{ form: 'huizen', tags: ['plural'] },
			{ form: 'huisje', tags: ['diminutive', 'neuter'] }
		]
	},
	{ word: 'man', pos: 'noun', head_templates: [{ name: 'nl-noun', args: { 1: 'm' } }] },
	{ word: 'idee', pos: 'noun', head_templates: [{ name: 'nl-noun', args: { 1: 'n, f' } }] },
	{ word: 'werk', pos: 'noun', head_templates: [{ name: 'nl-noun', args: { 1: 'n' } }] },
	{ word: 'werk', pos: 'verb' },
	{ word: 'Nederland', pos: 'noun', head_templates: [{ name: 'nl-noun', args: { 1: 'n' } }] },
	{ word: 'Utrecht', pos: 'name' }
];

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'word-nouns-'));

/** Writes an input and its record. */
function input(file, text, reader) {
	fs.writeFileSync(path.join(folder, file), text);
	return {
		file,
		url: 'https://nouns.invalid/',
		reader,
		bytes: Buffer.byteLength(text),
		sha256: crypto.createHash('sha256').update(text).digest('hex')
	};
}

/** The words of each class, read back from the lines. */
function classes(lines, places) {
	const byPlace = new Map([...places].map(([word, place]) => [place, word]));
	assert.equal(lines[0], '@nouns');
	return Object.fromEntries(
		lines.slice(1).map((line) => {
			const [name, list] = line.split('\t');
			return [
				name,
				list
					.split(' ')
					.map((place) => byPlace.get(Number.parseInt(place, 36)))
					.join(' ')
			];
		})
	);
}

/**
 * Our copy in a release is compressed: it is decompressed as it comes, and the pins are those of the text.
 * @param {object} record The record of the Dutch input.
 * @param {string} jsonl Its text.
 * @param {Map<string, number>} dutch The places of its words.
 * @param {object} het The classes its text gives.
 */
async function readsTheCopyOfARelease(record, jsonl, dutch, het) {
	const fetching = globalThis.fetch;
	const asked = [];
	globalThis.fetch = async (url) => {
		asked.push(url);
		return new Response(zlib.gzipSync(jsonl));
	};
	try {
		const copied = {
			...record,
			file: 'copied.jsonl',
			url: 'https://nouns.invalid/copied.jsonl.gz'
		};
		const read = classes(await nounSections(copied, folder, dutch, [], false), dutch);
		assert.deepEqual(read, het, 'the copy reads as the text it holds');
		assert.equal(
			fs.readFileSync(path.join(folder, 'copied.jsonl'), 'utf8'),
			jsonl,
			'kept decompressed'
		);
		await nounSections(copied, folder, dutch, [], false);
		assert.deepEqual(asked, [copied.url], 'downloaded once');
	} finally {
		globalThis.fetch = fetching;
	}
}

(async () => {
	assert.deepEqual(csvFields('a,"b,c",,"d ""e"""'), ['a', 'b,c', '', 'd "e"']);

	const csv = [
		HEADER.join(','),
		...GERMAN.map((row) => HEADER.map((name) => row[name] || '').join(','))
	].join('\n');
	const words = [
		'frau',
		'frauen',
		'tag',
		'tage',
		'haus',
		'lehrer',
		'teil',
		'essen',
		'deutsche',
		'schöne',
		'kiefer'
	];
	const german = new Map(words.map((word, place) => [word, place]));
	// « essen » stands inside a sentence in lower case: a verb, whatever the source says.
	const texts = [{ tokens: [START, 'Wir', 'essen', 'im', 'Haus', 'der', 'Frau'] }];
	const found = classes(
		await nounSections(input('de.csv', csv, 'german-nouns'), folder, german, texts, true),
		german
	);
	assert.deepEqual(found, {
		f: 'frau',
		m: 'tag lehrer kiefer',
		n: 'haus',
		p: 'frauen tage lehrer'
	});

	const jsonl = DUTCH.map((entry) => JSON.stringify(entry)).join('\n');
	const dutch = new Map(
		['huis', 'huizen', 'huisje', 'man', 'idee', 'werk', 'nederland'].map((w, p) => [w, p])
	);
	const record = input('nl.jsonl', jsonl, 'kaikki');
	const het = classes(await nounSections(record, folder, dutch, [], false), dutch);
	assert.deepEqual(
		het,
		{ h: 'huis huisje' },
		'a singular of « het » alone, no plural, no other part of speech'
	);

	assert.deepEqual(
		await nounSections(undefined, folder, dutch, [], false),
		['@nouns'],
		'no input, no class'
	);
	await assert.rejects(
		nounSections({ ...record, sha256: '0'.repeat(64) }, folder, dutch, [], false),
		/SHA-256/,
		'an input of another digest is refused'
	);
	await assert.rejects(
		nounSections({ ...record, bytes: record.bytes + 1 }, folder, dutch, [], false),
		new RegExp(`${record.bytes} bytes, pinned ${record.bytes + 1}`),
		'an input of another size is refused'
	);
	await assert.rejects(
		nounSections({ ...record, reader: 'other' }, folder, dutch, [], false),
		/no reader/
	);

	await readsTheCopyOfARelease(record, jsonl, dutch, het);
	fs.rmSync(folder, { recursive: true, force: true });
	console.log('word nouns: classes are given where every reading agrees, and nowhere else.');
})().catch((error) => {
	fs.rmSync(folder, { recursive: true, force: true });
	console.error(error);
	process.exitCode = 1;
});
