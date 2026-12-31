// tools/test/svelte-site/components/component-catalogue-headings.test.mjs

/**
 * ==============================================================================
 * MODULE: Catalogue Headings Test
 * DESCRIPTION:
 * A product that does nothing better than us, or differs in nothing worth a line,
 * gets no heading for it: the page of the applications showed « What it does
 * better » above nothing for the text replacements of macOS.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import { assert, languagePage, texts } from '../support/component-page.mjs';

const ENTRY = {
	id: 'one',
	name: 'One',
	version: '1.0',
	released: null,
	price: '',
	read: '2026-05-01',
	answers: [],
	sources: ['https://a.test']
};

/** The headings of a product's card, for the lines its note holds. */
async function headings(better, differ) {
	const page = await languagePage('en', '/compare/apps');
	const entries = [{ ...ENTRY, note: { summary: '', better, differ } }];
	const out = await page.html('lib/components/site/Catalogue.svelte', { entries });
	return { found: texts(out, 'h4'), t: page.t };
}

await run('headings of the catalogue', async () => {
	for (const [better, differ, keys] of [
		[['B'], ['D'], ['better', 'differ', 'source']],
		[[], ['D'], ['differ', 'source']],
		[['B'], [], ['better', 'source']]
	]) {
		const { found, t } = await headings(better, differ);
		assert.deepEqual(
			found,
			keys.map((key) => t(`compare.${key}`))
		);
	}
});
