// tools/test/svelte-site/components/component-redirect.test.mjs

/**
 * ==============================================================================
 * MODULE: Former Address Component Test
 * DESCRIPTION:
 * The page a former address still answers with: it says where the page went,
 * sends a visitor without a script there, and gives search engines its new address.
 * ==============================================================================
 */

import { run } from '../../../mutation/modules/svelte-site/index.mjs';
import { assert, elements, languagePage, only } from '../support/component-page.mjs';

const PAGE = 'lib/components/LegacyRedirect.svelte';

/** A resolver whose addresses carry what the markup has to escape. */
const PATHS = {
	'$app/paths': { resolve: (route) => `/a"b&c${route}`, asset: (file) => file, base: '' }
};

/** A query of the target stays after the resolved address, escaped for the attribute. */
async function escaped() {
	const page = await languagePage('en', '/', { stubs: PATHS });
	const { html, head } = await page.site.render(PAGE, { from: '/ergopti/utilisation' });
	assert.equal(only(html, 'main').attributes.lang, 'fr');
	assert.equal(only(html, 'p').text, 'Cette page a déménagé\u00a0: aller à sa nouvelle adresse');
	assert.equal(only(html, 'a').attributes.href, '/a"b&c/fr/lab/essayer?layout=ergopti');
	assert.deepEqual(only(head, 'link').attributes, {
		rel: 'canonical',
		href: 'https://ergopti.fr/fr/lab/essayer'
	});
	assert.match(head, /<noscript><meta http-equiv="refresh" content="0;url=/);
	assert.equal(only(head, 'meta').attributes.content, '0;url=/a"b&c/fr/lab/essayer?layout=ergopti');
	assert.match(head, /content="0;url=\/a&quot;b&amp;c\/fr\/lab\/essayer\?layout=ergopti"/);
	assert.equal(only(head, 'title').text, 'Page déplacée');
}

/** A text of the blog is told of in the language of the article it became. */
async function blog() {
	const page = await languagePage();
	for (const [lang, words] of [
		['', 'This page has moved: go to its new address'],
		['/fr', 'Cette page a déménagé\u00a0: aller à sa nouvelle adresse']
	]) {
		const from = `${lang}/learn/blog/how-we-measure-sfb`;
		const { html, head } = await page.site.render(PAGE, { from });
		assert.equal(only(html, 'main').attributes.lang, lang ? 'fr' : 'en');
		assert.equal(only(html, 'p').text, words);
		assert.equal(
			only(head, 'link').attributes.href,
			`https://ergopti.fr${lang}/learn/how-we-measure-sfb`
		);
	}
}

/** A page that was never there is refused while the site is built. */
async function unknown() {
	const page = await languagePage();
	await assert.rejects(page.site.render(PAGE, { from: '/never' }), {
		message: 'LegacyRedirect: unknown former page /never'
	});
}

await run('former address', async () => {
	await escaped();
	await blog();
	await unknown();
});
