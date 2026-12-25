// tools/test/test-quality-css-scan.cjs

/**
 * ==============================================================================
 * MODULE: Stylesheet Quality Scan
 * DESCRIPTION:
 * What the CSS ratchet counts in one stylesheet or page: hard-coded colours,
 * pixel lengths, !important, id selectors, heavy selectors and rules outside a
 * layer, and the Selectors Level 4 specificity behind them. A count that misses
 * one form would let that form back in with the ratchet still green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { scanCss, scanFile, specificity } = require('../lib/quality/css.cjs');

/** The counts of one declaration, whose rule sits in a layer. */
const declaration = (text) => scanCss(`@layer a { b { ${text} } }`);

// ===========================
// ======= 1/ Colours =======
// ===========================

const COLOURS = {
	'color: #fff': 1,
	'color: #FFFA': 1,
	'color: #12ab34': 1,
	'color: #12ab34cd': 1,
	'color: #ff': 0,
	'color: #12345': 0,
	'color: #1234567': 0,
	'color: #123456789': 0,
	'color: #fffg': 0,
	'color: #fff-x': 0,
	'background: linear-gradient(#fff, #000)': 2,
	'width: #fff': 1,
	'color: rgb(1 2 3)': 1,
	'color: RGBA(1, 2, 3, .5)': 1,
	'color: hsl(1 2% 3%)': 1,
	'color: hsla(1, 2%, 3%, 1)': 1,
	'color: hwb(1 2% 3%)': 1,
	'color: lab(1 2 3)': 1,
	'color: lch(1 2 3)': 1,
	'color: oklab(1 2 3)': 1,
	'color: oklch(1 2 3)': 1,
	'color: color(display-p3 1 0 0)': 1,
	'color: color-mix(in oklab, var(--a), var(--b))': 0,
	'color: rgb(var(--a))': 0,
	'color: RGB(VAR(--a))': 0,
	'color: oklch(from var(--a) l c h)': 0,
	'color: oklch(from blue l c h)': 1,
	'color: rgb(calc(1 + 2) 3 4) var(--a)': 1,
	'color: rgb(calc(1 + 2) var(--a) 4)': 0,
	'color: rgb(1 2 3) rgb(var(--a))': 1,
	'color: myrgb(1 2 3)': 0,
	'color: red': 1,
	'color: Red': 1,
	'COLOR: red': 1,
	'color: reddish': 0,
	'color: red-ish': 0,
	'color: transparent': 0,
	'color: currentColor': 0,
	'color: var(--red)': 0,
	'color: x-red(1)': 0,
	'color: light-dark(white, black)': 2,
	'--angle: tan(1rad)': 0,
	'color: golds(1)': 0,
	'color: #ff"x"f': 0,
	'color: #ffurl(a)f': 0,
	'background: url(red.png)': 0,
	'background: url("#fff") #000': 1,
	"background: url('a)#fff') #000": 1,
	'background: URL(a#fff) #000': 1,
	'content: "#fff"': 0,
	"content: '#fff \\' #fff'": 0,
	'content: "#fff \\" #fff"': 0,
	'color: "a" red "b"': 1,
	"color: 'a' red 'b'": 1,
	'border: 0 solid red': 1,
	'outline: red': 1,
	'fill: red': 1,
	'stroke: red': 1,
	'box-shadow: 0 0 red': 1,
	'caret: red': 1,
	'text-decoration: red': 1,
	'column-rule: red': 1,
	'--accent: red': 1,
	'x--accent: red': 0,
	'grid-area: red': 0,
	'animation-name: tomato': 0
};
for (const [text, expected] of Object.entries(COLOURS))
	assert.equal(declaration(text).colour || 0, expected, text);

