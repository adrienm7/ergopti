// tools/test/ui-pages/scripts/markdown-blocks.test.cjs

/**
 * ==============================================================================
 * MODULE: Markdown Block Rendering Contract
 * DESCRIPTION:
 * Pins the exact tree the shared renderer builds from block-level Markdown:
 * headings, breaks, quotes, code, folds, tables, paragraphs, lists, the
 * removed HTML comments and the heading levels of topLevel.
 *
 * FEATURES & RATIONALE:
 * 1. Whole outputs: each case states the complete tree, so a block that
 *    swallows, repeats or loses a line fails as much as a wrong element.
 * 2. Each block is paired with its nearest lookalike that stays a paragraph.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const {
	Element,
	OPEN_LINKS,
	outline,
	render,
	renderMarkdownInto
} = require('../support/markdown-outline.cjs');

/**
 * Asserts the outline of each source.
 * @param {Array<[string|string[], string]>} cases Source (or its lines) and outline.
 * @param {object} [options] Renderer options.
 */
function blocks(cases, options) {
	for (const [source, expected] of cases) {
		const text = Array.isArray(source) ? source.join('\n') : source;
		assert.equal(render(text, options), expected, JSON.stringify(text));
	}
}

/**
 * Asserts that each line is a paragraph holding it, trimmed.
 * @param {string[]} lines
 */
function paragraphs(lines) {
	blocks(lines.map((line) => [line, `p(${JSON.stringify(line.trim())})`]));
}

// ====================================
// ====================================
// ======= 1/ Headings & Breaks =======
// ====================================
// ====================================

for (let level = 1; level <= 6; level++) {
	blocks([[`${'#'.repeat(level)} a`, `h${level}.md-h${level}("a")`]]);
}
blocks([
	['   # a', 'h1.md-h1("a")'],
	['#   a *b*  ', 'h1.md-h1("a ",em("b"))'],
	['# a #', 'h1.md-h1("a")'],
	['## a   ###  ', 'h2.md-h2("a")'],
	['# a b#', 'h1.md-h1("a b#")'],
	['# a # b', 'h1.md-h1("a # b")'],
	['#', 'h1.md-h1()'],
	['##  ', 'h2.md-h2()'],
	['# a\nb\n## c', 'h1.md-h1("a"),p("b"),h2.md-h2("c")']
]);
paragraphs(['#a', '####### a', '    # a', 'a # b', 'x# a']);

for (const line of [
	'---',
	'***',
	'___',
	'-----',
	'- - -',
	'* * *',
	'-  -   -',
	'   ---',
	'---  '
]) {
	blocks([[`a\n\n${line}\nb`, 'p("a"),hr(),p("b")']]);
}
paragraphs(['--', '-*-', '--- a', '    ---', 'a ---', '-- *']);

// =========================
// =========================
// ======= 2/ Quotes =======
// =========================
// =========================

blocks([
	['> a', 'blockquote(p("a"))'],
	['>a', 'blockquote(p("a"))'],
	['   > a', 'blockquote(p("a"))'],
	['> a\n> b\nc', 'blockquote(p("a",br(),"b")),p("c")'],
	['> a\n>\n> - b', 'blockquote(p("a"),ul(li("b")))'],
	['> > a\n> b', 'blockquote(blockquote(p("a")),p("b"))'],
	// One space belongs to the marker, the next ones to the content
	['> ```\n>   a\n>b\n> ```', 'blockquote(pre(code("  a\\nb")))']
]);
paragraphs(['    > a', 'a > b']);
// U+2028 ends no Markdown line: what follows it is still shown
assert.match(render('> a\u2028end of the quote'), /end of the quote/);

// ==============================
// ==============================
// ======= 3/ Fenced Code =======
// ==============================
// ==============================

