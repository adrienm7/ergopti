// tools/test/mutation/changelog-atom-feed.test.js

/**
 * ==============================================================================
 * MODULE: Release Atom Feed Reader Mutation Suite
 * DESCRIPTION:
 * Pins the feed reader (_shared/ui/changelog/atom_feed.js): each tag, entity,
 * attribute form and entry rule, as the exact Markdown and records it returns.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import test from 'node:test';
import vm from 'node:vm';

import paths from '../../lib/paths.cjs';

const FILE = path.resolve(
	import.meta.dirname,
	'../../..',
	paths.sharedRel('ui/changelog/atom_feed.js')
);
// A host no source line spells: the reader must take it from the identifiers
const HOST = 'forge.example';
const context = vm.createContext({
	process,
	window: {},
	ERGOPTI_IDENTIFIERS: { hosts: { github: HOST } }
});
new vm.Script(fs.readFileSync(FILE, 'utf8'), { filename: FILE }).runInContext(context);
const page = context.window;
const md = (html) => page.releaseNotesHtmlToMarkdown(html);

/**
 * Asserts each HTML fragment converts to its Markdown.
 * @param {Array<[string, string]>} cases
 */
function converts(cases) {
	for (const [html, expected] of cases) assert.equal(md(html), expected, JSON.stringify(html));
}

test('anything that is not an HTML string converts to nothing', () => {
	for (const value of [undefined, null, 5, {}, '']) assert.equal(md(value), '');
});

test('every Markdown special is escaped and nothing else', () => {
	const specials = '\\`*_{}[]()#+-.!|~';
	converts([
		[specials, [...specials].map((c) => `\\${c}`).join('')],
		['&lt;x&gt;', '\\<x\\>'],
		['a:,;=?/$^@%\'"', 'a:,;=?/$^@%\'"']
	]);
});

test('character references are decoded once, unknown ones stay', () => {
	converts([
		['&amp;|&quot;|&apos;', '&\\|"\\|\''],
		['a&nbsp;b', 'a b'],
		['&lt;&gt;', '\\<\\>'],
		['&#65;&#x41;&#X41;', 'AAA'],
		['&#0000065;&#x000041;', 'AA'],
		['&#x1F600;', '\u{1F600}'],
		['&#1;', '\u0001'],
		['&#x10FFFF;', '\u{10FFFF}'],
		['&#xD7FF;&#xE000;', '\uD7FF\uE000'],
		['&#0;', '\uFFFD'],
		['&#x110000;', '\uFFFD'],
		['&#xD800;', '\uFFFD'],
		['&#xDFFF;', '\uFFFD'],
		['&#00000065;', '&\\#00000065;'],
		['&#x0000041;', '&\\#x0000041;'],
		['&bogus;', '&bogus;'],
		['&valueOf;', '&valueOf;'],
		['&a;', '&a;'],
		['&amp;amp;', '&amp;']
	]);
});

test('comments, declarations and processing instructions vanish', () => {
	converts([
		['a<!-- <p>x</p> -->b<!--\n2 -->c', 'abc'],
		['a<![CDATA[x>y]]>b<![CDATA[z>]]>c', 'abc'],
		['a<![CDATA[x > y]]>b', 'ab'],
		['a<!DOCTYPE html>b', 'ab'],
		['a<?pi x > y ?>b<?q?>c', 'abc'],
		['a<1>b', 'a\\<1\\>b']
	]);
});

test('the text of scripts, styles, templates and noscript never shows', () => {
	for (const tag of ['script', 'style', 'template', 'noscript', 'SCRIPT']) {
		converts([[`a<${tag}>x<b>y</b></p></${tag}>z`, 'az']]);
		converts([[`a<${tag}/>z`, 'az']]);
		converts([[`a<${tag} / >z`, 'az']]);
	}
	converts([
		['<script src="/a">x</script>y', 'y'],
		['<script>x</b>y</script>z', 'z'],
		['<script><style></script>after', 'after'],
		['<script><ul><li></script>after', 'after']
	]);
});

test('void and self-closed elements hold nothing', () => {
	const after = {
		wbr: 'a\n\nb',
		meta: 'a\n\nb',
		link: 'a\n\nb',
		source: 'a\n\nb',
		br: 'a\n\nb',
		hr: 'a\n\n---\n\nb',
		img: 'a\n\nb',
		input: 'a[ ]\n\nb'
	};
	for (const [tag, expected] of Object.entries(after)) converts([[`a<${tag}><p>b</p>`, expected]]);
	converts([
		['x<img alt="y">z', 'xyz'],
		['a<span/><p>b</p>', 'a\n\nb'],
		['a<span / ><p>b</p>', 'a\n\nb'],
		['<a href="https://h/y">l</a>', '[l](https://h/y)']
	]);
});

