// tools/test/ui-pages/scripts/markdown-inline.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Inline Rendering Contract
 * DESCRIPTION:
 * Pins the exact nodes the shared renderer builds from inline Markdown:
 * escapes, code spans, emphasis, images, links, autolinks and the link policy.
 *
 * FEATURES & RATIONALE:
 * 1. Whole outputs: each case states the complete tree, so a lost, doubled or
 *    misplaced character fails as much as a wrong element.
 * 2. Each construct is paired with its nearest lookalike that stays text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { Element, render, renderMarkdownInto } = require('../support/markdown-outline.cjs');

/**
 * Asserts the paragraph each inline source renders as.
 * @param {Array<[string, string]>} cases Source and the outline inside its paragraph.
 * @param {object} [options] Renderer options.
 */
function inline(cases, options) {
	for (const [source, expected] of cases) {
		assert.equal(render(source, options), `p(${expected})`, JSON.stringify(source));
	}
}

/**
 * Asserts that each source renders as itself.
 * @param {string[]} sources
 */
function literal(sources) {
	inline(sources.map((source) => [source, JSON.stringify(source)]));
}

// ==========================
// ==========================
// ======= 1/ Escapes =======
// ==========================
// ==========================

const ESCAPABLE = '\\`*_{}[]()#+-.!|~<>"\'';
for (let code = 0x21; code < 0x7f; code++) {
	const ch = String.fromCharCode(code);
	const shown = ESCAPABLE.includes(ch) ? ch : `\\${ch}`;
	inline([[`x\\${ch}y`, JSON.stringify(`x${shown}y`)]]);
}
inline([
	['a \\*b* c', '"a *b* c"'],
	['\\\\*a*', '"\\\\",em("a")'],
	['\\[a](https://x.fr/)', '"[a](",link<https://x.fr/>("https://x.fr/"),")"']
]);
literal(['a\\', '\\', 'é\\é']);

// =============================
// =============================
// ======= 2/ Code Spans =======
// =============================
// =============================

inline([
	['a `b` c', '"a ",code("b")," c"'],
	['``a ` b``', 'code("a ` b")'],
	['`a``b` c', 'code("a``b")," c"'],
	['`a``b``c` d', 'code("a``b``c")," d"'],
	['` a `', 'code("a")'],
	['`  a  `', 'code(" a ")'],
	['`   `', 'code("   ")'],
	['` a`', 'code(" a")'],
	['`a `', 'code("a ")'],
	['`a b `', 'code("a b ")'],
	['` a b`', 'code(" a b")'],
	['x ` a b `', '"x ",code("a b")'],
	['`<b>*x*</b> \\*`', 'code("<b>*x*</b> \\\\*")'],
	['`a``', '"`a``"'],
	['``a` *b*', '"``a` ",em("b")'],
	['`a` `b`', 'code("a")," ",code("b")']
]);
literal(['a `b', '``', 'a ``b']);

// ===========================
// ===========================
// ======= 3/ Emphasis =======
// ===========================
// ===========================

inline([
	['a **b** c', '"a ",strong("b")," c"'],
	['a __b__ c', '"a ",strong("b")," c"'],
	['a *b* c', '"a ",em("b")," c"'],
	['a _b_ c', '"a ",em("b")," c"'],
	['a ~~b~~ c', '"a ",del("b")," c"'],
	['*a**b**c*', 'em("a",strong("b"),"c")'],
	['**a *b* c**', 'strong("a ",em("b")," c")'],
	['_a __b__ c_', 'em("a ",strong("b")," c")'],
	['~~a `b` ~c~~', 'del("a ",code("b")," ~c")'],
	['*a *b*', 'em("a *b")'],
	['**a **b**', 'strong("a **b")'],
	['a*b*c', '"a",em("b"),"c"'],
	['**a**b', 'strong("a"),"b"'],
	['~~a~~b', 'del("a"),"b"'],
	// An underscore opens and closes only at the edge of a word
	['_a_b_', 'em("a_b")'],
	['__a__b__', 'strong("a__b")'],
	['_a_, _b_.', 'em("a"),", ",em("b"),"."'],
	['(_a_)', '"(",em("a"),")"'],
	['_a_¿', 'em("a"),"¿"'],
	['¿_a_', '"¿",em("a")'],
	['*a* *b*', 'em("a")," ",em("b")']
]);
literal([
	'~a~',
	'a * b * c',
	'** a**',
	'**a',
	'__a',
	'_a',
	'*a',
	'a*',
	'*a *',
	'a_b_',
	'a__b__',
	'é_b_',
	'À_b_',
	'9_b_',
	'Z_b_',
	'_a_b',
	'_a_é',
	'__a__b',
	'snake_case_name',
	'undefined'
]);

