// tools/lib/americanize/texts.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, Texts
 * DESCRIPTION:
 * The British words of the comments, the documents and the texts of one file.
 *
 * FEATURES & RATIONALE:
 * 1. A sentence is read by the rule of the gate. A short text (a log line, a test
 *    name) is read by the words beside each British one, so that a log and the test
 *    that quotes a part of it take the same spelling.
 * 2. A word that is also a stored value (« cancelled ») needs a sentence around it.
 * ==============================================================================
 */

'use strict';

const { britishNames, isOneWord } = require('../english-names.cjs');
const {
	NAMES_A_FIELD,
	britishOf,
	isFromOutside
} = require('../../lint/check-american-english.cjs');
const { KEPT, isText } = require('./surfaces.cjs');

// French, German or Italian write these the same way: only a sentence tells.
const SHARED_WITH_FRENCH =
	/(?:is(?:e|er|es|ation|ations|able)|ys(?:e|er|es)|[a-z]tres?|bres?|licences?|programmes?|analogues?)$/i;
/** What may stand against a word of a text: a space, a mark of punctuation, an end. */
const OPENS_A_WORD = /[\s(—–]/;
const CLOSES_A_WORD = /[\s,;:!?.)…—–]/;
/** Where a sentence of a longer text starts: « [DEBUG] [menu] The badge is greyed. » */
const SENTENCE_STARTS = /(?:[.!?:|\]…]\s*|\n\s*)/g;

/** Whether a word stands in a text beside another word, and not in a path, a name or quotes. */
function isAWordOfText(value, index, name) {
	const before = value[index - 1] ?? ' ';
	const after = value[index + name.length] ?? ' ';
	if (NAMES_A_FIELD.test(value.slice(0, index))) return false;
	if (!OPENS_A_WORD.test(before) || !CLOSES_A_WORD.test(after)) return false;
	if (after === '.' && /\w/.test(value[index + name.length + 1] ?? '')) return false;
	return (
		/(?:^|[A-Za-z)%}][,;:]?) $/.test(value.slice(0, index)) ||
		/^[,;:.]? (?:$|[A-Za-z(%{$])/.test(value.slice(index + name.length))
	);
}

/** Whether a word stands in a sentence, which a stored value or a protocol line is not. */
function isInASentence(value, index) {
	const start = [...value.slice(0, index).matchAll(SENTENCE_STARTS)].at(-1);
	const sentence = value.slice(start ? start.index + start[0].length : 0);
	return /^[A-Z][\w'-]* [^=|]*$/.test(value.slice(value.length - sentence.length, index));
}

/** « /Live\w*Acknowledgement/ » reads names, which are respelled whatever each word does alone. */
const isAPieceOfAName = (value, index, name) =>
	/\\w[*+]$/.test(value.slice(0, index)) || /^\\w[*+]/.test(value.slice(index + name.length));

/**
 * The British words of the short texts of the code (« Initialising i18n… », a test
 * name), which hold too few small words to pass for a sentence. The rule reads the
 * words beside each one, so a log and the test that quotes a part of it take the
 * same spelling.
 */
function shortTextEdits(text, parts) {
	const edits = [];
	const isOutside = isFromOutside(text);
	for (const { start, end, isRegularExpression } of parts.filter(isText)) {
		const value = text.slice(start, end);
		for (const { index, name, american } of britishNames(value)) {
			if (!isOneWord(name) || SHARED_WITH_FRENCH.test(name)) continue;
			if (isRegularExpression && isAPieceOfAName(value, index, name)) {
				edits.push({ index: start + index, from: name, to: american, class: 'names' });
				continue;
			}
			if (!isAWordOfText(value, index, name) || isOutside(start + index)) continue;
			if (KEPT.has(name.toLowerCase()) && !isInASentence(value, index)) continue;
			edits.push({ index: start + index, from: name, to: american, class: 'sentences' });
		}
	}
	return edits;
}

/** The British forms of a file's sentences, each with its class. */
function proseEdits(file, text, parts) {
	const comments = file.endsWith('.md') ? null : parts.filter((part) => !isText(part));
	const classOf = (index) => {
		if (!comments) return 'documents';
		return comments.some(({ start, end }) => index >= start && index < end)
			? 'comments'
			: 'sentences';
	};
	return britishOf(file, text).map(({ index, british, american }) => ({
		index,
		from: british,
		to: american,
		class: classOf(index)
	}));
}

module.exports = { proseEdits, shortTextEdits };
