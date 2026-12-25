// packages/features/hotstrings-web/src/web/typography_text.ts

/** The characters and words the typography rules read (typography_rules.ts). */

import type { TypographyData, TypographyProfile, TypographyState } from './typography_types.js';

export const LINE_BREAKS = '\n\r';

export const isIn = (set: string, char: string): boolean => char !== '' && set.includes(char);
export const isDigit = (char: string): boolean => char.length === 1 && char >= '0' && char <= '9';

/** Whether a character is a letter of the data's ranges. */
export function isLetter(data: TypographyData, char: string): boolean {
	// An empty string has the code NaN, which no range holds.
	const code = char.charCodeAt(0);
	return data.letters.some(([low, high]) => code >= low && code <= high);
}

/** Whether a character can end a name: a letter, a digit or an underscore. */
export const endsName = (data: TypographyData, char: string): boolean =>
	isLetter(data, char) || isDigit(char) || char === '_';

/** The letters that end a text. */
export function lettersBefore(data: TypographyData, text: string): string {
	let start = text.length;
	// Before the start `charAt` answers '', no letter.
	while (isLetter(data, text.charAt(start - 1))) start--;
	return text.slice(start);
}

/** The characters since the last space, no-break ones included. */
export function wordBefore(data: TypographyData, text: string): string {
	const separators = ` \t${LINE_BREAKS}${data.no_break}`;
	let start = text.length;
	while (start > 0 && !isIn(separators, text.charAt(start - 1))) start--;
	return text.slice(start);
}

/** Whether a word is a path, an address, a file name or an identifier. */
export function isCodeWord(data: TypographyData, word: string): boolean {
	return Array.from(word).some((char, i) => {
		if (isIn(data.code.word_chars, char)) return true;
		if ((char !== '(' && char !== '.') || !endsName(data, word.charAt(i - 1))) return false;
		return char === '(' || endsName(data, word.charAt(i + 1));
	});
}

/** Where the line that ends a text starts. */
export function lineStart(text: string): number {
	return Math.max(text.lastIndexOf('\n'), text.lastIndexOf('\r')) + 1;
}

/** Whether the text reached the length where its beginning is no longer seen. */
export const isTruncated = (data: TypographyData, text: string): boolean =>
	text.length >= data.context_chars;

/**
 * What a quote can follow, once the quotes of the language stand on their own
 * side: “ opens in English and closes in German. A mark that does both closes.
 */
export function quoteSides(
	data: TypographyData,
	{ quote_open, quote_close, inner_open, inner_close }: TypographyProfile
): Pick<TypographyState, 'beforeOpening' | 'beforeClosing'> {
	const closers = quote_close + inner_close;
	const openers = Array.from(quote_open + inner_open).filter((char) => !closers.includes(char));
	const without = (set: string, others: Iterable<string>): string =>
		Array.from(others).reduce((rest, char) => rest.replaceAll(char, ''), set);
	return {
		beforeOpening: without(data.before_opening, closers) + openers.join(''),
		beforeClosing: without(data.before_closing, openers) + closers
	};
}

/** Whether a quotation or a leading apostrophe can start after `prev`. */
export function opensWord(state: TypographyState, prev: string, startKnown: boolean): boolean {
	if (prev === '') return startKnown;
	return isIn(` \t${LINE_BREAKS}${state.data.no_break}${state.beforeOpening}`, prev);
}

/** Whether a sign or a closing quote can follow `prev`: a letter, a digit or one of `set`. */
export const endsProse = (data: TypographyData, prev: string, set: string): boolean =>
	isLetter(data, prev) || isDigit(prev) || isIn(set, prev);
