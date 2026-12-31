// tools/test/test-text-and-colour-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Text, Digest And Colour Helpers
 * DESCRIPTION:
 * What the small pure helpers of the tools promise: the escapers, the sentence
 * length scan, the MD4 digest, the OKLCH conversion and its contrast, and the
 * TOML value comparison. Each expected value comes from outside the helper: the
 * vectors of RFC 1320, the matrices of CSS Color 4 computed apart, WCAG's
 * published ratios, or a text written by hand and read back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const escaping = require('../lib/text/text-escape.cjs');
const { md4 } = require('../lib/host/md4.cjs');
const { MAX_WORDS, longSentences } = require('../lib/text/sentences.cjs');
const colour = require('../lib/colors/oklch.cjs');
const { isPlainObject, sameValue } = require('../lib/text/toml-values.cjs');

// ===========================
// ======= 1/ Escapers =======
// ===========================

const METACHARACTERS = '.*+?^${}()|[]\\';
assert.equal(escaping.escapeRegExp('a.b'), 'a\\.b');
assert.equal(escaping.escapeRegExp('a-b/c d'), 'a-b/c d', 'what means nothing stays as written');
assert.equal(escaping.escapeRegExp(12.5), '12\\.5');
for (const char of METACHARACTERS) {
	assert.equal(escaping.escapeRegExp(char), `\\${char}`);
	assert.equal(escaping.escapeRegExpLiteral(char), `\\${char}`);
}
assert.ok(new RegExp(`^${escaping.escapeRegExp(METACHARACTERS)}$`).test(METACHARACTERS));
assert.equal(escaping.escapeRegExpLiteral('/a.b/'), '\\/a\\.b\\/');
assert.equal(escaping.escapeRegExpLiteral(1.5), '1\\.5');

for (const text of ["it's", 'a\\', "\\'", 'a"b`c', ''])
	assert.equal(
		vm.runInNewContext(`'${escaping.escapeSingleQuoted(text)}'`),
		text,
		`${JSON.stringify(text)} reads back`
	);
assert.equal(escaping.escapeSingleQuoted('a\'b\\c"d'), 'a\\\'b\\\\c"d');
for (const end of ['\r', '\n', '\u2028', '\u2029'])
	assert.throws(
		() => escaping.escapeSingleQuoted(`a${end}b`),
		(error) => error.message.endsWith(JSON.stringify(`a${end}b`)),
		'a line break names the refused text'
	);

const CELLS = {
	'a|b': 'a\\|b',
	'a\\|b': 'a\\\\\\|b',
	'a\\\\|b': 'a\\\\\\\\\\|b',
	'|a|': '\\|a\\|',
	'C:\\Windows': 'C:\\Windows',
	'a\nb\r\nc\n\nd': 'a b c  d',
	'a\rb': 'a\rb'
};
for (const [text, expected] of Object.entries(CELLS))
	assert.equal(escaping.escapeTableCell(text), expected, JSON.stringify(text));

// ===========================
// ======= 2/ Sentences =======
// ===========================

/** A sentence of `count` words, without its end. */
const words = (count, first = 'Word') =>
	[first, ...Array.from({ length: count - 1 }, (_, index) => `w${index}`)].join(' ');
const lengths = (text) => longSentences(text).map((sentence) => sentence.words);

assert.equal(MAX_WORDS, 29, 'WCAG scan of the site refuses 30 words');
assert.deepEqual(lengths(`${words(29)}.`), []);
assert.deepEqual(longSentences(`${words(30)}.`), [
	{ words: 30, start: `${words(30)}.`.slice(0, 60) }
]);
assert.deepEqual(lengths(''), []);
const SPLITS = {
	'a full stop': [`${words(20)}. ${words(20)}.`, []],
	'a question mark': [`${words(20)}? ${words(20)}`, []],
	'an exclamation mark': [`${words(20)}! ${words(20)}`, []],
	'an ellipsis': [`${words(20)}… ${words(20)}`, []],
	'a quoted sentence': [`${words(20)}. ${words(20, '«Word')}`, []],
	'a straight quote': [`${words(20)}. ${words(20, '"Word')}`, []],
	'a curly quote': [`${words(20)}. ${words(20, '“Word')}`, []],
	'an accented capital': [`${words(20)}. ${words(20, 'École')}`, []],
	'a capital past Ø': [`${words(20)}. ${words(20, 'Ùne')}`, []],
	'a digit': [`${words(20)}. ${words(20, '3')}`, []],
	'a line break after a full stop': [`${words(20)}.\n${words(20)}`, []],
	'a small letter goes on': [`${words(20)}. ${words(20, 'word')}`, [40]],
	'a comma goes on': [`${words(20)}, ${words(20)}`, [40]],
	'an empty line': [`${words(20)}\n\n${words(20)}`, []],
	'a line of spaces': [`${words(20)}\n \t\n${words(20)}`, []],
	'a line break alone goes on': [`${words(20)}\n${words(20)}`, [40]],
	'a list item': [`${words(20)}\n- ${words(20)}`, []],
	'an indented starred item': [`${words(20)}\n  * ${words(20)}`, []],
	'a numbered item': [`${words(20)}\n12. ${words(20)}`, []],
	'a dash that is no item goes on': [`${words(20)}\n-${words(20)}`, [40]],
	'the second sentence is long': [`${words(5)}. ${words(31)}.`, [31]]
};
for (const [name, [text, expected]] of Object.entries(SPLITS))
	assert.deepEqual(lengths(text), expected, name);

