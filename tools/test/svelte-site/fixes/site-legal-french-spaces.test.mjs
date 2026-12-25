// tools/test/svelte-site/fixes/site-legal-french-spaces.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Legal French Spaces
 * DESCRIPTION:
 * No French legal page breaks a line before a double sign, in the sentences the
 * module writes and the facts it inserts as in the Markdown (legal-french-spaces).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { posix, resolve } from 'node:path';
import { test } from 'node:test';
import { ROOT, WEB, i18nDouble, loadSite, siteGlob } from '../support/site-routes-loader.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';

const CONTENT = resolve(ROOT, WEB, 'content');
const MODULE = 'lib/server/legal.server.js';
/** The content folder as the module's imports write it. */
const FROM_MODULE = posix.relative(posix.dirname(MODULE), 'content');
const NBSP = '\u00a0';
const read = (path) => readFileSync(resolve(CONTENT, path), 'utf8');

/** The legal module over the site's own pages and facts, with a contact address. */
async function legal() {
	const files = {};
	for (const language of ['en', 'fr'])
		for (const name of readdirSync(resolve(CONTENT, 'legal', language)))
			files[`${FROM_MODULE}/legal/${language}/${name}`] = read(`legal/${language}/${name}`);
	siteGlob(files);
	return loadSite(MODULE, {
		'node:fs': { readFileSync },
		'$app/paths': { resolve: (href) => href },
		[`${FROM_MODULE}/data/_history/site_history.json`]: { default: { last_updated: {} } },
		[`${FROM_MODULE}/legal/facts.json`]: {
			default: { ...JSON.parse(read('legal/facts.json')), email: 'me@example.test' }
		},
		[`${FROM_MODULE}/legal/storage.json`]: {
			default: [{ key: 'k', en: 'theme: dark', fr: 'thème : sombre' }]
		},
		'#manifest/products.json': {
			default: JSON.parse(readFileSync(resolve(ROOT, 'manifest/products.json'), 'utf8'))
		},
		'#lib/i18n/index.js': i18nDouble(),
		'./driver-files.server.js': {
			repoPaths: { ...repoPaths, abs: (...parts) => repoPaths.abs(...parts) }
		}
	});
}

test('every French page keeps its double signs on the line of their word', async () => {
	const { legalPage, LEGAL_PAGES } = await legal();
	const pages = LEGAL_PAGES.map((name) => legalPage('fr', name));
	for (const { title, description, html } of pages)
		for (const text of [title, description, html.replace(/<[^>]*>/g, '')])
			assert.doesNotMatch(text, / [:;!?»]|« /);
	const all = pages.map(({ html }) => html).join('');
	for (const words of [`Courriel${NBSP}:`, `thème${NBSP}: sombre`])
		assert.ok(all.includes(words), words);
});

test('an English page keeps the spaces it was given', async () => {
	const { legalPage } = await legal();
	assert.ok(!legalPage('en', 'privacy').html.includes(NBSP));
});
