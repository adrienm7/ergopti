// tools/test/test-mutation-template-parts-text.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Text Functions Behavior
 * DESCRIPTION:
 * What the editor's text functions (hotstring_template_text.js) answer for the
 * case, line, encoding, HTML and French typography filters, on empty, accented,
 * multi-line and astral text, with every boundary stated as an exact result.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const TEXT = loadScript('hotstring_template_text.js', 'HOTSTRING_TEMPLATE_TEXT');
const registry = JSON.parse(
	fs.readFileSync(shared('hotstrings/data/template_variables.json'), 'utf8')
);
const module_ = TEXT.create(registry);
const { filters, unaccent } = module_;
assert.ok(Object.isFrozen(TEXT) && Object.isFrozen(module_) && Object.isFrozen(filters));

/** Asserts the result of one filter for each `[input, expected]` pair. */
function check(name, cases, filter = {}) {
	for (const [input, expected] of cases)
		assert.deepStrictEqual(
			filters[name](filter, input),
			expected,
			`|${name} of ${JSON.stringify(input)}`
		);
}

/** Accents, swapped case and sentences. */
function letterCase() {
	for (const [input, expected] of [
		['', ''],
		['éàçôù', 'eacou'],
		['ÉCOLE', 'ECOLE'],
		['Æsir', 'Aesir'],
		['ÆSIR', 'AESIR'],
		['Æ', 'AE'],
		['Æ x', 'AE x'],
		['Þor', 'Thor'],
		['straße', 'strasse'],
		['ẞ', 'SS'],
		['Ω ω', 'Ω ω'],
		['e\u0301', 'e'],
		['a\u0300b\u036f', 'ab'],
		['a\u02ffb\u0370', 'a\u02ffb\u0370']
	])
		assert.strictEqual(unaccent(input), expected, `unaccent ${JSON.stringify(input)}`);
	check('unaccent', [['Été à Noël', 'Ete a Noel']]);
	check('swap_case', [
		['', ''],
		['Ab É1é', 'aB é1É']
	]);
	check('sentence', [
		['', ''],
		['HELLO WORLD', 'Hello world'],
		['a. b! c? d… e', 'A. B! C? D… E'],
		['a.b c', 'A.b c'],
		['a.\tb.\fc.\vd', 'A.\tB.\fC.\vD'],
		['a\nb\rc', 'A\nB\rC'],
		['a b', 'A b'],
		['a." b', 'A." B'],
		['"hello', '"Hello'],
		['9 ab', '9 ab'],
		['0a', '0a'],
		['a. 9 bc', 'A. 9 bc'],
		['/a', '/A'],
		[':a', ':A'],
		['élan. été', 'Élan. Été']
	]);
}

/** The word splitter behind snake, kebab, constant, pascal and camel. */
function words() {
	check('snake', [
		['', ''],
		['Hello big WORLD', 'hello_big_world'],
		['helloWorld', 'hello_world'],
		['HTMLParser', 'html_parser'],
		['parseHTML', 'parse_html'],
		['ABC', 'abc'],
		['A1B', 'a1_b'],
		['AB cd', 'ab_cd'],
		['Éléphant-Rose', 'elephant_rose'],
		['  a__b  ', 'a_b']
	]);
	// Both ends of the separator ranges of the registry.
	check('snake', [
		['a/b', 'a_b'],
		['a0b', 'a0b'],
		['a9b', 'a9b'],
		['a:b', 'a_b'],
		['a@b', 'a_b'],
		['a[b', 'a_b'],
		['a`b', 'a_b'],
		['a{b', 'a_b'],
		['a©b', 'a_b'],
		['aªb', 'aªb'],
		['a\u2000b', 'a_b'],
		['a\ufeffb', 'a_b']
	]);
	check('kebab', [['Hello big WORLD', 'hello-big-world']]);
	check('constant', [['helloWorld été', 'HELLO_WORLD_ETE']]);
	check('pascal', [
		['', ''],
		['hello big WORLD', 'HelloBigWorld'],
		['𐐨bc', '𐐀bc']
	]);
	check('camel', [
		['', ''],
		['Hello big WORLD', 'helloBigWorld']
	]);
}

