// tools/test/svelte-site/components/site-svelte0-control-color.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Colour Control Mutation Tests
 * DESCRIPTION:
 * Clicks, in Chromium, the button that switches a drawn keyboard between one and
 * two colours, and reads its words and the shared store.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/controls/KeyboardControlButtonColor.svelte';
const STORES = 'lib/stores_infos.js';

const button = (words) => `<div class="keyboard-control-color"><button>${words}</button></div>`;
const WORD = '<span class="color-text-gradient">Couleur</span>';
const COLOURED = button(`${WORD}&nbsp;➜ Bicolore`);
const PLAIN = button(`Bicolore ➜&nbsp;${WORD}`);

await run('site keyboard colour control', async () => {
	// Store, its colour at first, then after each of two clicks with the words shown.
	const table = [
		['presentation', 'yes', COLOURED, ['no', PLAIN], ['yes', COLOURED]],
		['frequences', 'freq', PLAIN, ['yes', COLOURED], ['no', PLAIN]]
	];
	for (const [id, colour, words, ...clicks] of table) {
		const site = openSite();
		const view = await site.mount(COMPONENT, { id }, { modules: [STORES] });
		const stored = () =>
			view.page.evaluate(
				([path, name]) => {
					let value;
					window.__site.modules[path][name].subscribe((next) => (value = next))();
					return value;
				},
				[STORES, id]
			);
		const before = await stored();
		assert.equal(before.color, colour);
		assert.equal(await view.html(), words);
		for (const [next, shown] of clicks) {
			await view.page.click('button');
			assert.deepEqual(await stored(), { ...before, color: next });
			assert.equal(await view.html(), shown);
		}
	}
});