test('block elements separate their text from what surrounds it', () => {
	const containers = [
		'address',
		'article',
		'aside',
		'div',
		'dl',
		'figure',
		'footer',
		'header',
		'main',
		'nav',
		'section',
		'tbody',
		'td',
		'tfoot',
		'th',
		'thead',
		'tr',
		'li',
		'p',
		'summary',
		'dt',
		'dd'
	];
	for (const tag of containers) converts([[`x<${tag}>y</${tag}>z`, 'x\n\ny\n\nz']]);
	for (let level = 1; level <= 6; level++) {
		converts([[`x<H${level}>y</h${level}>z`, `x\n\n${'#'.repeat(level)} y\n\nz`]]);
		converts([[`x<h${level}> </h${level}>z`, 'x\n\nz']]);
	}
	converts([
		['x<blockquote>y</blockquote>z', 'x\n\n> y\n\nz'],
		['x<pre>y</pre>z', 'x\n\n```\ny\n```\n\nz'],
		['x<hr>z', 'x\n\n---\n\nz'],
		['x<ul>y</ul>z', 'x\n\nz'],
		['x<ol>y</ol>z', 'x\n\nz'],
		['x<table>y</table>z', 'x\n\nz'],
		['x<details></details>z', 'x\n\n<details>\n\n</details>\n\nz'],
		['x<p></p>z', 'x\n\nz'],
		['x<div></div>z', 'x\n\nz'],
		['x<span>y</span>z', 'xyz']
	]);
});

test('a heading stays on one line', () => {
	converts([['<h2>a<br>b</h2>', '## a b']]);
});

test('definition and summary text stays one run', () => {
	for (const tag of ['dt', 'dd', 'summary']) {
		converts([[`<${tag}><div>a</div><div>b</div></${tag}>`, 'ab']]);
	}
});

test('a block start closes an open paragraph, an inline one does not', () => {
	converts([
		['<p>a<div>b</div>c', 'a\n\nb\n\nc'],
		['<p>a<ul><li>b</ul>', 'a\n\n- b'],
		['<p>a<em>b</em></p>', 'a*b*']
	]);
});

test('end tags close the nearest open element and strays are ignored', () => {
	converts([
		['<em>a<em>b</em>c</em>d', '*a*b*c*d'],
		['<em>a</strong>b</em>c', '*ab*c'],
		['a</p>b', 'ab'],
		['<em>a</ EM >b', '*a*b'],
		['<x-y1><em>a</x-y1 >b', '*a*b']
	]);
});

test('a list item closes the previous one, not an outer list', () => {
	converts([
		['<ul><li>a<li>b</ul>', '- a\n- b'],
		['<ul><li><em>a<li>b</ul>', '- *a*\n- b'],
		['<ul><li>a<ul><li>b</li></ul></li></ul>', '- a\n  - b'],
		['<ul><li>a<ol><li>b</ol></ul>', '- a\n  1. b']
	]);
});

test('attributes are read in every form, and may hold a closing bracket', () => {
	converts([
		['<img alt="a>b">', 'a\\>b'],
		["<img alt='a>b'>", 'a\\>b'],
		['<img alt=word src=x>', 'word'],
		['<img ALT  =  "v">', 'v'],
		['<img data-alt="no" title="alt=no" alt="yes">', 'yes'],
		['<img alt="&amp;">', '&'],
		['a<img alt>b', 'ab'],
		['a<img>b', 'ab']
	]);
});

test('emphasis, deletion and code use their Markdown delimiters', () => {
	for (const [tag, mark] of [
		['strong', '**'],
		['b', '**'],
		['em', '*'],
		['i', '*'],
		['del', '~~'],
		['s', '~~'],
		['strike', '~~']
	]) {
		converts([[`<${tag}>t</${tag}>`, `${mark}t${mark}`]]);
	}
	for (const tag of ['code', 'kbd', 'samp']) converts([[`<${tag}>a*b</${tag}>`, '`a*b`']]);
});

test('emphasis keeps outer spaces outside its delimiters', () => {
	converts([
		['a<b> x </b>y', 'a **x** y'],
		['a<b>x y</b>b', 'a**x y**b'],
		['a<b> x</b>y', 'a **x**y'],
		['a<b>x </b>y', 'a**x** y'],
		['a<b> </b>b', 'a b'],
		['a<b></b>b', 'ab']
	]);
});

