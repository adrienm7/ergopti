// tools/lib/americanize/quotations.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, Quotations
 * DESCRIPTION:
 * A test or a mutation list quotes the code and its logs: each quotation takes what
 * the change made of the line it comes from.
 *
 * FEATURES & RATIONALE:
 * 1. A quotation no changed line explains, or that two lines explain differently, is
 *    left as written and reported.
 * 2. A quotation cuts no word: « cancelled no » is not in « a cancelled notice ».
 * ==============================================================================
 */

'use strict';

const { britishNames } = require('../english-names.cjs');
const { isFromOutside } = require('../../lint/check-american-english.cjs');
const { isProduct, isText } = require('./surfaces.cjs');

/** A shorter quotation could come from any line. */
const MIN_QUOTATION = 8;

/** Applies the edits of a text, the first of two that overlap. */
function applyEdits(text, edits) {
	let result = '';
	let at = 0;
	for (const { index, from, to } of edits) {
		result += text.slice(at, index) + to;
		at = index + from.length;
	}
	return result + text.slice(at);
}

const inOrder = (edits) =>
	edits
		.sort((a, b) => a.index - b.index || b.from.length - a.from.length)
		.filter((edit, i, all) => {
			const last = all.slice(0, i).findLast(({ dropped }) => !dropped);
			edit.dropped = last !== undefined && edit.index < last.index + last.from.length;
			return !edit.dropped;
		});

/** The changed lines of the code, joined, with the place of each edit. */
function changedLines(texts, edits) {
	const lines = [];
	const places = [];
	let length = 0;
	for (const [file, found] of edits) {
		if (found.length === 0 || !isProduct(file)) continue;
		const text = texts.get(file);
		let last = -1;
		for (const edit of found) {
			const start = text.lastIndexOf('\n', edit.index - 1) + 1;
			if (start !== last) {
				const end = text.indexOf('\n', edit.index);
				const line = text.slice(start, end === -1 ? text.length : end);
				lines.push(line);
				places.push({ at: length, start, edits: [] });
				length += line.length + 1;
				last = start;
			}
			places.at(-1).edits.push({ ...edit, index: edit.index - start });
		}
	}
	return { joined: lines.join('\n'), places };
}

/** The place of the changed line that holds a position. */
function placeAt(places, position) {
	let low = 0;
	let high = places.length - 1;
	while (low < high) {
		const middle = Math.ceil((low + high) / 2);
		if (places[middle].at <= position) low = middle;
		else high = middle - 1;
	}
	return places[low];
}

/** Whether a stretch of a text cuts no word: « cancelled no » is not in « a cancelled notice ». */
const isWhole = (text, at, { length }) =>
	!/\w\w/.test(text.slice(Math.max(0, at - 1), at + 1)) &&
	!/\w\w/.test(text.slice(at + length - 1, at + length + 1));

/** What a quotation becomes, from the changed lines that hold it; null when they disagree. */
function followed(quotation, { joined, places }) {
	const results = new Set();
	for (let at = joined.indexOf(quotation); at !== -1; at = joined.indexOf(quotation, at + 1)) {
		const place = placeAt(places, at);
		if (!isWhole(joined, at, quotation)) continue;
		const inside = place.edits
			.map((edit) => ({ ...edit, index: edit.index - (at - place.at) }))
			.filter(({ index, from }) => index >= 0 && index + from.length <= quotation.length);
		results.add(applyEdits(quotation, inside));
	}
	return results.size === 1 ? [...results][0] : null;
}

const ESCAPES = /(\n|\\[\\"'nrt`/]|`[nrt"'`])/;
/** « neighbour » or « colour.red » may be a key of the data as well as a line of the code. */
const IS_A_KEY = /^\w+(?:\.\w+)*$/;
const PATTERN_SIGNS = /(\\.|[.*+?()[\]{}|^$])/;

/** The stretches of a file that may quote a line: its strings, cut at each line end or escape. */
function quotations(file, text, strings) {
	const isOutside = isFromOutside(text);
	const parts = file.endsWith('.json')
		? [...text.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((match) => ({
				start: match.index + 1,
				end: match.index + 1 + match[1].length
			}))
		: strings.filter(isText);
	const found = [];
	for (const { start, end, isRegularExpression } of parts) {
		let at = start;
		for (const piece of text
			.slice(start, end)
			.split(isRegularExpression ? PATTERN_SIGNS : ESCAPES)) {
			if (piece.length >= MIN_QUOTATION && !IS_A_KEY.test(piece) && !/^(?:[\\`]|\n$)/.test(piece)) {
				const words = britishNames(piece).map(({ index }) => at + index);
				if (words.length && !words.some(isOutside)) found.push({ index: at, piece, words });
			}
			at += piece.length;
		}
	}
	return found;
}

/** The edits of the quotations of tests and lists, and those no line explains. */
function quotationEdits(quoted, own, lines) {
	const edits = [];
	const left = [];
	const isDone = (at) => own.some((edit) => at >= edit.index && at < edit.index + edit.from.length);
	for (const { index, piece, words } of quoted) {
		if (words.every(isDone)) continue;
		const from = piece.trim().replace(/^\^|\$$/g, '');
		const american = followed(from, lines);
		if (american === null || american === from) {
			left.push(piece);
			continue;
		}
		const at = index + piece.indexOf(from);
		edits.push({ index: at, from, to: american, class: 'quotations' });
	}
	return { edits, left };
}

module.exports = { applyEdits, changedLines, inOrder, quotationEdits, quotations };
