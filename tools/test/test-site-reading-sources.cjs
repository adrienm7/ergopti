// tools/test/test-site-reading-sources.cjs

/**
 * ==============================================================================
 * TEST MODULE: Reading Rules Of The Site, On Its Sources
 * DESCRIPTION:
 * The last judge of the site refuses a sentence of 30 words or more and justified titles.
 * It runs at the very end of a complete run, so on 2026-12-27 six such sentences and one
 * such title had stopped every run for days, without a word before the push. The two
 * rules are held here on the texts and the components, in a second.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const Texts = require('./lib/site-sentences.cjs');

const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');

// 1/ The finder: thirty words are too many, a cut or a value of the build is not counted
// as the page would not count it, and a list is read item by item.
const LONG = `Word ${'word '.repeat(28)}end.`;
const inJson = (text) => Texts.longSentences('a.json', JSON.stringify({ a: [{ b: text }] }));
const inMarkdown = (text) => Texts.longSentences('a.md', text);
assert.deepEqual(inJson(LONG).length, 1);
assert.match(inJson(LONG)[0], /^a\.0\.b: 30 words « Word word/);
assert.deepEqual(inJson(LONG.replace('word end', 'end')), [], 'twenty-nine');
assert.deepEqual(inJson(LONG.replace('word word word', 'word. Word word')), [], 'cut in two');
assert.deepEqual(inJson(LONG.replace('word word word', 'word. {name} word')), []);
assert.equal(inJson(LONG.replace('word word word', 'word. macOS word')).length, 1, 'no capital');
assert.deepEqual(Texts.longSentences('a.json', JSON.stringify({ $comment: LONG })), []);
assert.equal(inMarkdown(`# T\n\n**${LONG}**\n`).length, 1);
assert.deepEqual(inMarkdown(`- ${LONG.slice(0, 80)}\n- ${LONG.slice(80)}\n`), []);
assert.deepEqual(inMarkdown(`<!-- ${LONG} -->\n\n# ${LONG}\n`), []);

// 2/ The titles: a list item is justified unless base.css leaves its class out, and its
// title with it unless the component says how the title is set.
const base = read(repoPaths.rel('site', 'lib/design/base.css'));
const [left] = /:where\(\s*:not\([^)]*\)/.exec(base) ?? [];
assert.ok(left, 'base.css names what it does not justify');
const LEFT_OUT = new Set([...left.matchAll(/\.([\w-]+)/g)].map(([, name]) => name));
assert.ok(LEFT_OUT.has('card') && LEFT_OUT.has('features'));
// Every name a class says, whether it is a text or a list of the component.
const classesOf = (tag) => (/\bclass=(.*)/s.exec(tag)?.[1] ?? '').match(/[\w-]+/g) ?? [];

/** The titles of list items a component leaves justified. */
function justifiedTitles(source) {
	const [, style] = /<style[^>]*>([^]*)<\/style>/.exec(source) ?? ['', ''];
	const aligned = [...style.matchAll(/([^{}]*)\{[^{}]*\btext-align:/g)]
		.map(([, selectors]) => selectors)
		.join(',');
	return [...source.matchAll(/<li([^>]*)>\s*(?:\{[^}]*\}\s*)*<(h[1-6])/g)]
		.filter(({ index, 1: item, 2: title }) => {
			const before = source.slice(0, index);
			// base.css leaves out all that a figure holds.
			if (before.split('<figure').length > before.split('</figure').length) return false;
			const list = before.match(/<(?:ul|ol)[^>]*>/g)?.pop() ?? '';
			const names = [...classesOf(list), ...classesOf(item)];
			if (names.some((name) => LEFT_OUT.has(name))) return false;
			const own = names.map((name) => `\\.${name} (?:li|${title})\\b`);
			return !new RegExp([...own, `(?:^|,)\\s*${title}\\s*(?:,|$)`].join('|')).test(aligned);
		})
		.map(([, , title]) => title);
}
const page = (list, style = '') =>
	`<ul class="${list}"><li><h3>A</h3></li></ul><style>${style}</style>`;
assert.deepEqual(justifiedTitles(page('a')), ['h3']);
assert.deepEqual(justifiedTitles(page('a', '.a p { text-align: start; }')), ['h3']);
assert.deepEqual(justifiedTitles(page('a', '.b p, .a h3 { text-align: start; }')), []);
assert.deepEqual(justifiedTitles(page('a', '.a li { text-align: center; }')), []);
assert.deepEqual(justifiedTitles(page('a', 'h3 { text-align: start; }')), []);
assert.deepEqual(justifiedTitles(page('a card')), []);
assert.deepEqual(justifiedTitles(`<figure>${page('a')}</figure>`), []);

// 3/ The site.
const texts = Texts.siteTexts();
assert.ok(texts.length > 20, `${texts.length} files of texts`);
const long = texts.flatMap((file) =>
	Texts.longSentences(file, read(file)).map((found) => `${file} ${found}`)
);
assert.deepEqual(long, [], 'cut each sentence in two, or say it in fewer words');

const components = Texts.siteFiles([repoPaths.rel('site', '')], /\.svelte$/);
assert.ok(components.length > 100, `${components.length} components`);
const titles = components.flatMap((file) =>
	justifiedTitles(read(file)).map((title) => `${file} ${title}`)
);
assert.deepEqual(titles, [], 'give the title « text-align: start » in the style of its component');

console.log(`[OK] ${texts.length} files of texts and ${components.length} components read well.`);
