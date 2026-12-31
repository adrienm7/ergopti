// tools/test/svelte-site/server/site-server-documents.test.mjs

/**
 * ==============================================================================
 * MODULE: Documents to Read Behavior
 * DESCRIPTION:
 * The documents the Learn page lists: a file of ours is there, at an address a
 * browser opens, with its weight; a work by others is linked at its author's and
 * never copied; each has words in every language of the site.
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
	for (const { id, url, path, language, megabytes } of documents) {
		if (url) {
			assert.equal(new URL(url).protocol, 'https:', id);
			assert.deepEqual([path, megabytes], [undefined, undefined], `${id} is linked, not copied`);
		} else {
			assert.match(path, /^documents\/[\w%().\-/]+\.pdf$/, 'no space and no accent');
			const file = repoPaths.abs(
				'site_documents',
				decodeURIComponent(path).slice('documents/'.length)
			);
			assert.equal(fs.readFileSync(file).subarray(0, 5).toString(), '%PDF-', id);
			assert.equal(megabytes, fs.statSync(file).size / 1e6);
		}
		for (const own of LANGUAGES) {
			const { learn } = JSON.parse(
				fs.readFileSync(repoPaths.abs('site', 'lib', 'i18n', 'locales', `${own}.json`), 'utf8')
			);
			assert.ok(learn.documents.items[id].title && learn.documents.items[id].text, `${own} ${id}`);
			assert.ok(learn.documents.languages[language], `${own} ${language}`);
		}
	}
	assert.equal(new Set(documents.map((one) => one.url ?? one.path)).size, documents.length);
});
