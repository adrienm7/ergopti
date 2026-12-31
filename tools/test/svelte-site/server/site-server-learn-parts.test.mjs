// tools/test/svelte-site/server/site-server-learn-parts.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Drawings, Figures and Written-Alone Pages
 * DESCRIPTION:
 * Runs lib/server/learn.server.js over pages written here: what it hands to the
 * figures and demos, the decimals it prints, a page no English one backs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { globOf, loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const FILES = `${up(2)}content/learn/*/*/*.md`;
const page = (front, body) => `---\n${front}\n---\n${body}`;
const file = (path, raw) => [`${up(2)}content/learn/${path}`, { raw }];
const calls = [];

const load = (files) =>
	loadServerModule(
		'learn.server.js',
		{
			'$app/paths': { resolve: (path) => `[${path}]` },
			[`${up(2)}content/learn/pages.json`]: { default: {} },
			[`${up(2)}content/learn/statuses.json`]: {
				default: { en: { beta: 'beta' }, fr: { beta: 'bêta' } }
			},
			'../i18n/index.js': {
				translator: (language) => ({
					t: (key) => `${language}:${key}`,
					number: (value, options) => `${value}${options ? JSON.stringify(options) : ''}`
				})
			},
			'../i18n/languages.js': {
				DEFAULT_LANGUAGE: 'en',
				inLanguage: (language, route) => ({ path: route })
			},
			'./learn-figures.server.js': {
				learnFigure: (line, id, words) => {
					calls.push(['figure', line, id, words.language, typeof words.t, typeof words.number]);
					return `[figure ${id}]`;
				}
			},
			'./learn-demos.server.js': {
				learnDemo: (demo, slug, words) => {
					calls.push(['demo', demo, slug, words.id, words.language, typeof words.t]);
					return `[demo ${demo}]`;
				}
			},
			'./learn-files.server.js': {
				learnFile: (name) => `<figure><pre>${name} {{data:two}} ::demo</pre></figure>\n`
			},
			'./data.server.js': {
				dataDigits: (key) => (key === 'two' ? 2 : undefined),
				dataValue: () => 3,
				isPercentage: () => false,
				requiredValue: (key) => (key.includes('.stable.') ? '' : 'beta')
			}
		},
		globOf({ [FILES]: Object.fromEntries(files) })
	);

test('each figure and demo line is drawn once, with a name of its own', async () => {
	const body = [
		'::figure{a}',
		'',
		'Text ::figure{bc} kept',
		'',
		'::figure{de} kept too',
		'',
		'Also ::figure{hi}',
		'',
		'::demo{name="x"}',
		'',
		'::figure{fg}'
	].join('\n');
	const { readPage } = await load([file('en/articles/a.md', page('title: A\nsources: []', body))]);
	calls.length = 0;
	const { html } = readPage('en', 'articles', 'a');
	assert.deepEqual(calls, [
		['figure', '::figure{a}', 'learn-figure-1', 'en', 'function', 'function'],
		['figure', '::figure{fg}', 'learn-figure-2', 'en', 'function', 'function'],
		['demo', 'x', 'a', 'learn-figure-3', 'en', 'function']
	]);
	assert.match(html, /Text ::figure\{bc\} kept/);
	assert.match(html, /::figure\{de\} kept too/);
	assert.match(html, /Also ::figure\{hi\}/);
});

test('a file line shows the file as it is, and only alone on its line', async () => {
	const body = '::file{name="x"}\n\nText ::file{name="y"} kept\n';
	const { readPage } = await load([file('en/articles/a.md', page('title: A\nsources: []', body))]);
	const { html } = readPage('en', 'articles', 'a');
	assert.ok(html.startsWith('<figure><pre>x {{data:two}} ::demo</pre></figure>'), html);
	assert.match(html, /Text ::file\{name=.*\} kept/);
});

test('a page’s own demo stands at its end unless its text places it', async () => {
	const { readPage } = await load([
		file('en/glossary/end.md', page('term: End\ndemo: d\nsources: []', 'Words.\n')),
		file(
			'en/glossary/placed.md',
			page('term: Placed\ndemo: d\nsources: []', '::demo{name="d"}\n\nAfter.')
		),
		file('en/glossary/none.md', page('term: None\nsources: []', 'Words.'))
	]);
	assert.equal(readPage('en', 'glossary', 'end').html, '<p>Words.</p>\n<p>[demo d]</p>\n');
	const placed = readPage('en', 'glossary', 'placed').html;
	assert.equal(placed.split('[demo d]').length, 2);
	assert.doesNotMatch(readPage('en', 'glossary', 'none').html, /demo/);
});

test('a measure is printed with the decimals of its key', async () => {
	const { readPage } = await load([
		file('en/articles/a.md', page('title: A\nsources: []', '{{data:two}} and {{data:any}}'))
	]);
	assert.match(
		readPage('en', 'articles', 'a').html,
		/3\{&quot;minimumFractionDigits&quot;:2,&quot;maximumFractionDigits&quot;:2\} and 3</
	);
});

test('a page written for French needs no English one and keeps its own facts', async () => {
	const { readPage, card } = await load([
		file(
			'fr/layouts/seul.md',
			page('translates: none\nsources: []\nlayout: "Seul : ici"\nmeasured: none', 'x')
		),
		file('en/layouts/l.md', page('layout: L\nmeasured: ergol\nsources: []', '[see](layout:l)'))
	]);
	const alone = readPage('fr', 'layouts', 'seul');
	assert.equal(alone.title, 'Seul\u00a0: ici');
	assert.equal(alone.measured, undefined);
	assert.equal(card('fr', 'layouts', 'seul').href, '/learn/layouts/seul');
	const english = readPage('en', 'layouts', 'l');
	assert.equal(english.measured, 'ergol');
	assert.equal(english.href, '/learn/layouts/l');
	assert.match(english.html, /<a href="\[\/learn\/layouts\/l\]">see<\/a>/);
});

test('a release stage follows its system in brackets, and leaves no blank once stable', async () => {
	const body =
		'On a desk \n\t{{data:platforms.a.badge}}, on Windows {{data:platforms.stable.badge}}.';
	const { readPage } = await load([
		file('en/articles/a.md', page('title: A\nsources: []', body)),
		file('fr/articles/a.md', page('title: A\nsources: []', body))
	]);
	assert.equal(readPage('en', 'articles', 'a').html, '<p>On a desk (beta), on Windows.</p>\n');
	assert.match(readPage('fr', 'articles', 'a').html, /On a desk \(bêta\), on Windows\./);
});

test('a reworded heading keeps the address it was published at', async () => {
	const body = [
		'## New words {#old-address}',
		'## Plain {#not-kept} end',
		'### Deeper {#deep-1}',
		'Two lines\nof title {#lower}\n---'
	].join('\n\n');
	const { readPage } = await load([file('en/articles/a.md', page('title: A\nsources: []', body))]);
	const { html, contents } = readPage('en', 'articles', 'a');
	assert.match(html, /<h2 id="old-address">New words<\/h2>/);
	assert.match(html, /<h3 id="deep-1">Deeper<\/h3>/);
	assert.match(html, /\{#not-kept\} end<\/h2>/);
	assert.deepEqual(
		contents.map(({ id, text }) => [id, text]),
		[
			['old-address', 'New words'],
			['plain-not-kept-end', 'Plain {#not-kept} end'],
			['two-lines-of-title-lower', 'Two lines\nof title {#lower}']
		]
	);
});