/** Sorting, numbering, counting and joining lines. */
function lines() {
	check('sort_lines', [
		['', ''],
		['b\nÉ\na', 'a\nb\nÉ'],
		['abc\nab', 'ab\nabc'],
		['ab\naa', 'aa\nab'],
		['a\nA', 'A\na'],
		['é\ne', 'e\né'],
		['b\r\na\r\n', 'a\nb\n'],
		['b\ra', 'a\nb'],
		['😀\n\uffff', '\uffff\n😀']
	]);
	check('sort_lines', [['a\nc\nb\n', 'c\nb\na\n']], { text: 'desc' });
	check('unique_lines', [
		['', ''],
		['a\nb\na\n', 'a\nb\n'],
		['\n', '\n'],
		['a\n\n', 'a\n\n']
	]);
	check('number_lines', [['a\n\n \t\f\v\nb\n', '5. a\n\n \t\f\v\n6. b\n']], { n: 5 });
	check(
		'number_lines',
		[
			['\u00a0\nb', '1. \u00a0\n2. b'],
			['', '']
		],
		{ n: 1 }
	);
	check('bullet_lines', [['a\n\nb', '* a\n\n* b']], { text: '*' });
	check('quote_lines', [
		['a\n \nb\n', '> a\n>\n> b\n'],
		['a\r\nb', '> a\n> b']
	]);
	check('join_lines', [['a\r\n\n  \rb\nc\n', 'a, b, c']], { text: ', ' });
	check('count_lines', [
		['', '0'],
		['a', '1'],
		['a\n', '1'],
		['a\n\nb', '3'],
		['a\r\nb', '2']
	]);
	check('count_words', [
		['', '0'],
		['  ', '0'],
		['a  b\n\tc\f\vd\re', '5']
	]);
}

/** Base64, JSON escaping, digits and quotes. */
function encodings() {
	check('base64', [
		['', ''],
		['héllo', 'aMOpbGxv'],
		['>>>', 'Pj4+'],
		['???', 'Pz8/']
	]);
	check('base64_decode', [
		['', ''],
		['aMOpbGxv', 'héllo'],
		['aA', 'h'],
		['aGk', 'hi'],
		['aGk=', 'hi'],
		['aA==', 'h'],
		[' aG k\t\r\n\f\v= ', 'hi'],
		['Pj4-', '>>>'],
		['Pz8_', '???'],
		['77u/YQ==', '\ufeffa']
	]);
	const refused = ['a', 'abcde', 'aGk==', 'aGkx====', '====', '!!!!', 'a=Gk', 'aB', 'AA==', '/w=='];
	for (const input of refused)
		assert.deepStrictEqual(
			filters.base64_decode({}, input),
			{ reason: 'bad_base64' },
			`base64_decode refuses ${input}`
		);
	check('json_escape', [
		['', ''],
		['"\\\b\f\n\r\t', '\\"\\\\\\b\\f\\n\\r\\t'],
		['\u0000\u0001\u001f é', '\\u0000\\u0001\\u001f é']
	]);
	check('digits', [['a1-2 3.0é9', '12309']]);
	for (const [style, expected] of [
		['double', '"x"'],
		['single', "'x'"],
		['curly', '“x”'],
		['french', '«\u00a0x\u00a0»'],
		['german', '„x“']
	])
		check('quote', [['x', expected]], { text: style });
}

/** Tags, comments, hidden elements and line breaks of strip_html. */
function htmlTags() {
	check('strip_html', [
		['', ''],
		['<b>bold</b> <i>it</i>', 'bold it'],
		['a <i></i> b', 'a b'],
		['a\u0001b\u0002c\u0003d', 'abcd'],
		['<a title="x>y">z</a>', 'z'],
		["<a title='x>y'>z</a>", 'z'],
		['<a t="it\'s >">z', 'z'],
		['a < b', 'a < b'],
		['a <b', 'a <b'],
		['<i>a</i> <a x="y>z', 'a <a x="y>z'],
		['<!DOCTYPE html><?xml?>x', 'x'],
		['<!-- a > b -->c', 'c'],
		['<!---->y', 'y'],
		['<!-->x-->y', 'y'],
		['a<!-- zz', 'a'],
		['a<script>b</script>c<SCRIPT type="x">d</Script >e', 'ace'],
		['a<style>b</style>c<head>d</head>e', 'ace'],
		['a<script\n>b</script\t>c', 'ac'],
		['a<script>bbb', 'a'],
		['a<script/>bbb', 'a'],
		['<scripts>kept</scripts>', 'kept'],
		['<span>a</span>b', 'ab']
	]);
	check('strip_html', [
		['a<br>b', 'a\nb'],
		['a<BR/>b', 'a\nb'],
		['a<br><br>b', 'a\n\nb'],
		['a<br> <br> <br>b', 'a\n\nb'],
		['a</div><div>b', 'a\nb'],
		['a<br></div>b', 'a\nb'],
		['a </p> b', 'a\n\nb'],
		['a<br><p>b', 'a\n\nb'],
		['<td>a</td><td>b</td>', 'a\tb'],
		['<th>x</th>y', 'x\ty'],
		['<p>a</p>', 'a']
	]);
	for (const element of registry.html_breaks.paragraph)
		check('strip_html', [[`a<${element}>b`, 'a\n\nb']]);
	for (const element of registry.html_breaks.block)
		check('strip_html', [[`a<${element}>b`, 'a\nb']]);
}