for (const name of [
	...['aliceblue', 'blueviolet', 'crimson', 'darkmagenta', 'darkslateblue', 'dimgray', 'gold'],
	...['lavender', 'lightgoldenrodyellow', 'lightskyblue', 'magenta', 'mediumslateblue'],
	...['mistyrose', 'palegoldenrod', 'powderblue', 'seagreen', 'steelblue', 'yellowgreen'],
	...['blue', 'cornsilk', 'darkkhaki', 'darkseagreen', 'deepskyblue', 'ghostwhite', 'khaki'],
	...['lightcyan', 'lightseagreen', 'linen', 'mediumseagreen', 'mintcream', 'orchid', 'plum'],
	...['sandybrown', 'springgreen']
])
	assert.deepEqual(declaration(`color: ${name}`), { colour: 1 }, name);

// ==================================
// ======= 2/ Lengths and weight =======
// ==================================

const PIXELS = {
	'width: 1px': 1,
	'width: 12px': 1,
	'width: 1.5PX': 1,
	'width: 1.25px': 1,
	'width: 1.px': 1,
	'width: .5px': 1,
	'width: .25px': 1,
	'margin: -1px 2px': 2,
	'margin: calc(1rem-1px)': 0,
	'margin: calc(1rem + 1px)': 1,
	'width: a1px': 0,
	'width: 1pxx': 0,
	'width: 1rem': 0,
	'width: var(--a-1px)': 0,
	'content: "1px"': 0,
	'background: url(1px.png)': 0
};
for (const [text, expected] of Object.entries(PIXELS))
	assert.equal(declaration(text).px || 0, expected, text);
assert.deepEqual(scanCss('@media (min-width: 40px) and (max-width: 90px) { }'), { px: 2 });
assert.deepEqual(scanCss('@import "1px.css";'), {});
assert.deepEqual(declaration('width: 1rem !important; height: 1rem'), { important: 1 });

const WEIGHTS = {
	a: [0, 0, 1],
	'my-tag': [0, 0, 1],
	_a: [0, 0, 1],
	é: [0, 0, 1],
	'*': [0, 0, 0],
	'\x7f': [0, 0, 0],
	'.a\x7fb': [0, 1, 1],
	'a b > c + d ~ e': [0, 0, 5],
	'.a': [0, 1, 0],
	'.a.b_c-d': [0, 2, 0],
	'.é.b': [0, 2, 0],
	'.a\\.b': [0, 1, 0],
	'.a\\:b c': [0, 1, 1],
	'#a': [1, 0, 0],
	'#a#b': [2, 0, 0],
	'#a.b c': [1, 1, 1],
	'[a]': [0, 1, 0],
	'[a="b"].c': [0, 2, 0],
	'[a="]"].c d': [0, 2, 1],
	"[a='#b .c']": [0, 1, 0],
	'[a="\\""] b': [0, 1, 1],
	"[a='\\''] b": [0, 1, 1],
	"[a='x]y'].b": [0, 2, 0],
	'[a="x]y"].b': [0, 2, 0],
	'[never closed .a': [0, 1, 0],
	'a:hover': [0, 1, 1],
	'a::before': [0, 0, 2],
	'a:before': [0, 0, 2],
	'a:AFTER': [0, 0, 2],
	':first-line': [0, 0, 1],
	':first-letter': [0, 0, 1],
	'::part(x)': [0, 0, 1],
	':where(#a .b)': [0, 0, 0],
	':where': [0, 0, 0],
	':is(#a, .b c)': [1, 0, 0],
	':is(.b c, #a)': [1, 0, 0],
	':is(.a.b, .c d)': [0, 2, 0],
	':is(.a b, .c)': [0, 1, 1],
	':is(.c, .a b)': [0, 1, 1],
	':is(a, b c)': [0, 0, 2],
	':is(b c, a)': [0, 0, 2],
	':is(:not(#a, b), c).d': [1, 1, 0],
	':is([a="x,y"], b)': [0, 1, 0],
	':is([a=x,#y], b)': [0, 1, 0],
	':is()': [0, 0, 0],
	':not(.a)': [0, 1, 0],
	':has(> a)': [0, 0, 1],
	':matches(a)': [0, 0, 1],
	':global(.a b)': [0, 1, 1],
	':local(#a)': [1, 0, 0],
	':nth-child(2n of #a) b': [0, 1, 1],
	':is(.a': [0, 1, 0],
	':is(.a,#b)': [1, 0, 0],
	// Every character past ASCII belongs to a name, the first one included.
	'\u0080': [0, 0, 1],
	'.a\u0080b': [0, 1, 0],
	'.a\\:.b': [0, 2, 0],
	'.\\:a': [0, 1, 0],
	'#\\:a': [1, 0, 0],
	':is': [0, 1, 0]
};
for (const [selector, expected] of Object.entries(WEIGHTS))
	assert.deepEqual(specificity(selector), expected, selector);

