// tools/test/mutation/tools/mutation-verdicts/tokens.test.js

/**
 * ==============================================================================
 * MODULE: Lua and AutoHotkey Tokens
 * DESCRIPTION:
 * What the operators read: every token with its place, and no character of a
 * comment, so that no mutant ever changes one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import tokensModule from '../../../../mutation/tokens.cjs';

const { tokenize } = tokensModule;
const texts = (source, language) => tokenize(source, language).map((token) => token.text);
const typed = (source, language) =>
	tokenize(source, language).map((token) => `${token.type} ${token.text}`);

test('every token says its kind, its offsets and its lines', () => {
	assert.deepEqual(tokenize('ab = 1\n"x"', 'lua'), [
		{ type: 'name', text: 'ab', start: 0, end: 2, line: 1, endLine: 1 },
		{ type: 'operator', text: '=', start: 3, end: 4, line: 1, endLine: 1 },
		{ type: 'number', text: '1', start: 5, end: 6, line: 1, endLine: 1 },
		{ type: 'string', text: '"x"', start: 7, end: 10, line: 2, endLine: 2 }
	]);
});

test('lines are counted through comments, blanks and strings over lines', () => {
	const lines = tokenize('a --[[\n\n]] b\n\nc [[\n]] d', 'lua').map(
		(token) => `${token.text.replace('\n', '/')}:${token.line}`
	);
	assert.deepEqual(lines, ['a:1', 'b:3', 'c:5', '[[/]]:5', 'd:6']);
});

test('the long Lua operators are one token each', () => {
	const signs = ['...', '..', '==', '~=', '<=', '>=', '<<', '>>', '//', '::'];
	assert.deepEqual(texts(signs.join(' '), 'lua'), signs);
	assert.deepEqual(
		texts('a+-*/%^#&~|< > = (){}[];:,.', 'lua').join(' '),
		[
			'a',
			'+',
			'-',
			'*',
			'/',
			'%',
			'^',
			'#',
			'&',
			'~',
			'|',
			'<',
			'>',
			'=',
			'(',
			')',
			'{',
			'}',
			'[',
			']',
			';',
			':',
			',',
			'.'
		].join(' ')
	);
});

test('the long AutoHotkey operators are one token each', () => {
	const signs = [
		'>>>=',
		'//=',
		'<<=',
		'>>=',
		'>>>',
		'**',
		'??=',
		'!==',
		'??',
		':=',
		'+=',
		'-=',
		'*=',
		'/=',
		'.=',
		'|=',
		'&=',
		'^=',
		'==',
		'!=',
		'~=',
		'<=',
		'>=',
		'=>',
		'&&',
		'||',
		'++',
		'--',
		'<<',
		'>>',
		'//'
	];
	assert.deepEqual(texts(signs.join(' '), 'ahk'), signs);
	const single = '- + * / < > = ! ~ & | ^ ? : . , ( ) { } [ ] % #'.split(' ');
	assert.deepEqual(texts(single.join(' '), 'ahk'), single);
});

test('names hold any letter, digits and underscores', () => {
	assert.deepEqual(typed('_é2 x_9', 'lua'), ['name _é2', 'name x_9']);
});

test('numbers in hexadecimal, with a point and with an exponent', () => {
	assert.deepEqual(typed('0x1F 0Xab 1.5 .5 1. 2e3 2E-3 4e+1', 'lua'), [
		'number 0x1F',
		'number 0Xab',
		'number 1.5',
		'number .5',
		'number 1.',
		'number 2e3',
		'number 2E-3',
		'number 4e+1'
	]);
});

test('a quoted string ends at its own quote, past the escaped ones', () => {
	assert.deepEqual(typed(`"a\\"b" 'c\\'d' x`, 'lua'), [
		`string "a\\"b"`,
		`string 'c\\'d'`,
		'name x'
	]);
	assert.deepEqual(typed('"a`"b" \'it"s\' "c\\" y', 'ahk'), [
		'string "a`"b"',
		"string 'it\"s'",
		'string "c\\"',
		'name y'
	]);
});

test('a quote its line does not close is skipped, and the line goes on', () => {
	assert.deepEqual(texts('"ab\ncd"', 'lua'), ['ab', 'cd']);
	assert.deepEqual(texts("x = 'tail", 'lua'), ['x', '=', 'tail']);
});

test('characters no expression reads are left out', () => {
	assert.deepEqual(texts('a @ $ b', 'lua'), ['a', 'b']);
});

test('a Lua long string holds everything to its own closing', () => {
	assert.deepEqual(typed('[[a "b" ]] [==[ ]] ]=] ]==] z', 'lua'), [
		'string [[a "b" ]]',
		'string [==[ ]] ]=] ]==]',
		'name z'
	]);
	assert.deepEqual(typed('a [[never\nclosed', 'lua'), ['name a', 'string [[never\nclosed']);
});

test('a Lua comment is dropped, long ones to their closing, others to the line end', () => {
	assert.deepEqual(texts('a -- b\nc', 'lua'), ['a', 'c']);
	assert.deepEqual(texts('a --[=[ x ]] y\n]=] c', 'lua'), ['a', 'c']);
	assert.deepEqual(texts('a --[ b\nc', 'lua'), ['a', 'c']);
	assert.deepEqual(texts('a -- to the end', 'lua'), ['a']);
	assert.deepEqual(texts('a --[[ never closed', 'lua'), ['a']);
});

test('an AutoHotkey comment starts a line or follows a blank', () => {
	assert.deepEqual(texts('; all\na ; rest\nb', 'ahk'), ['a', 'b']);
	assert.deepEqual(texts('\t; indented\nc\t;tab', 'ahk'), ['c']);
	assert.deepEqual(texts('a;b', 'ahk'), ['a', 'b']);
	assert.deepEqual(texts('\uFEFF; after a mark\nx', 'ahk'), ['x']);
	assert.deepEqual(texts('a ; to the end', 'ahk'), ['a']);
});

test('an AutoHotkey block comment starts its line and may never close', () => {
	assert.deepEqual(texts('/* a\nb */ c\n\t/* d */e', 'ahk'), ['c', 'e']);
	assert.deepEqual(texts('a /* b', 'ahk'), ['a', '/', '*', 'b']);
	assert.deepEqual(texts('x\n/* never', 'ahk'), ['x']);
});

test('a percent sign and a star are operators, not comments, in AutoHotkey', () => {
	assert.deepEqual(texts('n.%A% -- c', 'ahk'), ['n', '.', '%', 'A', '%', '--', 'c']);
});

test('a byte order mark and blanks give no token', () => {
	assert.deepEqual(texts('\uFEFF \t\r\n a', 'lua'), ['a']);
});

test('another language is refused', () => {
	assert.throws(() => tokenize('a', 'python'), /no tokenizer for python/);
});

test('one escaped character is skipped, not the quote after it', () => {
	assert.deepEqual(texts('"\\a" x "y"', 'lua'), ['"\\a"', 'x', '"y"']);
});

test('a block comment after a byte order mark starts its line', () => {
	assert.deepEqual(texts('\uFEFF/* a */ x', 'ahk'), ['x']);
});

test('a first line that is empty is counted', () => {
	assert.equal(tokenize('\na', 'lua')[0].line, 2);
});
