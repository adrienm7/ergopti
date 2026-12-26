// tools/lib/modules/readme-translation.cjs

/**
 * ==============================================================================
 * MODULE: README Translation
 * DESCRIPTION:
 * Reads a package's README.<language>.md, which the site shows on the package's
 * page in that language: its description, then the sections of README.md in the
 * same order. Each part starts with `<!-- translates: <print> -->`, the print of
 * the English part it was written from, so an English change names the one part
 * to read again. The Competitors section is generated, so a translation has none.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { readmeParts } = require('../site/site-content.cjs');

/** The heading of the section competitors.json writes. */
const GENERATED = 'Competitors';
const PRINT = /^<!-- translates: ([0-9a-f]+) -->\s*/;
const PRINT_LENGTH = 12;

/**
 * The print of an English part.
 * @param {{heading: string, markdown: string}} part The part.
 * @returns {string} A short digest, the same as long as no word changes.
 */
function printOf({ heading, markdown }) {
	return createHash('sha256')
		.update(`${heading}\n${markdown}`)
		.digest('hex')
		.slice(0, PRINT_LENGTH);
}

/** The first paragraph of a README's introduction: the package's description. */
const descriptionOf = (summary) => ({ heading: '', markdown: summary.split(/\n\s*\n/)[0] });

/** The parts of an English README a person translates. */
function partsOf({ summary, sections }) {
	return [descriptionOf(summary), ...sections.filter(({ heading }) => heading !== GENERATED)];
}

/** A translated part and the print it follows, null when it says none. */
function readPart({ heading, markdown }) {
	const print = PRINT.exec(markdown)?.[1] ?? null;
	return { heading, markdown: markdown.replace(PRINT, ''), print };
}

/**
 * Pairs a README with its translation.
 * @param {object} english The parts of README.md, by readmeParts().
 * @param {string} text The translation's text.
 * @param {string} where Its path, for errors.
 * @returns {{english: object, translated: object}[]} The description, then each section.
 * @throws {Error} When the translation has not the sections of its README.
 */
function pairReadme(english, text, where) {
	const { summary, sections } = readmeParts(text, where);
	// The introduction holds the description alone, under its print.
	const translated = [{ heading: '', markdown: summary }, ...sections].map(readPart);
	const originals = partsOf(english);
	if (translated.length !== originals.length)
		throw new Error(
			`${where}: ${translated.length - 1} sections, where README.md has ${originals.length - 1} to translate`
		);
	return originals.map((part, i) => ({ english: part, translated: translated[i] }));
}

/**
 * What the site shows of a translated README.
 * @param {object} english The parts of README.md, by readmeParts().
 * @param {string} text The translation's text.
 * @param {string} where Its path, for errors.
 * @returns {{description: string, sections: {heading: string, markdown: string}[]}} The words.
 */
function translatedReadme(english, text, where) {
	const [description, ...sections] = pairReadme(english, text, where).map(
		({ translated: { heading, markdown } }) => ({ heading, markdown })
	);
	return { description: description.markdown.replace(/\s+/g, ' ').trim(), sections };
}

/**
 * Writes in a translation the prints of the README it follows, for a page
 * prepared before its package existed.
 * @param {object} english The parts of README.md, by readmeParts().
 * @param {string} text The translation's text, each part under a print of any value.
 * @param {string} where Its path, for errors.
 * @returns {string} The text with the current prints.
 * @throws {Error} When a part holds no print.
 */
function stampReadme(english, text, where) {
	const prints = pairReadme(english, text, where).map((part) => printOf(part.english));
	const marks = /<!-- translates: [0-9a-f]+ -->/g;
	const held = text.match(marks)?.length ?? 0;
	if (held !== prints.length)
		throw new Error(`${where}: ${held} prints, where README.md has ${prints.length} parts`);
	return text.replace(marks, () => `<!-- translates: ${prints.shift()} -->`);
}

module.exports = Object.freeze({ GENERATED, pairReadme, printOf, stampReadme, translatedReadme });