/** The counts of one empty rule. */
const selectors = (text) => scanCss(`${text} { }`);
const SELECTORS = {
	'.a.b c': {},
	'.a.b c d': { specificity: 1 },
	'.a.b.c': { specificity: 1 },
	'#a': { id_selector: 1 },
	'#a .b.c.d': { id_selector: 1 },
	'.a, #b, .c.d.e, .f': { id_selector: 1, specificity: 1 },
	':is(.a, .b), .c': {},
	':is(#a, #b)': { id_selector: 1 },
	'[a=","], .b': {}
};
for (const [text, expected] of Object.entries(SELECTORS))
	assert.deepEqual(selectors(text), expected, text);

// ==============================
// ======= 3/ Where a rule sits =======
// ==============================

const PLACES = {
	'a { width: 0 }': { unlayered: 1 },
	'a { }': {},
	'a { /* width: 0 */ }': {},
	'@layer x { a { width: 0 } }': {},
	'@layer x { @media print { a { width: 0 } } }': {},
	'@media print { a { width: 0 } }': { unlayered: 1 },
	'@media layer { a { width: 0 } }': { unlayered: 1 },
	'@keyframes x { from { width: 0 } to { width: 1px } }': { px: 1 },
	'@-WebKit-Keyframes x { 50% { width: 0 } }': {},
	'@keyframes-like x { a { width: 0 } }': { unlayered: 1 },
	'a { b { width: 0 } }': { unlayered: 1 },
	'a { width: 0; b { width: 0 } }': { unlayered: 2 },
	'@media print { @supports (a: b) { a { width: 0 } } }': { unlayered: 1 }
};
for (const [text, expected] of Object.entries(PLACES))
	assert.deepEqual(scanCss(text), expected, text);

// ==============================
// ======= 4/ Files =======
// ==============================

const SHEET = 'a { width: 1px }';
const EXPECTED = { px: 1, unlayered: 1 };
assert.deepEqual(scanFile('x/a.css', SHEET), EXPECTED);
assert.deepEqual(scanFile('x/A.CSS', SHEET), EXPECTED);
for (const rel of ['a.scss', 'a.js', 'css']) assert.deepEqual(scanFile(rel, SHEET), {}, rel);
for (const rel of ['a.html', 'a.htm', 'a.svelte'])
	assert.deepEqual(
		scanFile(
			rel,
			`<p>1px</p><!-- <style>${SHEET}</style>\n<style>${SHEET}</style> --><style>${SHEET}</style>` +
				`<STYLE lang="css">\n${SHEET}\n</STYLE><styles>${SHEET}</styles>`
		),
		{ px: 2, unlayered: 2 },
		`${rel}: every style block, none of a comment`
	);
assert.deepEqual(scanFile('a.html', SHEET), {});
assert.deepEqual(scanFile('a.md', `<style>${SHEET}</style>`), {}, 'an example in a text');
assert.throws(
	() => scanFile('x/a.css', 'a { '),
	/^Error: x\/a\.css: stylesheet does not parse: \S/
);

console.log('css scan: ok');
