// packages/features/hotstrings/web/tests/web/unit/typography_context.test.ts

/**
 * What the typography rules read around the caret, each answer at its
 * boundary: characters and words, open quotes and braces, lines of code, and
 * the sides of each language's quotes.
 */

import { describe, expect, it } from 'vitest';
import { TypographyEngine } from '../../../src/web/index.js';
import {
	closesStraightQuote,
	isCode,
	isStringPrefix,
	openBraces,
	openQuotes
} from '../../../src/web/typography_code.js';
import {
	endsName,
	isCodeWord,
	isDigit,
	isLetter,
	lettersBefore,
	quoteSides
} from '../../../src/web/typography_text.js';
import { DATA, DEFAULTS } from './typing_session.js';

/** The memory a new engine gives its rules. */
const state = (language = 'fr', quotes = true) =>
	new TypographyEngine(DATA, { ...DEFAULTS, language, quotes })['state'];

/** A text that fills the context and ends with `tail`. */
const long = (tail: string) => 'a '.repeat(DATA.context_chars) + tail;

const quotes = (
	outer: boolean,
	outerOnLine: boolean,
	inner = 0,
	straight = false,
	line = false
) => ({
	outer,
	outerOnLine,
	inner,
	straight,
	straightOnLine: line
});

describe('characters and words', () => {
	it.each(['0', '9'])('%s is a digit', (char) => expect(isDigit(char)).toBe(true));
	it.each(['/', ':', 'a', '12', ''])('%j is no digit', (char) => expect(isDigit(char)).toBe(false));
	it('knows no letter in nothing', () => expect(isLetter(DATA, '')).toBe(false));
	it.each(['a', 'é', '7', '_'])('lets %s end a name', (char) =>
		expect(endsName(DATA, char)).toBe(true)
	);
	it.each(['-', ' ', '.', '(', ''])('lets %j end no name', (char) =>
		expect(endsName(DATA, char)).toBe(false)
	);
	it.each([
		['ab cd', 'cd'],
		['abcd', 'abcd'],
		['ab4', ''],
		['x1cd', 'cd'],
		['', '']
	])('reads the letters ending %j', (text, letters) =>
		expect(lettersBefore(DATA, text)).toBe(letters)
	);
	it.each(['a/b', '/usr', 'me@x', 'x_y', 'f(', 'a.b', '3.5', 'x(1'])('takes %s for code', (word) =>
		expect(isCodeWord(DATA, word)).toBe(true)
	);
	it.each(['mot', '(mot', 'fin.', '.net', '-.b', 'a.-', '-(', 'a-b', ''])(
		'takes %j for a word',
		(word) => expect(isCodeWord(DATA, word)).toBe(false)
	);
});

describe('the sides of the quotes', () => {
	const sides = (language: string) => quoteSides(DATA, DATA.languages[language]!);

	it('puts each quote of German on its own side', () => {
		const { beforeOpening, beforeClosing } = sides('de');
		for (const char of ['„', '‚', '(']) expect(beforeOpening).toContain(char);
		for (const char of ['“', '‘']) expect(beforeOpening).not.toContain(char);
		for (const char of ['“', '‘', ')']) expect(beforeClosing).toContain(char);
		for (const char of ['„', '‚']) expect(beforeClosing).not.toContain(char);
	});

	it('counts a Swedish mark that opens and closes as a closing one', () => {
		expect(sides('sv').beforeOpening).not.toContain('”');
		expect(sides('sv').beforeClosing).toContain('”');
	});
});

describe('the quotes still open', () => {
	it.each([
		['mot', quotes(false, false)],
		['« a', quotes(true, true)],
		['« a »', quotes(false, false)],
		['« a\nb', quotes(true, false)],
		['« a\rb', quotes(true, false)],
		['“a', quotes(false, false, 1)],
		['“a“b', quotes(false, false, 2)],
		['“a“b”', quotes(false, false, 1)],
		['””“', quotes(false, false, 1)],
		['“a\nb', quotes(false, false)],
		['"a', quotes(false, false, 0, true, true)],
		['"a"', quotes(false, false, 0, false, true)],
		['"5"', quotes(false, false, 0, false, true)],
		['12"', quotes(false, false)],
		['"a\nb', quotes(false, false)]
	])('reads %j', (text, open) => expect(openQuotes(state(), text)).toEqual(open));

	it('reads a mark that both opens and closes by its place', () => {
		expect(openQuotes(state('sv'), 'a ”b')).toEqual(quotes(true, true));
		expect(openQuotes(state('sv'), 'a ”b”')).toEqual(quotes(false, false));
	});

	it('counts no inner quote in a language without any', () => {
		expect(openQuotes(state('en'), 'ab')).toEqual(quotes(false, false));
	});

	it('remembers the quotation of a text longer than the context only', () => {
		const memory = state();
		memory.quoteOpen = memory.quoteOpenOnLine = true;
		expect(openQuotes(memory, long('b'))).toEqual(quotes(true, true));
		expect(openQuotes(memory, 'b')).toEqual(quotes(false, false));
		memory.quoteOpenOnLine = false;
		expect(openQuotes(memory, long('b'))).toEqual(quotes(true, false));
		memory.quoteOpen = false;
		memory.quoteOpenOnLine = true;
		expect(openQuotes(memory, long('b'))).toEqual(quotes(false, false));
	});
});