// =================================
// =================================
// ======= 4/ Links & Images =======
// =================================
// =================================

inline([
	['see [a](https://x.fr/) now', '"see ",link<https://x.fr/>("a")," now"'],
	['[a](https://x.fr/ "t") b', 'link<https://x.fr/>("a")," b"'],
	['[a]( https://x.fr/ )', 'link<https://x.fr/>("a")'],
	['[a](<https://x.fr/>)', 'link<https://x.fr/>("a")'],
	['[a](https://x.fr/>)', 'link<https://x.fr/>>("a")'],
	['[a](<https://x.fr/y)', '"a"'],
	['[a](https://x.fr/(y)z)w', 'link<https://x.fr/(y)z>("a"),"w"'],
	['[**a** `b`](https://x.fr/)', 'link<https://x.fr/>(strong("a")," ",code("b"))'],
	['[a [b] c](https://x.fr/)', 'link<https://x.fr/>("a [b] c")'],
	['[a\\]b](https://x.fr/)', 'link<https://x.fr/>("a]b")'],
	['[a\\[b](https://x.fr/)', 'link<https://x.fr/>("a[b")'],
	['**[a](https://x.fr/)**', 'strong(link<https://x.fr/>("a"))'],
	// No link nests in a link, whatever its form
	['[a [b](https://y.fr/) c](https://x.fr/)', 'link<https://x.fr/>("a [b](https://y.fr/) c")'],
	['[a <https://y.fr/>](https://x.fr/)', 'link<https://x.fr/>("a <https://y.fr/>")'],
	['[**https://y.fr/**](https://x.fr/)', 'link<https://x.fr/>(strong("https://y.fr/"))'],
	// A refused destination leaves the label, read as the text around it
	['x [**a** https://y.fr/](javascript:alert) b', '"x ",strong("a")," https://y.fr/ b"'],
	['[a](http://x.fr/)', '"a"'],
	['[a](/relative)', '"a"'],
	['[a]()b', '"ab"'],
	['[a](x\\))b', '"ab"'],
	['[a](x\\()b', '"ab"'],
	['[a](x\\)', '"[a](x)"'],
	// An image is its alternative text
	['![a](https://x.fr/i.png) b', '"a b"'],
	['![**a** b](i.png)c', 'strong("a")," bc"'],
	['[![a](i.png)](https://x.fr/)', 'link<https://x.fr/>("a")'],
	['![[a](https://y.fr/)](i.png)', 'link<https://y.fr/>("a")'],
	['[![[a](https://y.fr/)](i.png)](https://x.fr/)', 'link<https://x.fr/>("[a](https://y.fr/)")'],
	['[![](i.png)', '"["'],
	['!a[b](https://x.fr/)', '"!a",link<https://x.fr/>("b")']
]);
literal([
	'[a] (x)',
	'[a]x)',
	'[a](x',
	'[a(x)',
	'[a',
	'[a]',
	'(b) [a',
	'(b) ![a',
	'![a]',
	'![a',
	'![a](x',
	'a!',
	'!(a)',
	'[]'
]);

// ============================
// ============================
// ======= 5/ Autolinks =======
// ============================
// ============================