/** Named and numeric entities of strip_html. */
function htmlEntities() {
	check('strip_html', [
		['&amp;&lt;&gt;&quot;', '&<>"'],
		['a&nbsp;b', 'a b'],
		['&#233;&#xE9;&#XE9;', 'ééé'],
		['a&#160;b&#xA0;c', 'a b c'],
		['&#161;', '¡'],
		['&#x2603;', '☃'],
		['&#xD7FF;&#xE000;', '\ud7ff\ue000'],
		['&#x10FFFF;', '\u{10ffff}'],
		['&#0;', '&#0;'],
		['&#xD800;', '&#xD800;'],
		['&#xDFFF;', '&#xDFFF;'],
		['&#x110000;', '&#x110000;'],
		['&#00000065;', '&#00000065;'],
		['&#x0000041;', '&#x0000041;'],
		['&#0000065;', 'A'],
		['&unknown; &constructor;', '&unknown; &constructor;'],
		['&#x41 &#65', '&#x41 &#65']
	]);
}

/** French quotes, apostrophes and spaces before the high marks. */
function typography() {
	const french = (cases) =>
		check(
			'french_typography',
			// `~` stands for a narrow no-break space, `_` for a no-break space.
			cases.map(([input, expected]) => [
				input,
				expected.replace(/~/g, '\u202f').replace(/_/g, '\u00a0')
			])
		);
	french([
		['', ''],
		['Quoi?', 'Quoi~?'],
		['Quoi ?', 'Quoi~?'],
		['Quoi\u00a0\u202f\u2009?', 'Quoi~?'],
		['a; b! c: d', 'a~; b~! c_: d'],
		['a?\nb?\rc?\td? e', 'a~?\nb~?\rc~?\td~? e'],
		['http://x 12:30 a?b', 'http://x 12:30 a?b'],
		['?', '?'],
		['  ?', '  ?'],
		['a\n?', 'a\n?'],
		['a\r ?', 'a\r ?'],
		['a\t?', 'a\t?'],
		['( ? [ ? ¿ ? ¡ ?', '(? [? ¿? ¡?'],
		['Oh!!', 'Oh~!!'],
		['Quoi?!', 'Quoi~?!'],
		['(quoi?) [a!] b?” c!’ d?\' e!" f?…', '(quoi~?) [a~!] b~?” c~!’ d~?\' e~!" f~?…'],
		['a?...', 'a~?…'],
		['a:) b;)', 'a:) b;)'],
		['a?b!c', 'a?b!c'],
		['Fin...', 'Fin…'],
		['"a"', '«_a_»'],
		['"a" "b"', '«_a_» «_b_»'],
		['"a', '"a'],
		['"a\n"b"\r"c"', '"a\n«_b_»\r«_c_»'],
		['«  x  »', '«_x_»'],
		['a?»', 'a~?_»'],
		["l'été", 'l’été'],
		['l\'"x"', 'l’«_x_»'],
		["'a a' a'1 1'a", "'a a' a'1 1'a"],
		["a'", "a'"],
		['50 % 5 € 5 $ 5 £ 5 ¥ 5 ‰ 5 °', '50_% 5_€ 5_$ 5_£ 5_¥ 5_‰ 5_°'],
		['50% a % %', '50% a % %'],
		[' %', ' %'],
		['0\u202f% 9\u2009%', '0_% 9_%']
	]);
}

letterCase();
words();
lines();
encodings();
htmlTags();
htmlEntities();
typography();
console.log('template text functions: case, words, lines, encodings, HTML and typography hold');
