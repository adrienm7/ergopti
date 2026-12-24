// tools/test/svelte-site/components/site-svelte6-layer.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Layer Control Mutation Tests
 * DESCRIPTION:
 * In Chromium, feeds the layer list its store, its layout models and its words
 * in each order, reads what it asks and shows, changes the layer, and checks
 * that it lets go of its stores.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/controls/KeyboardControlButtonLayer.svelte';

/** The two stores the control reads, which count who listens. */
const STORES = `
const make = (value) => ({
	value,
	listeners: new Set(),
	subscribe(listener) {
		this.listeners.add(listener);
		listener(this.value);
		return () => this.listeners.delete(listener);
	},
	set(next) {
		this.value = next;
		for (const listener of this.listeners) listener(next);
	},
	update(change) {
		this.set(change(this.value));
	}
});
export const demo = make(window.__config);
export const layoutModels = make(window.__models);
window.__stores = { demo, layoutModels };
`;

/** The keyboard words, held until the test lets them load. */
const KEYBOARD = `
export const loadKeyboardLocale = () => window.__locale;
export const keyboardLabels = (locale) => ({ from: locale });
export const layerChoices = (model, plus, labels, current) => {
	window.__asked.push([model, plus, labels.from, current]);
	return [[\`\${model} \${plus}\`, 'a'], ['Second', 'b'], ['Third', 'c']];
};
`;

/** Opens the control on a store and models, its words still loading. */
async function mount(config, models) {
	const site = openSite({
		stubs: { 'lib/stores_infos.js': STORES, 'lib/keyboard/siteKeyboard.js': KEYBOARD }
	});
	const view = await site.mount(
		COMPONENT,
		{ id: 'demo' },
		{
			init: `window.__config = ${JSON.stringify(config)};
				window.__models = ${JSON.stringify(models)};
				window.__asked = [];
				window.__locale = new Promise((resolve, reject) => {
					window.__resolve = resolve;
					window.__reject = reject;
				});`
		}
	);
	return {
		view,
		load: () => view.page.evaluate(() => window.__resolve('words')),
		set: (name, value) => view.page.evaluate(([n, v]) => window.__stores[n].set(v), [name, value]),
		asked: () => view.page.evaluate(() => window.__asked),
		options: () =>
			view.page
				.locator('option')
				.evaluateAll((all) => all.map((option) => [option.textContent, option.value])),
		selected: () => view.page.locator('select').inputValue()
	};
}

const CHOICES = (first) => [
	[first, 'a'],
	['Second', 'b'],
	['Third', 'c']
];

await run('site keyboard layer control', async () => {
	// Everything but the words: nothing asked, nothing listed.
	const full = await mount({ plus: 'yes', layer: 'c', kept: 1 }, { standard: 'std', plus: 'pls' });
	assert.deepEqual(await full.options(), []);
	assert.deepEqual(await full.asked(), []);
	assert.equal(await full.view.page.locator('label').getAttribute('for'), 'keyboard-layer-demo');
	assert.equal(await full.view.page.locator('select').getAttribute('id'), 'keyboard-layer-demo');

	await full.load();
	await full.view.page.waitForSelector('option', { state: 'attached' });
	assert.deepEqual(await full.asked(), [['pls', true, 'words', 'c']]);
	assert.deepEqual(await full.options(), CHOICES('pls true'));
	assert.equal(await full.selected(), 'c');

	// The variant without plus reads the standard model.
	await full.set('demo', { plus: 'no', layer: 'a', kept: 1 });
	assert.deepEqual(await full.options(), CHOICES('std false'));
	assert.equal(await full.selected(), 'a');

	// Picking a layer writes it, and keeps the rest of the store.
	await full.view.page.selectOption('select', 'b');
	assert.deepEqual(await full.view.page.evaluate(() => window.__stores.demo.value), {
		plus: 'no',
		layer: 'b',
		kept: 1
	});

	// A layout without a plus model falls back to the standard one.
	await full.set('demo', { plus: 'yes', layer: 'a' });
	await full.set('layoutModels', { standard: 'only' });
	assert.deepEqual(await full.options(), CHOICES('only true'));

	await full.view.unmount();
	assert.deepEqual(
		await full.view.page.evaluate(() => [
			window.__stores.demo.listeners.size,
			window.__stores.layoutModels.listeners.size
		]),
		[0, 0]
	);

	// Words first, then whichever of the store and the models was missing.
	for (const [config, models, name, value] of [
		[undefined, { standard: 'std' }, 'demo', { plus: 'no', layer: 'b' }],
		[{ plus: 'no', layer: 'b' }, undefined, 'layoutModels', { standard: 'std' }]
	]) {
		const late = await mount(config, models);
		await late.load();
		await late.view.page.evaluate(() => window.__locale);
		assert.deepEqual(await late.asked(), [], name);
		await late.set(name, value);
		assert.deepEqual(await late.options(), CHOICES('std false'), name);
		assert.equal(await late.selected(), 'b', name);
	}

	// Words that do not load are logged, and the list stays empty.
	const broken = await mount({ plus: 'no', layer: 'a' }, { standard: 'std' });
	const logged = broken.view.page.waitForEvent('console');
	await broken.view.page.evaluate(() => window.__reject(new Error('offline')));
	const message = await logged;
	assert.equal(message.type(), 'error');
	assert.match(
		message.text(),
		/^\[KeyboardControlButtonLayer\] The keyboard words did not load: .*offline/
	);
	assert.deepEqual(await broken.options(), []);
});
