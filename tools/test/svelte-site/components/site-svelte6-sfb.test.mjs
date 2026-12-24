// tools/test/svelte-site/components/site-svelte6-sfb.test.mjs

/**
 * ==============================================================================
 * MODULE: Site SFB Term Mutation Tests
 * DESCRIPTION:
 * In Chromium, Escape hides the definition of the term and the next hover or
 * blur lets it show again.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

await run('site SFB term', async () => {
	const view = await openSite().mount('lib/components/SFB.svelte');
	const button = view.page.locator('button');
	/** Whether the definition is hidden on request. */
	const dismissed = () =>
		view.page.locator('.tooltip').evaluate((node) => node.classList.contains('dismissed'));

	assert.equal(
		await button.getAttribute('aria-describedby'),
		await view.page.locator('[role="tooltip"]').getAttribute('id')
	);
	assert.equal(await dismissed(), false);
	await button.focus();
	await view.page.keyboard.press('a');
	assert.equal(await dismissed(), false);
	await view.page.keyboard.press('Escape');
	assert.equal(await dismissed(), true);

	await button.dispatchEvent('mouseenter');
	assert.equal(await dismissed(), false);

	await view.page.keyboard.press('Escape');
	assert.equal(await dismissed(), true);
	await button.blur();
	assert.equal(await dismissed(), false);
});