describe('the braces still open', () => {
	it.each([
		['a{', 1],
		['{a{', 2],
		['{}', 0],
		['}{', 1],
		['{{}', 1],
		[':{', 0],
		[';{', 0],
		['{ :}', 1],
		['{ ;}', 1]
	])('counts %j, smileys apart', (text, open) => expect(openBraces(state(), text)).toBe(open));

	it('counts on from memory once the beginning is out of sight', () => {
		const memory = state();
		memory.braces = 2;
		expect(openBraces(memory, long('{'))).toBe(3);
		expect(openBraces(memory, long('}'))).toBe(1);
		memory.braces = 0;
		expect(openBraces(memory, long('}'))).toBe(0);
	});

	it('reads an open brace as code, from memory for a long text', () => {
		const memory = state();
		expect(isCode(memory, '{ mot', true)).toBe(true);
		expect(isCode(memory, '{} mot', true)).toBe(false);
		expect(isCode(memory, `{ ${long('mot')}`, true)).toBe(false);
		memory.braces = 1;
		expect(isCode(memory, long('mot'), true)).toBe(true);
	});
});

describe('a line of code', () => {
	const code = (text: string, startKnown = true) => isCode(state(), text, startKnown);

	it.each(['```\nmot', '```\n```\n```\nmot', '`````\nmot', '````\nmot'])(
		'is inside the open fence of %j',
		(text) => expect(code(text)).toBe(true)
	);
	it.each(['```\n```\nmot', '``````\nmot', '``\nmot'])('is outside a fence in %j', (text) =>
		expect(code(text)).toBe(false)
	);

	it('reads a formula only when the start of its line is known', () => {
		for (const text of ['=SOMME', '  =a', '\t=a']) expect(code(text)).toBe(true);
		expect(code('=SOMME', false)).toBe(false);
		expect(code('a\n=b', false)).toBe(true);
		expect(code('\n=a', false)).toBe(true);
		expect(code('a=b')).toBe(false);
	});

	it('reads each marker on the current line only', () => {
		for (const marker of DATA.code.line_markers) expect(code(`a ${marker} b`)).toBe(true);
		expect(code('->b', false)).toBe(true);
		expect(code('a == b\nmot')).toBe(false);
	});

	it.each(['f(x', '_(x', '3(x', 'a.f( x', 'f((x', '(f(x', 'f(a) g(x', ')f(x', 'a\nf(x'])(
		'is inside the call of %j',
		(text) => expect(code(text)).toBe(true)
	);
	it.each(['(x', 'f (x', 'f(a) mot', ')(x', 'f(x) (y', 'f(\nmot', '))(x'])(
		'is in no call in %j',
		(text) => expect(code(text)).toBe(false)
	);

	it('reads a straight quotation as code only when quotes are converted', () => {
		expect(code('"abc')).toBe(true);
		expect(code('"abc"')).toBe(false);
		expect(isCode(state('fr', false), '"abc', true)).toBe(false);
	});
});

describe('string literals and straight single quotes', () => {
	it.each(['f', 'F', 'rb', 'x=br', '( u', "l'f"])('takes %j for a string prefix', (text) =>
		expect(isStringPrefix(state(), text)).toBe(true)
	);
	it.each(['x', 'elf', 'l’f', ''])('takes %j for no string prefix', (text) =>
		expect(isStringPrefix(state(), text)).toBe(false)
	);

	it.each(["'mot", "say 'mot", "f'abc", "'a", "'.", "' ab", "a\n'mot", "'tain, ja", "'tain,-j"])(
		'closes the straight quotation of %j',
		(text) => expect(closesStraightQuote(state(), text)).toBe(true)
	);
	it.each([
		'mot',
		"'mot' et",
		"5'ab",
		"l'abc",
		"'mot\net ab",
		"'ab' cd",
		"'a.' cd",
		"'tain, j",
		"' a"
	])('closes no quotation in %j', (text) => expect(closesStraightQuote(state(), text)).toBe(false));
});
