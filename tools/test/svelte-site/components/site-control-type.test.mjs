// tools/test/svelte-site/components/site-control-type.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Type Control Mutation Tests
 * DESCRIPTION:
 * Clicks, in Chromium, the button that switches a drawn keyboard between the ISO
 * and the Ergodox geometry, and reads its words and the shared store.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/controls/KeyboardControlButtonType.svelte';
const STORES = 'lib/stores_infos.js';

const button = (words) => `<div class="keyboard-control-type"><button>${words}</button></div>`;
const TO_ERGODOX = button('ISO&nbsp;➜ <span class="ergodox-text-gradient">Ergodox</span>');
const TO_ISO = button('<span class="ergodox-text-gradient">Ergodox</span> ➜&nbsp;ISO');

await run('site keyboard type control', async () => {
	const site = openSite();
	const { SITE_GEOMETRY } = await site.import('lib/keyboard/siteGeometry.js');
	assert.equal(SITE_GEOMETRY, 'apple_iso');

	const view = await site.mount(COMPONENT, { id: 'presentation' }, { modules: [STORES] });
	/** The store, whole: the switch must keep the rest of it. */
	const stored = () =>
		view.page.evaluate((path) => {
			let value;
			window.__site.modules[path].presentation.subscribe((next) => (value = next))();
			return value;
		}, STORES);
	const before = await stored();
	assert.equal(before.type, SITE_GEOMETRY);
	assert.equal(await view.html(), TO_ERGODOX);

	await view.page.click('button');
	assert.deepEqual(await stored(), { ...before, type: 'ergodox' });
	assert.equal(await view.html(), TO_ISO);

	await view.page.click('button');
	assert.deepEqual(await stored(), before);
	assert.equal(await view.html(), TO_ERGODOX);
});