inline([
	['a <https://x.fr/y> b', '"a ",link<https://x.fr/y>("https://x.fr/y")," b"'],
	['a <http://x.fr/y> b', '"a http://x.fr/y b"'],
	['<b <https://x.fr/>', '"<b ",link<https://x.fr/>("https://x.fr/")'],
	['<https://x.fr/ y>', '"<",link<https://x.fr/>("https://x.fr/")," y>"'],
	['https://x.fr/y', 'link<https://x.fr/y>("https://x.fr/y")'],
	['http://x.fr/_a_', '"http://x.fr/_a_"'],
	['a http://x.fr/y b', '"a http://x.fr/y b"'],
	['(https://x.fr/y)', '"(",link<https://x.fr/y>("https://x.fr/y"),")"'],
	['https://x.fr/a<b', 'link<https://x.fr/a>("https://x.fr/a"),"<b"'],
	['https://x.fr/a>b', 'link<https://x.fr/a>("https://x.fr/a"),">b"'],
	['https://x.fr/a\u00a0b', 'link<https://x.fr/a>("https://x.fr/a"),"\u00a0b"'],
	['hhttps://x.fr/ hé', '"hhttps://x.fr/ hé"'],
	['https://x.fr/.), b', 'link<https://x.fr/>("https://x.fr/"),".), b"'],
	['https://x.fr/a.b,c!d b', 'link<https://x.fr/a.b,c!d>("https://x.fr/a.b,c!d")," b"'],
	// The label shows the address, never Markdown read inside it
	['https://x.fr/_a_*b*`c`[d]e', 'link<https://x.fr/_a_*b*`c`[d]e>("https://x.fr/_a_*b*`c`[d]e")'],
	['https://x.fr/a\\-b', 'link<https://x.fr/a\\-b>("https://x.fr/a\\\\-b")']
]);
for (const mark of '.,;:!?\'")]') {
	inline([
		[`https://x.fr/a${mark}`, `link<https://x.fr/a>("https://x.fr/a"),${JSON.stringify(mark)}`]
	]);
}
literal([
	'<ftp://x.fr/>',
	'<https:/x.fr>',
	'<b>a</b>',
	'< https',
	'https:',
	'ahttps://x.fr/',
	'he ho'
]);

// ==============================
// ==============================
// ======= 6/ Link Policy =======
// ==============================
// ==============================

const asked = [];
const opened = [];
const policy = {
	allow(url) {
		asked.push(url);
		return url.endsWith('/yes');
	},
	open: (url) => opened.push(url)
};
inline(
	[
		[
			'[a](https://x.fr/yes) [b](https://x.fr/no) [c](http://x.fr/yes)',
			'link<https://x.fr/yes>("a")," b c"'
		]
	],
	policy
);
// Only an absolute https: address reaches the caller's predicate
assert.deepEqual(asked, ['https://x.fr/yes', 'https://x.fr/no']);
for (const options of [
	undefined,
	null,
	{},
	{ allow: () => true },
	{ open() {} },
	{ allow: true, open() {} },
	{ allow: () => true, open: 'open' }
]) {
	const root = new Element('div');
	renderMarkdownInto(root, '[a](https://x.fr/yes)', options);
	assert.deepEqual(root.children[0].children, [], 'a link without both callbacks is text');
	assert.equal(root.children[0].childNodes[0].data, 'a');
}

const root = new Element('div');
renderMarkdownInto(root, '[a](https://x.fr/yes)', policy);
const anchor = root.children[0].children[0];
assert.deepEqual(Object.fromEntries(anchor.attributes), {
	'data-url': 'https://x.fr/yes',
	title: 'https://x.fr/yes',
	role: 'link',
	tabindex: '0'
});

/**
 * Dispatches an event on the anchor and returns what it did.
 * @param {string} type
 * @param {object|undefined} event Its fields.
 * @param {boolean} [cancelable] Whether the event has preventDefault().
 * @returns {{prevented: number, opened: string[]}}
 */
function activate(type, event, cancelable = true) {
	let prevented = 0;
	opened.length = 0;
	if (event && cancelable) event.preventDefault = () => prevented++;
	anchor.dispatch(type, event);
	return { prevented, opened: [...opened] };
}

const URLS = ['https://x.fr/yes'];
assert.deepEqual(activate('click', {}), { prevented: 1, opened: URLS });
assert.deepEqual(activate('click', {}, false), { prevented: 0, opened: URLS });
assert.deepEqual(activate('click', undefined), { prevented: 0, opened: URLS });
assert.deepEqual(activate('keydown', { key: 'Enter' }), { prevented: 1, opened: URLS });
assert.deepEqual(activate('keydown', { key: 'Enter' }, false), { prevented: 0, opened: URLS });
assert.deepEqual(activate('keydown', { key: ' ' }), { prevented: 0, opened: [] });
assert.deepEqual(activate('keydown', undefined), { prevented: 0, opened: [] });

console.log('[OK] markdown inline rendering contract');