const UNCOUNTED = [
	`# ${words(40)}`,
	`| ${words(40)} |`,
	`${words(29)} - & — ...`,
	`- ${words(29)}`,
	`  12. ${words(29, 'word')}`,
	`# T\n${words(29, 'word')}`,
	`> ${words(29)}`,
	`${words(28)} <a title="more words than one">link</a>`
];
for (const text of UNCOUNTED) assert.deepEqual(lengths(text), [], text);
assert.deepEqual(
	lengths(`${words(20)}\n# ${words(20)}\n${words(20)}`),
	[],
	'a heading ends a block'
);
assert.deepEqual(lengths(`${words(29)} #2`), [30], 'only a line that starts with # is a heading');
assert.deepEqual(
	longSentences(`- **Some** _text_ \`of\` [a   link] ${words(30)}`)[0].start,
	`Some text of a link ${words(30)}`.slice(0, 60),
	'the reported start has no mark and one space between words'
);
assert.deepEqual(lengths(`2. ${words(30)}`), [30], 'the number of an item is no word');
assert.deepEqual(lengths(`Pre- ${words(29, 'word')}`), [30], 'a word ending in a dash is no item');
assert.deepEqual(lengths(`   ${words(30)}  `)[0], 30);
assert.equal(longSentences(`   ${words(30)}  `)[0].start.startsWith('Word'), true);
assert.deepEqual(
	lengths(`é ${words(28)} 7`),
	[30],
	'a letter of any alphabet and a digit are words'
);

// ===========================
// ======= 3/ MD4 =======
// ===========================

const VECTORS = {
	'': '31d6cfe0d16ae931b73c59d7e0c089c0',
	a: 'bde52cb31de33e46245e05fbdbd6fb24',
	abc: 'a448017aaf21d8525fc10ae87aa6729d',
	'message digest': 'd9130a8164549fe818874806e1c7014b',
	abcdefghijklmnopqrstuvwxyz: 'd79e1c308aa5bbcdeea8ed63df412da9',
	ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:
		'043f8582f241db351ce627e153e7f0e4',
	['1234567890'.repeat(8)]: 'e33b4ddc9c38f2199c3e7b164fcc0536',
	// The two sides of each padding limit, as OpenSSL digests them.
	['a'.repeat(55)]: 'c889c81dd86c4d2e025778944ea02881',
	['a'.repeat(56)]: 'd5f9a9e9257077a5f08b0b92f348b0ad',
	['a'.repeat(64)]: '52f5076fabd22680234a3fa9f9dc5732',
	['a'.repeat(119)]: 'e65dd227ccef97fa1d34d70189120f76',
	['a'.repeat(120)]: 'b03ddbd470b47c013e0c7ab2ddd763db'
};
for (const [message, expected] of Object.entries(VECTORS))
	assert.equal(md4(Buffer.from(message)).toString('hex'), expected, `MD4 of ${message}`);

// ===========================
// ======= 4/ Colours =======
// ===========================

