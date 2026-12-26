// tools/test/svelte-site/server/site-server-small.test.mjs

/**
 * ==============================================================================
 * MODULE: Small Server Readers Behavior
 * DESCRIPTION:
 * The Markdown table renderer, the load function of a Lab tool, the analyzer
 * the pages count with and the app's languages.
 * ==============================================================================
 */

import repoPaths from '../../../lib/repo-paths.cjs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';

const cell = (text) => ({ text, tokens: [text] });
const row = (...texts) => texts.map(cell);
const parser = { parser: { parseInline: (tokens) => `«${tokens.join('')}»` } };

test('a table scrolls, names its rows and sets its figures apart', async () => {
	const { tableRenderer } = await loadServerModule('markdown-table.server.js');
	const table = tableRenderer((count) => `Table ${count}`);
	const token = {
		header: row('N', 'A', 'B'),
		rows: [row('1', '-2 %', '3'), row('2', '—', 'three')]
	};
	assert.equal(
		table.call(parser, token),
		'<div class="scroll" role="region" tabindex="0" aria-label="Table 1"><table><thead><tr>' +
			'<th scope="col">«N»</th><th class="amount" scope="col">«A»</th><th scope="col">«B»</th>' +
			'</tr></thead><tbody>' +
			'<tr><th scope="row">«1»</th><td class="amount">«-2 %»</td><td>«3»</td></tr>' +
			'<tr><th scope="row">«2»</th><td class="amount">«—»</td><td>«three»</td></tr>' +
			'</tbody></table></div>\n'
	);
	assert.match(table.call(parser, token), /aria-label="Table 2"/);
});

test('what counts as a figure', async () => {
	const { tableRenderer } = await loadServerModule('markdown-table.server.js');
	const amount = (text) =>
		tableRenderer(() => 'x')
			.call(parser, { header: row('N', 'A'), rows: [row('n', text)] })
			.includes('class="amount"');
	for (const text of [
		'1',
		'+1',
		'−2',
		'~3',
		'≈4',
		'12.5',
		'1 000',
		'1,5 %',
		'7ms',
		'2 Go',
		'–',
		'-'
	])
		assert.equal(amount(text), true, text);
	for (const text of ['', 'a1', '1 a b', '12 octets', '1%x', 'x —', '— x', '--', '+', '1 (2)'])
		assert.equal(amount(text), false, text);
});

test('a Lab tool loads its head in the language of its address', async () => {
	const { labPage } = await loadServerModule('lab.server.js', {
		'../i18n/index.js': { translator: (lang) => ({ t: (key) => `${lang}:${key}` }) },
		'../navigation.js': { ROUTES: { labTry: '/lab/try' } },
		'./head.server.js': { pageHead: (page) => page }
	});
	assert.deepEqual(labPage('labTry')({ params: { lang: 'fr' } }), {
		head: {
			language: 'fr',
			path: '/lab/try',
			title: 'fr:lab.pages.labTry.title',
			description: 'fr:lab.pages.labTry.description'
		}
	});
});

test('the analyzer is loaded once with the two texts the pages count', async () => {
	const { analyzer } = await loadServerModule('analyzer.server.js', {
		'node:module': {
			createRequire: (from) => (name) => ({
				loadAnalyzer: (texts) => ({ from, name, texts })
			})
		},
		'./driver-files.server.js': { repoPaths: { abs: (...parts) => parts.join('/') } }
	});
	assert.deepEqual(analyzer, {
		from: 'tools.lib/package.json',
		name: './site/site-analyzer-data.cjs',
		texts: ['fr_wikipedia_1m', 'en_wikipedia_1m']
	});
});

test('the languages of the app, each under its own name, in the app’s order', async () => {
	const files = {
		[`${repoPaths.APP_ID}.shared/core/i18n/data/locale_names.json`]: {
			locales: { de: { name: 'Deutsch' }, fr: { name: 'Français' } }
		},
		[`${repoPaths.APP_ID}.shared/core/i18n/data/locale_order.json`]: { order: ['fr', 'de'] }
	};
	const { appLanguages } = await loadServerModule('languages.server.js', {
		'./driver-files.server.js': {
			repoPaths: { abs: (...parts) => parts.join('/') },
			readJson: (path) => files[path]
		}
	});
	assert.deepEqual(appLanguages(), [
		{ code: 'fr', name: 'Français' },
		{ code: 'de', name: 'Deutsch' }
	]);
});