blocks([
	['```\na\n```\nb', 'pre(code("a")),p("b")'],
	['```js\n  a *b*\n\n# c\n```', 'pre(code("  a *b*\\n\\n# c"))'],
	['~~~\n```\n~~~\nb', 'pre(code("```")),p("b")'],
	['````\n```\n````\nb', 'pre(code("```")),p("b")'],
	['```\na\n`````\nb', 'pre(code("a")),p("b")'],
	['   ```\na\n  ```  \nb', 'pre(code("a")),p("b")'],
	['```\na ```\nb', 'pre(code("a ```\\nb"))'],
	['```\n```\nb', 'pre(code()),p("b")'],
	['```', 'pre(code())'],
	['~~~~ sh\n~~~\na', 'pre(code("~~~\\na"))'],
	['```\n<b>\\*\n```', 'pre(code("<b>\\\\*"))'],
	['```\n\ta\n```', 'pre(code("    a"))']
]);
blocks([
	['    ```\nb', 'p("```",br(),"b")'],
	['~~\nb', 'p("~~",br(),"b")'],
	['``\nb', 'p("``",br(),"b")'],
	['a ```\nb', 'p("a ```",br(),"b")']
]);

// ========================
// ========================
// ======= 4/ Folds =======
// ========================
// ========================

blocks([
	['<details>\n</details>', 'details()'],
	['<details>\na\n</details>\nb', 'details(p("a")),p("b")'],
	['   <details>  \na\n   </details>  \nb', 'details(p("a")),p("b")'],
	['<details open>\na\n</details>', 'details[open=](p("a"))'],
	['<details>\n<summary>S *t*</summary>\na\n</details>', 'details(summary("S ",em("t")),p("a"))'],
	['<details>\n\n  \n   <summary>S</summary>  \na\n</details>', 'details(summary("S"),p("a"))'],
	['<details>\n<summary></summary>\n</details>', 'details(summary())'],
	['<details>\na\n\n<summary>S</summary>\n</details>', 'details(p("a"),p("<summary>S</summary>"))'],
	// The fold ends on its own closing line, not on a nested or quoted one
	[
		'<details>\na\n<details open>\nb\n</details>\nc\n</details>\nd',
		'details(p("a"),details[open=](p("b")),p("c")),p("d")'
	],
	[
		'<details>\n```\n</details>\n```\na\n</details>\nb',
		'details(pre(code("</details>")),p("a")),p("b")'
	],
	[
		'<details>\n```\n</details>\n  ```\na\n</details>\nb',
		'details(pre(code("</details>")),p("a")),p("b")'
	],
	['<details>\n~~~\n<details>\n~~~\n</details>\nb', 'details(pre(code("<details>"))),p("b")'],
	['<details>\n```\na\n</details>', 'details(pre(code("a\\n</details>")))'],
	['<details>\na\n\nb', 'details(p("a"),p("b"))'],
	['<details>', 'details()'],
	['</details>\na\n</details>\n</details>\nb', 'p("a"),p("b")'],
	['- a\n\n  <details>\n  b\n  </details>', 'ul(li(p("a"),details(p("b"))))']
]);
paragraphs([
	'    <details>',
	'<details >',
	'<details open="">',
	'<details> a',
	'a <details>',
	'    </details>',
	'</details> a',
	'a </details>',
	'<summary>a</summary>'
]);
for (const line of [
	'    <summary>S</summary>',
	'a <summary>S</summary>',
	'<summary>S</summary> a'
]) {
	blocks([[`<details>\n${line}\n</details>`, `details(p(${JSON.stringify(line.trim())}))`]]);
}

/**
 * Asserts the summary each source renders as.
 * @param {Array<[string, string]>} cases Text between the summary tags, outline.
 */
function summaries(cases) {
	for (const [source, expected] of cases) {
		blocks([
			[`<details>\n<summary>${source}</summary>\n</details>`, `details(summary(${expected}))`]
		]);
	}
}
summaries([
	['<b>a</b>', 'strong("a")'],
	['<strong>a</strong>', 'strong("a")'],
	['x <b>a *b*</b> y', '"x ",strong("a ",em("b"))," y"'],
	['<b>a</b><b>b</b>', 'strong("a"),strong("b")'],
	['<b>a</b> *x* <strong>b</strong>', 'strong("a")," ",em("x")," ",strong("b")'],
	['<b></b>', 'strong()'],
	['<b>a</strong>', '"<b>a</strong>"'],
	['<i>a</i> `b`', '"<i>a</i> ",code("b")'],
	['x', '"x"'],
	[
		'[a](https://x.fr/) <b>[b](https://x.fr/)</b> [c](https://x.fr/)',
		'link<https://x.fr/>("a")," ",strong(link<https://x.fr/>("b"))," ",link<https://x.fr/>("c")'
	]
]);

