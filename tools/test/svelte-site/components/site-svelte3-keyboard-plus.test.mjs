// tools/test/svelte-site/components/site-svelte3-keyboard-plus.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Plus Control Mutation Tests
 * DESCRIPTION:
 * Clicks, in Chromium, the button that switches a drawn keyboard between the
 * standard and the Plus variant, and reads its words, the store it writes and
 * what it asks of the keyboard library about the layer to keep.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/controls/KeyboardControlButtonPlus.svelte';
const STORES = 'lib/stores_infos.js';

/** The keyboard library, noting what it is asked. */
const KEYBOARD = `
export const KEYCAP_LAYER = 'Visuel';
export const NAV_LAYER = 'Layer';
export const HOTSTRING_LAYERS = ['magic', 'roll'];
export const shownModel = (models, config) => ({ models, config });
export const keptLayer = (...args) => {
	(window.__kept ??= []).push(args);
	return 'kept';
};
`;

const button = (words) => `<div class="keyboard-control-plus"><button>${words}</button></div>`;
const TO_STANDARD = button('<strong>Plus</strong>&nbsp;➜ Standard');
const TO_PLUS = button('Standard ➜&nbsp;<strong style="padding:0; margin:0">Plus</strong>');

/** Without the models of a layout: the variant and layer before, then the layer after. */
const UNLOADED = [
	['no', 'Layer', 'Layer'],
	['no', 'magic', 'magic'],
	['no', 'dead:^', 'dead:^'],
	['yes', 'Layer', 'Visuel'],
	['yes', 'magic', 'Visuel'],
	['yes', 'roll', 'Visuel'],
	['yes', 'dead:^', 'dead:^']
];
/** With them: the variant before, the layout's Plus model, then whether Plus will show. */
const LOADED = [
	['no', 'a model', true],
	['yes', 'a model', false],
	['no', null, false]
];

await run('site keyboard plus control', async () => {
	const site = openSite({ stubs: { '#lib/keyboard/siteKeyboard.js': KEYBOARD } });
	const view = await site.mount(COMPONENT, { id: 'presentation' }, { modules: [STORES] });
	const set = (changes) =>
		view.page.evaluate(
			([path, next]) => window.__site.modules[path].presentation.update((v) => ({ ...v, ...next })),
			[STORES, changes]
		);
	const stored = () =>
		view.page.evaluate((path) => {
			let value;
			window.__site.modules[path].presentation.subscribe((next) => (value = next))();
			return value;
		}, STORES);
	const click = async () => {
		await view.page.click('button');
		return stored();
	};

	assert.equal(await view.html(), TO_PLUS);
	await set({ plus: 'yes' });
	assert.equal(await view.html(), TO_STANDARD);

	const base = await stored();
	for (const [plus, layer, kept] of UNLOADED) {
		await set({ plus, layer });
		const after = plus === 'yes' ? 'no' : 'yes';
		assert.deepEqual(await click(), { ...base, plus: after, layer: kept }, `${plus} ${layer}`);
		assert.equal(await view.html(), after === 'yes' ? TO_STANDARD : TO_PLUS);
	}
	assert.equal(await view.page.evaluate(() => window.__kept), undefined);

	for (const [plus, model, shown] of LOADED) {
		const models = { standard: 'standard', plus: model };
		await view.page.evaluate(
			([path, next]) => {
				window.__kept = [];
				window.__site.modules[path].layoutModels.set(next);
			},
			[STORES, models]
		);
		await set({ plus, layer: 'Layer' });
		const after = plus === 'yes' ? 'no' : 'yes';
		assert.deepEqual(await click(), { ...base, plus: after, layer: 'kept' });
		assert.deepEqual(await view.page.evaluate(() => window.__kept), [
			[{ models, config: { plus: after } }, shown, 'Layer']
		]);
	}
});