const OKLCH = [
	[1, 0, 0, '#ffffff'],
	[0, 0, 0, '#000000'],
	[0.5, 0, 0, '#636363'],
	[0.1, 0, 0, '#030303'],
	[0.12, 0.01, 60, '#080503'],
	[0.7, 0.1, 200, '#40b1b7'],
	[0.6, 0.12, 30, '#bd6254'],
	[0.4, 0.08, 300, '#4e3d6c'],
	[0.85, 0.09, 120, '#c6d794'],
	[0.3, 0.05, 250, '#192f46'],
	[0.5, 0.12, -60, '#6e519d'],
	// Outside sRGB: the chroma is reduced, the lightness and the hue are kept.
	[0.6, 0.4, 30, '#ee1300'],
	[0.7, 0.4, 140, '#3abd00'],
	[0.45, 0.4, 264, '#0032e2'],
	[0.9, 0.3, 90, '#ffda74'],
	[0.7, 0.3, 0, '#ff5799'],
	[0.8, 0.35, 330, '#ff8cf6'],
	[0.97, 0.3, 200, '#d9fdff'],
	[0.2, 0.3, 10, '#31000e'],
	[1, 0.2, 50, '#ffffff'],
	[0, 0.2, 50, '#000000']
];
for (const [L, C, h, hex] of OKLCH)
	assert.equal(colour.oklchToHex(L, C, h), hex, `oklch(${L} ${C} ${h})`);
for (const [L, C, h] of [
	[-0.01, 0, 0],
	[1.01, 0, 0],
	[NaN, 0, 0],
	[0.5, -0.01, 0],
	[0.5, NaN, 0],
	[0.5, 0, NaN],
	[0.5, 0, Infinity]
])
	assert.throws(() => colour.oklchToHex(L, C, h), {
		message: `oklch(${L} ${C} ${h}) is not a color`
	});

assert.deepEqual(colour.channels('#0a80ff'), [10, 128, 255]);
assert.equal(colour.veiled('#ffffff', '#000000', 0.5), '#808080');
assert.equal(colour.veiled('#ff0010', '#00ff20', 0), '#00ff20');
assert.equal(colour.veiled('#ff0010', '#00ff20', 1), '#ff0010');
assert.equal(colour.veiled('#ff0000', '#0a0a0a', 0.2), '#3b0808');

/** A ratio rounded as published. */
const ratio = (a, b) => Number(colour.contrast(a, b).toFixed(2));
assert.equal(ratio('#000000', '#ffffff'), 21);
assert.equal(ratio('#ffffff', '#000000'), 21, 'the order of the colours changes nothing');
assert.equal(ratio('#ffffff', '#0a0a0a'), 19.8, 'the straight part of the transfer curve');
assert.equal(ratio('#123456', '#123456'), 1);
assert.equal(ratio('#767676', '#ffffff'), 4.54);
assert.equal(ratio('#777777', '#ffffff'), 4.48);
assert.equal(ratio('#ff0000', '#ffffff'), 4);
assert.equal(ratio('#008000', '#ffffff'), 5.14);
assert.equal(ratio('#0000ff', '#ffffff'), 8.59);
assert.equal(ratio('#0a0a0a', '#000000'), 1.06);

// ==================================
// ======= String literals =======
// ==================================

const upper = (hex) => `<${hex.toUpperCase()}>`;
assert.equal(escaping.rewriteJsonUnicodeEscapes('"\\u001b\\u00E9"', upper), '"<001B><00E9>"');
assert.equal(
	escaping.rewriteJsonUnicodeEscapes('"\\\\u0041 \\\\\\u0041"', upper),
	'"\\\\u0041 \\\\<0041>"',
	'a backslash of the text opens no escape'
);
for (const [text, literal] of [
	['a "b" \\u0041', '"a \\"b\\" \\\\u0041"'],
	['\u0001\u001b2', '"\\001\\02' + '72"'],
	['\ud800', '"\ud800"']
])
	assert.equal(escaping.quoteLua(text), literal, JSON.stringify(text));
for (const [text, literal] of [
	['a "b"; `c', '"a `"b`"`; ``c"'],
	['\t\r\n', '"`t`r`n"'],
	['C:\\new', '"C:\\new"']
])
	assert.equal(escaping.quoteAhk(text), literal, JSON.stringify(text));

// ==============================
// ======= 5/ TOML values =======
// ==============================

assert.equal(isPlainObject({}), true);
for (const value of [null, undefined, [], 'a', 1, true, () => 1])
	assert.equal(isPlainObject(value), false, String(value));
assert.equal(sameValue({ a: [1, { b: 'c' }] }, { a: [1, { b: 'c' }] }), true);
for (const [left, right] of [
	[1, '1'],
	[
		[1, 2],
		[2, 1]
	],
	[{ a: 1 }, { a: 2 }],
	[[], {}],
	[null, false]
])
	assert.equal(sameValue(left, right), false, JSON.stringify([left, right]));

console.log('text and colour helpers: ok');