for (const line of [
	'<a id="x"></a>',
	'<a name="x"></a>',
	'   <a id="A-z_09"></a>  ',
	'<a id=""></a>'
]) {
	blocks([[`a\n${line}\nb`, 'p("a"),p("b")']]);
}
paragraphs([
	'    <a id="x"></a>',
	'<a id="x">t</a>',
	'<a id="x"></a> t',
	't <a id="x"></a>',
	'<a id="x y"></a>',
	'<a href="x"></a>',
	'<a id="x" name="y"></a>'
]);

// =========================
// =========================
// ======= 5/ Tables =======
// =========================
// =========================

const HEAD = 'thead(tr(th("a"),th("b")))';
for (const separator of [
	'|-|-|',
	'-|-',
	'| --- | --- |',
	'|:-|-:|',
	'  | :---: | :-: |  ',
	'---|---|',
	'|---|---',
	'|  ---  |  -  |'
]) {
	blocks([
		[`|a|b|\n${separator}\n|c|d|`, `table(${HEAD},tbody(tr(td("c"),td("d"))))`],
		[`a|b\n${separator}`, `table(${HEAD},tbody())`]
	]);
}
blocks([
	[
		' | a |  b | \n|-|-|\nc|*d*\n|e|f|\nend\n\ng|h',
		`table(${HEAD},tbody(tr(td("c"),td(em("d"))),tr(td("e"),td("f")))),p("end"),p("g|h")`
	],
	['|a|b|\n|-|-|\n|c|d|\n\n|e|f|', `table(${HEAD},tbody(tr(td("c"),td("d")))),p("|e|f|")`],
	[
		'|x\\|y|b\\c|\n|-|-|\n|\\||[l](https://x.fr/)|',
		'table(thead(tr(th("x|y"),th("b\\\\c"))),tbody(tr(td("|"),td(link<https://x.fr/>("l")))))'
	],
	['|[l](https://x.fr/)||\n|-|-|', 'table(thead(tr(th(link<https://x.fr/>("l")),th())),tbody())'],
	['|a|\n|-|', 'table(thead(tr(th("a"))),tbody())'],
	['a\n---', 'p("a"),hr()']
]);
for (const separator of ['|a|', '|:|', '||', '|- -|-|', '|-|-|x', 'x|-|-|', '|-::|-|', '|::-|-|']) {
	blocks([[`|a|b|\n${separator}`, `p("|a|b|",br(),${JSON.stringify(separator)})`]]);
}
paragraphs(['|a|b|']);

// =============================
// =============================
// ======= 6/ Paragraphs =======
// =============================
// =============================

blocks([
	['  a  \n  b  \nc', 'p("a",br(),"b",br(),"c")'],
	['a\n\nb\n  \n\nc', 'p("a"),p("b"),p("c")'],
	['\n\n a', 'p("a")'],
	['', ''],
	[' \n ', ''],
	['a\n[b](https://x.fr/)', 'p("a",br(),link<https://x.fr/>("b"))'],
	// Every other block ends a paragraph without a blank line
	['a\n```\nb\n```', 'p("a"),pre(code("b"))'],
	['a\n# b', 'p("a"),h1.md-h1("b")'],
	['a\n***', 'p("a"),hr()'],
	['a\n> b', 'p("a"),blockquote(p("b"))'],
	['a\n- b', 'p("a"),ul(li("b"))'],
	['a\n<details>\nb\n</details>', 'p("a"),details(p("b"))'],
	['a\n</details>\nb', 'p("a"),p("b")'],
	['a\n<summary>b</summary>', 'p("a",br(),"<summary>b</summary>")']
]);

// ========================
// ========================
// ======= 7/ Lists =======
// ========================
// ========================