test('a code fence outgrows the backticks inside', () => {
	converts([
		['<code>a`b</code>', '``a`b``'],
		['<code>a``b`c</code>', '```a``b`c```'],
		['<code>`a</code>', '`` `a ``'],
		['<code>a`</code>', '`` a` ``'],
		['<code>a\n\n  b</code>', '`a b`'],
		['<code>a<br>b<span>c</span></code>', '`a bc`']
	]);
});

test('line breaks and runs of spaces', () => {
	converts([
		['a <br><br> b', 'a\nb'],
		['a \n\t b', 'a b'],
		['a <span> </span> b', 'a b']
	]);
});

test('task boxes show whether they are ticked', () => {
	converts([
		['<input type="checkbox" CHECKED> done', '[x] done'],
		['<input type="checkbox"> todo', '[ ] todo'],
		['<input class="unchecked checkedx"> todo', '[ ] todo']
	]);
});

test('only web links and in-page fragments keep their destination', () => {
	converts([
		['<a href="http://h">l</a>', '[l](http://h)'],
		['<a href="  HTTPS://h  "> l </a>', '[l](HTTPS://h)'],
		['<a href=" #down_loads-1 ">l</a>', '[l](#down_loads-1)'],
		['<a href="https://h/(a) <b>\\&#10;c">l</a>', '[l](https://h/%28a%29%20%3Cb%3E%5C%0Ac)'],
		['<a href="https://h/a_b"></a>', '[https://h/a\\_b](https://h/a_b)'],
		// Spaces beyond ASCII are escaped as the UTF-8 bytes they stand for
		['<a href="https://h/a&#x3000;b&#xA0;c">l</a>', '[l](https://h/a%E3%80%80b%C2%A0c)']
	]);
	for (const href of [
		'',
		'#',
		'#a b',
		'#a.b',
		'x#a',
		'/relative',
		'ftp://h',
		'javascript:go("http://h")',
		'xhttps://h'
	]) {
		converts([[`a<a href='${href}'> l </a>b`, 'alb']]);
	}
	converts([['<a name="x">l</a>', 'l']]);
});

test('lists: markers, numbering and indentation', () => {
	converts([
		['<ul>\n<li>a</li>\n<li>b</li>\n</ul>', '- a\n- b'],
		['<ol><li>a</li><li>b</li></ol>', '1. a\n2. b'],
		['<ol start="9"><li>a<br>b</li><li>c<br>d</li></ol>', '9. a\n   b\n10. c\n    d'],
		['<ol start="0"><li>a</ol>', '0. a'],
		['<ol start="-2"><li>a</ol>', '1. a'],
		['<ol start="x"><li>a</ol>', '1. a'],
		['<ul><li></li></ul>', '-'],
		['<ol><li></li></ol>', '1.'],
		['<ul><li><p>a</p><p>b</p></li></ul>', '- a\n  b'],
		['<ul><li><div><p>a</p><p>b</p></div></li></ul>', '- a\n  b'],
		['<ul><li><pre>a\n\nb</pre></li></ul>', '- ```\n  a\n\n  b\n  ```'],
		['<ul><span>z</span><li>a</li></ul>', '- a']
	]);
});

test('quotes prefix every line, blank ones without a space', () => {
	converts([['<blockquote><p>a</p><p>b<br>c</p></blockquote>', '> a\n>\n> b\n> c']]);
});

test('preformatted text is fenced literally', () => {
	converts([
		['<pre><code>a *b*\n  c\n</code></pre>', '```\na *b*\n  c\n```'],
		['<pre>a\nb</pre>', '```\na\nb\n```'],
		['<pre>a\n\n</pre>', '```\na\n\n```'],
		['<pre>a<br>b</pre>', '```\na\nb\n```'],
		['<pre>```</pre>', '````\n```\n````'],
		['<pre>````</pre>', '`````\n````\n`````']
	]);
});

test('tables become pipe tables padded to the widest row', () => {
	converts([
		[
			'<table>\n<thead>\n<tr>\n<th>a</th>\n<th>b</th>\n</tr>\n</thead>\n<tbody><tr><td>1</td></tr></tbody></table>',
			'| a | b |\n| --- | --- |\n| 1 |  |'
		],
		[
			'<table><tr><td>a</td></tr><tr><td>b</td><td>c</td></tr></table>',
			'| a |  |\n| --- | --- |\n| b | c |'
		],
		['<table><tr><span>z</span><td>x<br>y</td></tr></table>', '| x y |\n| --- |'],
		['<table><tr><td><code>a|b|</code></td></tr></table>', '| `a\\|b\\|` |\n| --- |'],
		['x<table></table>y', 'x\n\ny'],
		['x<table><tr></tr></table>y', 'x\n\ny']
	]);
});

