// packages/features/hotstrings/web/src/web/typography_code.ts

/**
 * What tells code from prose before the caret, for the typography rules
 * (typography_rules.ts): the quotes and braces still open, a fence, a marked
 * line, a call, a string literal.
 */

import {
	endsName,
	endsProse,
	isDigit,
	isIn,
	isLetter,
	isTruncated,
	lettersBefore,
	lineStart,
	LINE_BREAKS,
	opensWord
} from './typography_text.js';
import type { TypographyState } from './typography_types.js';

/** The quotes still open before the caret. */
export interface OpenQuotes {
	outer: boolean;
	outerOnLine: boolean;
	inner: number;
	/** Inside a `"…"` left straight. */
	straight: boolean;
	/** The line holds a straight quote (an inch mark does not count). */
	straightOnLine: boolean;
}

export function openQuotes(state: TypographyState, text: string): OpenQuotes {
	const { quote_open, quote_close, inner_open, inner_close } = state.profile;
	// The opening quote may lie before what a long text still shows.
	const isUnseen = isTruncated(state.data, text) && state.quoteOpen;
	const open: OpenQuotes = {
		outer: isUnseen,
		outerOnLine: isUnseen && state.quoteOpenOnLine,
		inner: 0,
		straight: false,
		straightOnLine: false
	};
	for (let i = 0; i < text.length; i++) {
		const char = text.charAt(i);
		if (isIn(LINE_BREAKS, char)) {
			Object.assign(open, { outerOnLine: false, inner: 0, straight: false, straightOnLine: false });
		} else if (char === quote_open || char === quote_close) {
			open.outer = open.outerOnLine =
				quote_open === quote_close
					? opensWord(state, text.charAt(i - 1), true)
					: char === quote_open;
		} else if (char === inner_open) open.inner++;
		else if (char === inner_close) open.inner = Math.max(0, open.inner - 1);
		else if (char === '"' && (open.straight || !closesAfter(state, text.charAt(i - 1)))) {
			open.straight = !open.straight;
			open.straightOnLine = true;
		}
	}
	return open;
}

/** Whether a quote right after `prev` closes; left alone there, it is an inch mark. */
export const closesAfter = (state: TypographyState, prev: string): boolean =>
	endsProse(state.data, prev, state.beforeClosing);

/** The `{` still open, for a text that ends with a brace or is short; a smiley's is not one. */
export function openBraces(state: TypographyState, text: string): number {
	if (isTruncated(state.data, text))
		return Math.max(0, state.braces + (text.endsWith('{') ? 1 : -1));
	let open = 0;
	for (const [brace] of text.matchAll(/(?<![:;])[{}]/g))
		open = Math.max(0, open + (brace === '{' ? 1 : -1));
	return open;
}

/** Whether a line ends inside the parentheses of a call, `name(…`. */
function isInCall(state: TypographyState, line: string): boolean {
	// Stryker disable next-line ArrayDeclaration: only `true` entries count, and a planted string is none.
	const calls: boolean[] = [];
	for (const { 0: paren, index } of line.matchAll(/[()]/g)) {
		if (paren === '(') calls.push(endsName(state.data, line.charAt(index - 1)));
		else calls.pop();
	}
	return calls.includes(true);
}

/** Whether the line that ends the text is code: a formula, a marker, a call. */
function isCodeLine(state: TypographyState, text: string, startKnown: boolean): boolean {
	const start = lineStart(text);
	const line = text.slice(start);
	if ((start > 0 || startKnown) && /^[ \t]*=/.test(line)) return true;
	return (
		state.data.code.line_markers.some((marker) => line.includes(marker)) || isInCall(state, line)
	);
}

/** Whether the caret is in code: braces, a fence, a straight quotation or a line of code. */
export function isCode(state: TypographyState, text: string, startKnown: boolean): boolean {
	const braces = isTruncated(state.data, text) ? state.braces : openBraces(state, text);
	return (
		braces > 0 ||
		text.split('```').length % 2 === 0 ||
		(state.settings.quotes && openQuotes(state, text).straight) ||
		isCodeLine(state, text, startKnown)
	);
}

/** Whether the text ends with the prefix of a string literal (`f`, `rb`). */
export function isStringPrefix(state: TypographyState, text: string): boolean {
	const word = lettersBefore(state.data, text);
	const beforeWord = text.charAt(text.length - word.length - 1);
	return (
		state.data.code.string_prefixes.includes(word.toLowerCase()) &&
		beforeWord !== state.data.apostrophe
	);
}

/** Whether `'` at the end of `text` closes a `'…'` that was left straight. */
export function closesStraightQuote(state: TypographyState, text: string): boolean {
	let open = false;
	for (let i = text.indexOf("'", lineStart(text)); i >= 0; i = text.indexOf("'", i + 1)) {
		const prev = text.charAt(i - 1);
		if (open) open = false;
		else if (isLetter(state.data, prev)) open = isStringPrefix(state, text.slice(0, i));
		else open = !isDigit(prev);
	}
	// « 'tain, j' »: one letter after a space is an elision, not the end of a quotation.
	return open && text.at(-2) !== ' ';
}