for (const mark of ['-', '*', '+']) blocks([[`${mark} a\n${mark} b`, 'ul(li("a"),li("b"))']]);
blocks([
	['1. a\n2. b', 'ol(li("a"),li("b"))'],
	['1) a', 'ol(li("a"))'],
	['3. a\n9. b', 'ol[start=3](li("a"),li("b"))'],
	['0. a', 'ol[start=0](li("a"))'],
	['123456789. a', 'ol[start=123456789](li("a"))'],
	['-', 'ul(li())'],
	['-\n- a', 'ul(li(),li("a"))'],
	['- a\nb  \n  c', 'ul(li("a",br(),"b",br(),"c"))'],
	['- a\n# b', 'ul(li("a")),h1.md-h1("b")'],
	['- a\n1. b', 'ul(li("a")),ol(li("b"))'],
	['1. a\n- b', 'ol(li("a")),ul(li("b"))'],
	['- [a](https://x.fr/)', 'ul(li(link<https://x.fr/>("a")))']
]);
paragraphs(['-a', '1.a', '1234567890. a', '1: a', 'a - b', 'a. b', '=- a']);

// Nested content, by the indentation of the item's text
blocks([
	['- a\n  - b\n  - c\n- d', 'ul(li("a",ul(li("b"),li("c"))),li("d"))'],
	['- a\n  1. b\n- c', 'ul(li("a",ol(li("b"))),li("c"))'],
	['1. a\n   - b\n2. c', 'ol(li("a",ul(li("b"))),li("c"))'],
	['- a\n  - b\n    - c\n      d', 'ul(li("a",ul(li("b",ul(li("c",br(),"d"))))))'],
	['  - a\n  - b', 'ul(li("a"),li("b"))'],
	// The code keeps only the indentation beyond the item's own
	['- a\n  ```\n    b\n   c\n  d\n  ```', 'ul(li("a",pre(code("  b\\n c\\nd"))))'],
	['-   a\n    ```\n      b\n    ```', 'ul(li("a",pre(code("  b"))))'],
	['10. a\n    ```\n      b\n    ```', 'ol[start=10](li("a",pre(code("  b"))))'],
	['  - a\n    ```\n      b\n    ```', 'ul(li("a",pre(code("  b"))))'],
	['-\n  ```\n    b\n  ```', 'ul(li(pre(code("  b"))))'],
	['-  \n   ```\n     b\n   ```', 'ul(li(pre(code("  b"))))'],
	['- a\n  ```\n b\n  ```', 'ul(li("a",pre(code("b"))))']
]);

// A blank line keeps the list when a sibling or indented content follows
blocks([
	['- a\n\n- b', 'ul(li(p("a")),li(p("b")))'],
	['1. a\n\n2. b\n3. c', 'ol(li(p("a")),li(p("b")),li(p("c")))'],
	['- a\n\n  b\n- c', 'ul(li(p("a"),p("b")),li(p("c")))'],
	['- a\n\n  - b\n- c', 'ul(li(p("a"),ul(li("b"))),li(p("c")))'],
	['- a\n\nb', 'ul(li("a")),p("b")'],
	['- a\n\n# b', 'ul(li("a")),h1.md-h1("b")'],
	['- a\n\n1. b', 'ul(li("a")),ol(li("b"))'],
	['1. a\n\n- b', 'ol(li("a")),ul(li("b"))'],
	['- a\n', 'ul(li("a"))'],
	['- a\n\n   \nb', 'ul(li("a")),p("b")'],
	['- a\n\n', 'ul(li("a"))']
]);
// An item less indented than the list it follows does not loosen that list
const dedented = new Element('div');
renderMarkdownInto(dedented, '  - a\n\n- b', OPEN_LINKS);
assert.equal(outline(dedented.children[0].children[0]), '"a"');

const EMPTY_BOX = 'li.task-list-item("\u2610 ';
const TICKED_BOX = 'li.task-list-item("\u2611 ';
blocks([
	['- [ ] a', `ul(${EMPTY_BOX}a"))`],
	['- [x] a\n- [X] b\n- c', `ul(${TICKED_BOX}a"),${TICKED_BOX}b"),li("c"))`],
	['1. [x] *a*', `ol(${TICKED_BOX}",em("a")))`],
	['- [x]     # a', `ul(${TICKED_BOX}",h1.md-h1("a")))`],
	['- [ ] a\n\n- b', `ul(${EMPTY_BOX}",p("a")),li(p("b")))`],
	['- [y] a', 'ul(li("[y] a"))'],
	['- [x]a', 'ul(li("[x]a"))'],
	['- []  a', 'ul(li("[]  a"))'],
	['- a [x] b', 'ul(li("a [x] b"))']
]);

// ================================
// ================================
// ======= 8/ HTML Comments =======
// ================================
// ================================

