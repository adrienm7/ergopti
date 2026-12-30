// tools/test/svelte-site/server/site-server-documents.test.mjs

/**
 * ==============================================================================
 * MODULE: Documents to Read Behavior
 * DESCRIPTION:
 * The PDF files the Learn page lists: each one is there, at an address a browser
 * opens, with its weight and with words in every language of the site.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { test } from 'node:test';
import repoPaths from '../../../lib/repo-paths.cjs';
import { openSite } from '../../../mutation/modules/svelte-site/index.mjs';

test('every document is published, and said in every language', async () => {
	const site = openSite();
	const { learnDocuments } = await site.import('lib/server/documents.server.js');
	const { LANGUAGES } = await site.import('lib/i18n/languages.js');
	const documents = learnDocuments();
	assert.ok(documents.length > 0);
	for (const { id, path, language, megabytes } of documents) {
		assert.match(path, /^documents\/[\w%().\-/]+\.pdf$/, 'an address without a space or an accent');
		const file = repoPaths.abs(
			'site_documents',
			decodeURIComponent(path).slice('documents/'.length)
		);
		assert.equal(fs.readFileSync(file).subarray(0, 5).toString(), '%PDF-', id);
		assert.equal(megabytes, fs.statSync(file).size / 1e6);
		for (const own of LANGUAGES) {
			const { learn } = JSON.parse(
				fs.readFileSync(repoPaths.abs('site', 'lib', 'i18n', 'locales', `${own}.json`), 'utf8')
			);
			assert.ok(learn.documents.items[id].title && learn.documents.items[id].text, `${own} ${id}`);
			assert.ok(learn.documents.languages[language], `${own} ${language}`);
		}
	}
	assert.equal(new Set(documents.map(({ path }) => path)).size, documents.length);
});