test('a fold becomes the lines the renderer and the splitter read', () => {
	converts([
		[
			'<details class="c"><summary>a <b>b</b><br>c</summary><p>d</p><p>e</p></details>',
			'<details>\n<summary>a **b** c</summary>\n\nd\n\ne\n\n</details>'
		],
		[
			'<details open><summary>s</summary></details>',
			'<details open>\n<summary>s</summary>\n\n</details>'
		],
		['<details open="">x</details>', '<details open>\n\nx\n\n</details>'],
		['<details open/>', '<details open>\n\n</details>'],
		[
			'<details><summary>a</summary><summary>b</summary></details>',
			'<details>\n<summary>a</summary>\n\nb\n\n</details>'
		],
		['<details><p>a</p></details>', '<details>\n\na\n\n</details>']
	]);
});

const PREFIX = `https://${HOST}/o/r/releases/tag/`;
const entry = (inner) => `<entry>${inner}</entry>`;
const link = (tag) => `<link rel="alternate" href="${PREFIX}${tag}"/>`;
const parse = (...entries) =>
	JSON.parse(JSON.stringify(page.parseReleasesAtom(`<feed>${entries.join('')}</feed>`, 'o', 'r')));
const tags = (...entries) => parse(...entries).map((release) => release.tag_name);

test('a text that is not an Atom feed is refused', () => {
	for (const xml of [
		undefined,
		null,
		'',
		'<html></html>',
		'<feedx>',
		{ toString: () => '<feed>' }
	]) {
		assert.throws(
			() => page.parseReleasesAtom(xml, 'o', 'r'),
			/release feed is not an Atom document/
		);
	}
	assert.equal(page.parseReleasesAtom('<feed xmlns="x">', 'o', 'r').length, 0);
});

test('an entry becomes a release record', () => {
	const xml = `<feed xml:lang="en"><entry xml:lang="en">
		<updated>
			2026-01-02T03:04:05Z
		</updated>
		<link rel="alternate" type="text/html" href="${PREFIX}v1%2Bx"/>
		<content type="html">&lt;p&gt;a &amp;amp; b&lt;/p&gt;</content >
		<content>second</content>
	</entry ></feed>`;
	assert.deepEqual(JSON.parse(JSON.stringify(page.parseReleasesAtom(xml, 'o', 'r'))), [
		{
			tag_name: 'v1+x',
			body: 'a & b',
			html_url: `${PREFIX}v1%2Bx`,
			published_at: '2026-01-02T03:04:05Z'
		}
	]);
});

test('an entry without notes or date has both empty', () => {
	assert.deepEqual(parse(entry(`<contentx>no</contentx>${link('v1')}`)), [
		{ tag_name: 'v1', body: '', html_url: `${PREFIX}v1`, published_at: '' }
	]);
});

test('CDATA notes are taken as written, only when they are all of the element', () => {
	const body = (content) => parse(entry(`${link('v1')}<content>${content}</content>`))[0].body;
	assert.equal(body(' \n <![CDATA[<p>a &amp;amp; b</p>]]> \n '), 'a &amp; b');
	assert.equal(body('x<![CDATA[y]]>'), 'x');
	assert.equal(body('<![CDATA[y]]>x'), 'x');
});

test('only the content element itself is read as the notes', () => {
	const body = (inner) => parse(entry(`${link('v1')}${inner}`))[0].body;
	assert.equal(body('<title>new content</title><name>n</name><content>x</content>'), 'x');
	assert.equal(body('<content><![CDATA[a</contentx>b]]></content>'), 'ab');
});

test('the release link is the alternate one, of the expected repository', () => {
	assert.deepEqual(
		tags(
			entry(`<link rel="self" href="${PREFIX}self"/><link href="${PREFIX}v2"/>`),
			entry(`<link rel="alternate"/>${link('v3')}`),
			entry(`<linkx href="${PREFIX}no"/>`),
			entry('<title>none</title>'),
			entry(`<link href="${PREFIX.replace('/o/', '/p/')}v4"/>`),
			entry(`<link href="https://x/?u=${PREFIX}v5"/>`),
			`<entryx>${link('v6')}</entryx>`
		),
		['v2', 'v3']
	);
});

test('a tag that does not decode to a plain release name is dropped', () => {
	assert.deepEqual(
		tags(
			...['%E0%A4%A', '', 'a%2Fb', 'a%20b', '%21a', 'a%21', 'V1.0.0_rc+b-1'].map((tag) =>
				entry(link(tag))
			)
		),
		['V1.0.0_rc+b-1']
	);
});
