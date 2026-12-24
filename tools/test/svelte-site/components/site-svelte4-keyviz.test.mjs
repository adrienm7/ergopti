// tools/test/svelte-site/components/site-svelte4-keyviz.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Illustration Mutation Tests
 * DESCRIPTION:
 * Mounts the illustration in Chromium, keyviz and the loaders replaced by
 * probes the test releases by hand: when it draws, redraws and lets go.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/KeyvizIllustration.svelte';
const PROPS = { id: 'home', name: 'AZERTY', layout: 'azerty', only: ['C01', 'C02'] };

const STUBS = {
	'@ergopti/keyviz': {
		mountKeyviz: (host, drawing) => {
			const note = (kind, value) =>
				window.__keyviz.push([kind, JSON.parse(JSON.stringify(value ?? null))]);
			note('mount', {
				...drawing,
				host: host.parentElement.id,
				characterName: drawing.characterName('a')
			});
			return {
				update: (next) => note('update', next),
				destroy: () => note('destroy')
			};
		}
	},
	'lib/keyboard/siteKeyboard.js': {
		characterName: (character) => `name of ${character}`,
		keyboardLabels: (locale) => {
			if (locale === 'broken') throw new Error('no words');
			return { words: locale };
		},
		keyboardLook: (root) =>
			`${root.tagName} ${root.getAttribute('data-a11y-contrast') ?? 'classic'}`,
		loadKeyboardLocale: () => new Promise((resolve) => (window.__locale = resolve)),
		loadReferenceModel: (layout) =>
			new Promise((resolve, reject) => {
				window.__layout = layout;
				window.__model = resolve;
				window.__fail = reject;
			})
	},
	'lib/keyboard/referenceLayouts.js': {
		illustrationOptions: (options) => ({ ...options })
	}
};

/** A mounted illustration still waiting for its layout. */
function mounted() {
	return openSite({ stubs: STUBS }).mount(COMPONENT, PROPS, {
		init: () => {
			window.__keyviz = [];
			window.__errors = [];
			console.error = (...args) => window.__errors.push(args.map(String));
		}
	});
}

/** Sets an attribute of the root, then lets the observers run. */
const attribute = (view, name, value) =>
	view.page.evaluate(
		async ([name, value]) => {
			document.documentElement.setAttribute(name, value);
			await new Promise((resolve) => setTimeout(resolve));
		},
		[name, value]
	);
/** Releases the two loads, then lets the component answer. */
const load = (view, model = { layout: 'azerty' }, locale = 'fr') =>
	view.page.evaluate(
		async ([model, locale]) => {
			window.__model(model);
			window.__locale(locale);
			await new Promise((resolve) => setTimeout(resolve));
		},
		[model, locale]
	);
const drawings = (view) => view.page.evaluate(() => window.__keyviz);
const errors = (view) => view.page.evaluate(() => window.__errors);

const drawing = (look) => ({
	name: 'AZERTY',
	model: { layout: 'azerty' },
	only: PROPS.only,
	labels: { words: 'fr' },
	look
});

await run('site keyboard illustration', async () => {
	// 1. Nothing before the layout; then mounted once and updated on contrast only.
	const view = await mounted();
	assert.deepEqual(await view.page.$eval('.site-keyboard', (box) => [box.id, { ...box.dataset }]), [
		'keyboard_home',
		{ theme: 'dark', colors: 'none' }
	]);
	assert.equal(await view.page.evaluate(() => window.__layout), 'azerty');
	await attribute(view, 'data-a11y-contrast', 'early');
	assert.deepEqual(await drawings(view), []);
	await load(view);
	const first = [
		'mount',
		{
			...drawing('HTML early'),
			host: 'keyboard_home',
			characterName: 'name of a',
			exports: false
		}
	];
	assert.deepEqual(await drawings(view), [first]);
	await attribute(view, 'data-other', 'x');
	assert.deepEqual(await drawings(view), [first]);
	await attribute(view, 'data-a11y-contrast', 'high');
	assert.deepEqual(await drawings(view), [first, ['update', drawing('HTML high')]]);

	// 2. Destroyed with the component, which then watches no more.
	await view.unmount();
	await attribute(view, 'data-a11y-contrast', 'late');
	assert.deepEqual(await drawings(view), [
		first,
		['update', drawing('HTML high')],
		['destroy', null]
	]);
	assert.deepEqual(await errors(view), []);

	// 3. Gone before the layout came: never drawn, nothing to destroy.
	const gone = await mounted();
	await gone.unmount();
	await load(gone);
	assert.deepEqual(await drawings(gone), []);
	assert.deepEqual(await errors(gone), []);

	// 4. A layout that does not load is reported.
	const failed = await mounted();
	await failed.page.evaluate(async () => {
		window.__fail(new Error('offline'));
		await new Promise((resolve) => setTimeout(resolve));
	});
	await attribute(failed, 'data-a11y-contrast', 'high');
	assert.deepEqual(await errors(failed), [
		['[KeyvizIllustration] The layout or the keyboard words did not load:', 'Error: offline']
	]);
	assert.deepEqual(await drawings(failed), []);

	// 5. Words that do not build, or a missing model: a contrast change draws nothing.
	for (const [model, locale, reported] of [
		[{ layout: 'azerty' }, 'broken', 1],
		[null, 'fr', 0]
	]) {
		const half = await mounted();
		await load(half, model, locale);
		await attribute(half, 'data-a11y-contrast', 'high');
		assert.deepEqual(await drawings(half), []);
		assert.equal((await errors(half)).length, reported);
	}
});