blocks([
	['a<!-- x -->b', 'p("ab")'],
	['<!--x-->a<!--y-->', 'p("a")'],
	['a<!---->b', 'p("ab")'],
	['a <!--\nx\n\ny--> b', 'p("a  b")'],
	['a-->b<!--c-->d', 'p("a-->bd")'],
	['a<!-- b', 'p("a<!-- b")'],
	['a<!--x-->b<!-- c', 'p("ab<!-- c")'],
	['a -- b --> c', 'p("a -- b --> c")'],
	['<!<!--x-->--y-->', 'p("<!--y-->")']
]);

// =============================
// =============================
// ======= 9/ Public API =======
// =============================
// =============================

for (const container of [undefined, null]) {
	assert.throws(
		() => renderMarkdownInto(container, 'a', {}),
		(error) => error.message === 'renderMarkdownInto requires a container element'
	);
}
for (const source of [undefined, null, 5, ['a'], {}]) assert.equal(render(source), '');
blocks([
	['a\r\nb\rc\nd', 'p("a",br(),"b",br(),"c",br(),"d")'],
	['a\r\n\r\nb\r\rc', 'p("a"),p("b"),p("c")'],
	['a\tb\tc', 'p("a    b    c")']
]);

// A second rendering replaces the first one
const reused = new Element('div');
renderMarkdownInto(reused, 'a', {});
renderMarkdownInto(reused, 'b', {});
assert.equal(outline(reused), 'p("b")');

for (const topLevel of [0, 7, -1, 1.5, NaN, null, 'x', Infinity]) {
	const untouched = new Element('div');
	untouched.appendChild(new Element('hr'));
	assert.throws(
		() => renderMarkdownInto(untouched, '# a', { topLevel }),
		(error) => error.message === 'renderMarkdownInto topLevel must be an integer from 1 to 6',
		`topLevel ${topLevel}`
	);
	assert.equal(outline(untouched), 'hr()', 'a refused rendering leaves the page as it was');
}

/**
 * Asserts an outline for a given topLevel, on both kinds of container.
 * @param {number|undefined} topLevel
 * @param {Array<[string, string]>} cases Source and outline.
 */
function leveled(topLevel, cases) {
	blocks(cases, { ...OPEN_LINKS, topLevel });
}
leveled(undefined, [['### a', 'h3.md-h3("a")']]);
leveled(1, [
	['### a', 'h1.md-h3("a")'],
	['a', 'p("a")'],
	['', '']
]);
leveled(2, [
	['### a\n##### b\n### c', 'h2.md-h3("a"),h3.md-h5("b"),h2.md-h3("c")'],
	['##### a\n### b\n#### c', 'h4.md-h5("a"),h2.md-h3("b"),h3.md-h4("c")'],
	['## a\n## b\n### c', 'h2.md-h2("a"),h2.md-h2("b"),h3.md-h3("c")'],
	['# a\n###### b', 'h2.md-h1("a"),h3.md-h6("b")'],
	// Headings inside other blocks count, and what surrounds them is kept
	[
		'text\n\n> - #### a\n\n<details>\n## b\n</details>',
		'p("text"),blockquote(ul(li(h3.md-h4("a")))),details(h2.md-h2("b"))'
	],
	['# [a](https://x.fr/)', 'h2.md-h1(link<https://x.fr/>("a"))']
]);
leveled(6, [['# a\n## b\n### c', 'h6.md-h1("a"),h6.md-h2("b"),h6.md-h3("c")']]);
leveled(5, [['# a\n## b\n### c', 'h5.md-h1("a"),h6.md-h2("b"),h6.md-h3("c")']]);

// An engine without `children` lists the text nodes too
const plain = new Element('div');
Object.defineProperty(plain, 'children', { value: undefined });
renderMarkdownInto(plain, 'a\n### b', { topLevel: 1 });
assert.equal(outline(plain), 'p("a"),h1.md-h3("b")');
plain.replaceChildren = function () {
	this.childNodes = [{ nodeType: 3, data: 'kept ' }];
};
renderMarkdownInto(plain, '### b', { topLevel: 1 });
assert.equal(outline(plain), '"kept ",h1.md-h3("b")');

console.log('[OK] markdown block rendering contract');
