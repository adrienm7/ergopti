// tools/test/svelte-site/fixes/site-french-home-jsonld.test.mjs

/**
 * ==============================================================================
 * MODULE: Home Page Structured Data in Every Language
 * DESCRIPTION:
 * The home page of each language describes the website, its organisation and
 * its author; no other page does (site-french-home-jsonld).
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

await run('site home structured data', async () => {
	const { pageHead } = await openSite().import('lib/server/head.server.js');
	const described = (language, path) => {
		const head = pageHead({ language, path, title: 'T', description: 'D' });
		return ['WebSite', 'Organization', 'Person'].filter((type) =>
			head.includes(`"@type":"${type}"`)
		);
	};
	for (const language of ['en', 'fr']) {
		assert.deepEqual(described(language, '/'), ['WebSite', 'Organization', 'Person'], language);
		assert.deepEqual(described(language, '/download'), [], language);
	}
});
