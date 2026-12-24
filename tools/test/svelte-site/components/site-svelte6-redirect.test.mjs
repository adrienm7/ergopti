// tools/test/svelte-site/components/site-svelte6-redirect.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Legacy Redirect Mutation Tests
 * DESCRIPTION:
 * Reads the head and link of a former address's page, then mounts it in
 * Chromium and checks where it navigates with and without an anchor.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { elements, openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/components/LegacyRedirect.svelte';

/** The head and the link written without a browser, under a base path that needs escaping. */
async function markup() {
	const site = openSite({ base: '/d&&""' });
	const { html, head } = await site.render(COMPONENT, { from: '/ergopti/utilisation' });
	assert.ok(
		head.includes(
			'<noscript><meta http-equiv="refresh" content="0;url=' +
				'/d&amp;&amp;&quot;&quot;/lab/essayer?layout=ergopti" /></noscript>'
		),
		head
	);
	assert.equal(elements(head, 'title')[0].text, 'Page déplacée');
	assert.equal(elements(html, 'a')[0].attributes.href, '/d&&""/lab/essayer?layout=ergopti');
	await assert.rejects(site.render(COMPONENT, { from: '/nope' }), {
		message: 'LegacyRedirect: unknown former page /nope'
	});
}

/** The mount fallback: its target by anchor, and silence when the inline script ran. */
async function fallback() {
	const replace = { replaceState: true };
	// A client mount also inserts the refresh meant for visitors without script:
	// answered « no content », it leaves the page and its noted calls in place.
	const stay = { status: 204, body: '' };
	for (const [url, forwarded, expected] of [
		['/utilisation', false, [['/ergopti/installation', replace]]],
		['/utilisation#input-text', false, [['/lab/essayer?layout=ergopti#input-text', replace]]],
		['/utilisation#other', false, [['/ergopti/installation#other', replace]]],
		['/utilisation#other', true, []]
	]) {
		const view = await openSite().mount(
			COMPONENT,
			{ from: '/utilisation' },
			{
				url,
				routes: { '/ergopti/installation': stay },
				init: forwarded ? () => (window.__ergoptiLegacyRedirect = true) : undefined
			}
		);
		assert.deepEqual(await view.calls('goto'), expected, `${url} ${forwarded}`);
		await view.close();
	}
}

await run('site legacy redirect', async () => {
	await markup();
	await fallback();
});
