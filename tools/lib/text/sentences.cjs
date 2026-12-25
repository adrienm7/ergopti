// tools/lib/text/sentences.cjs

/**
 * ==============================================================================
 * MODULE: Long Sentences
 * DESCRIPTION:
 * Finds the sentences too long to read with ease (WCAG 3.1.5), counted as the
 * browser scan of the site counts them (site-reading.cjs), so a text is refused
 * where it is written and not only once its page is scanned.
 * ==============================================================================
 */

'use strict';

/** The longest sentence a reader follows at once: the scan refuses 30 words. */
const MAX_WORDS = 29;
/** What ends a block of Markdown: an empty line, a list item, a quoted or table line. */
const BLOCK_END = /\n\s*\n|\n(?=\s*(?:[-*]|\d+\.)\s)/;
/** A full stop, a question or exclamation mark or an ellipsis before a new sentence. */
const SENTENCE_END = /(?<=[.!?…])\s+(?=[«"“A-ZÀ-ÖØ-Þ0-9])/;
/** What is no running text: headings and tables. */
const NO_PROSE = /^(?:#|\|).*$/gm;
const MARKS = /^\s*(?:[-*]|\d+\.|>)\s+|[*_`[\]]|<[^>]*>/gm;

/**
 * The long sentences of a Markdown text.
 * @param {string} prose The text, without code blocks and link targets.
 * @returns {{words: number, start: string}[]} Each one's length and first words.
 */
function longSentences(prose) {
	return prose
		.replace(NO_PROSE, '')
		.split(BLOCK_END)
		.flatMap((block) => block.replace(MARKS, '').replace(/\s+/g, ' ').trim().split(SENTENCE_END))
		.map((sentence) => ({
			words: sentence.split(' ').filter((word) => /[\p{L}\p{N}]/u.test(word)).length,
			start: sentence.slice(0, 60)
		}))
		.filter(({ words }) => words > MAX_WORDS);
}

module.exports = Object.freeze({ MAX_WORDS, longSentences });
