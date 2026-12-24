// tools/test/svelte-site/components/site-svelte5-keyboard.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Drawing Mutation Tests
 * DESCRIPTION:
 * Mounts SiteKeyboard in Chromium with keyviz and the site's customization
 * standing in, their loads held by the test, and reads every call made to them:
 * what is drawn, when, again on which changes, and nothing once it is gone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';

const COMPONENT = 'lib/keyboard/SiteKeyboard.svelte';
const STORES = 'lib/stores_infos.js';
const NO_LABELS = '[SiteKeyboard] The keyboard words did not load:';
const NO_NAV = '[SiteKeyboard] The navigation layer did not load:';

/** keyviz: notes what a drawing is mounted with, updated with and destroyed. */
const KEYVIZ = `
export function mountKeyviz(host, given) {
	const kb = window.kb;
	kb.drawn = given;
	const { onLayerState, onGeometry, characterName, ...plain } = given;
	kb.log.push(['mount', { host: host.parentElement.id, ...plain,
		named: characterName === kb.characterName }]);
	return {
		update: (next) => kb.log.push(['update', { ...next, optionKeys: Object.keys(next.options),
			unset: Object.keys(next.options).filter((key) => next.options[key] === undefined) }]),
		destroy: () => kb.log.push(['destroy'])
	};
}`;

/** The customization: loads the test settles by hand, and plain answers. */
const CUSTOMIZATION = `
const held = (name) => new Promise((resolve, reject) => { window.kb.held[name] = { resolve, reject }; });
export const GEOMETRY_CHOICES = ['first', 'second'];
export const NAV_LAYER = 'Layer';
export const characterName = (window.kb.characterName = () => null);
export const keyboardLabels = (locale) => ({ from: locale });
export const keyboardLook = (root) => 'look:' + (root.dataset.a11yContrast ?? 'none');
export const loadKeyboardLocale = () => held('locale');
export const loadNavOverlay = (type, plus) => { window.kb.log.push(['nav', type, plus]); return held('nav-' + type); };
export const storeLayer = (next) => 'stored:' + next;
export function keyboardOptions(models, config, nav, labels, extra) {
	window.kb.log.push(['options', { models, type: config.type, layer: config.layer, nav, labels, extra }]);
	return { model: 'model', geometry: 'geometry', options: { name: models.name, single: 'own' },
		colors: 'colors-' + config.type, layerState: 'state', overlays: 'overlays', colorLegend: 'legend' };
}
export const registerKeyboard = (id, controller) => window.kb.log.push(['register', id, typeof controller.update]);
export const unregisterKeyboard = (id) => window.kb.log.push(['unregister', id]);`;

const STUBS = {
	'@ergopti/keyviz': KEYVIZ,
	'lib/keyboard/siteKeyboard.js': CUSTOMIZATION,
	// The stores only need the name of the site's board.
	'lib/keyboard/siteGeometry.js': { SITE_GEOMETRY: 'apple_iso' }
};

const MODELS = { name: 'Drawn', plus: 'plus-model' };

async function open(props, pageOptions = {}) {
	const view = await openSite({ stubs: STUBS }).mount(COMPONENT, props, {
		modules: [STORES],
		init: () => {
			window.kb = { log: [], held: {} };
			window.kb.errors = [];
			console.error = (message, error) => window.kb.errors.push([message, error.message]);
		},
		...pageOptions
	});
	const page = view.page;
	return {
		view,
		/** The calls since the last read. */
		async log() {
			return page.evaluate(async () => {
				await new Promise((done) => setTimeout(done, 0));
				return window.kb.log.splice(0);
			});
		},
		errors: () => page.evaluate(() => window.kb.errors),
		settle: (name, how, value) =>
			page.evaluate(
				([key, kind, given]) =>
					window.kb.held[key][kind](kind === 'reject' ? new Error(given) : given),
				[name, how, value]
			),
		models: (value) =>
			page.evaluate(
				([path, given]) => window.__site.modules[path].layoutModels.set(given),
				[STORES, value]
			),
		change: (id, changes) =>
			page.evaluate(
				([path, name, given]) =>
					window.__site.modules[path][name].update((value) => ({ ...value, ...given })),
				[STORES, id, changes]
			),
		stored: (id) =>
			page.evaluate(
				([path, name]) => {
					let value;
					window.__site.modules[path][name].subscribe((next) => (value = next))();
					return value;
				},
				[STORES, id]
			),
		root: (name, value) =>
			page.evaluate(
				([key, given]) => (document.documentElement.dataset[key] = given),
				[name, value]
			)
	};
}

const names = (log) => log.map(([name]) => name);

/** Redraws asked by the board, then the component gone. */
async function redrawsAndLeaves(kb, host, stored) {
	// The board's own selectors write to the store, which draws again.
	await kb.view.page.evaluate(() => window.kb.drawn.onLayerState('shift'));
	assert.deepEqual(await kb.stored('presentation'), { ...stored, layer: 'stored:shift' });
	assert.deepEqual(names(await kb.log()), ['options', 'update']);
	await kb.view.page.evaluate(() => window.kb.drawn.onGeometry('ergodox'));
	assert.deepEqual(await kb.stored('presentation'), {
		...stored,
		layer: 'stored:shift',
		type: 'ergodox'
	});
	assert.deepEqual(names(await kb.log()), ['options', 'update']);
	assert.equal(await host.getAttribute('data-colors'), 'colors-ergodox');

	// Models taken away draw nothing.
	await kb.models(undefined);
	assert.deepEqual(await kb.log(), []);
	await kb.models(MODELS);
	await kb.log();

	// Gone: unregistered, destroyed, and deaf to the stores and the page.
	await kb.view.unmount();
	assert.deepEqual(await kb.log(), [['unregister', 'presentation'], ['destroy']]);
	await kb.change('presentation', { layer: 'Shift' });
	await kb.models(MODELS);
	await kb.root('a11yContrast', 'default');
	assert.deepEqual(await kb.log(), []);
	assert.deepEqual(await kb.errors(), []);
}

async function drawsAndUpdates() {
	const kb = await open({ id: 'presentation' });
	const host = kb.view.page.locator('.site-keyboard');
	assert.equal(await host.getAttribute('id'), 'keyboard_presentation');

	// Neither the words alone nor the models alone draw.
	await kb.settle('locale', 'resolve', 'fr');
	assert.deepEqual(await kb.log(), []);
	await kb.models(MODELS);
	const first = await kb.log();
	assert.deepEqual(names(first), ['options', 'mount', 'register']);
	const stored = await kb.stored('presentation');
	assert.deepEqual(first[0][1], {
		models: MODELS,
		type: stored.type,
		layer: 'Visuel',
		nav: null,
		labels: { from: 'fr' },
		extra: {}
	});
	const drawing = {
		model: 'model',
		geometry: 'geometry',
		layerState: 'state',
		overlays: 'overlays',
		colorLegend: 'legend',
		look: 'look:none'
	};
	assert.deepEqual(first[1][1], {
		host: 'keyboard_presentation',
		...drawing,
		options: { name: 'Drawn', single: 'own' },
		exports: true,
		controls: {},
		named: true
	});
	assert.deepEqual(first[2], ['register', 'presentation', 'function']);
	assert.equal(await host.getAttribute('data-colors'), `colors-${stored.type}`);

	// Only the contrast setting redraws, and an update resets what one view set.
	await kb.root('unrelated', 'x');
	assert.deepEqual(await kb.log(), []);
	await kb.root('a11yContrast', 'high');
	const update = await kb.log();
	assert.deepEqual(names(update), ['options', 'update']);
	const sent = update[1][1];
	assert.deepEqual(sent.optionKeys, [
		'slots',
		'single',
		'keycap',
		'deadKey',
		'overlay',
		'remap',
		'name'
	]);
	assert.deepEqual(sent.unset, ['slots', 'keycap', 'overlay', 'remap']);
	assert.equal(sent.options.single, 'own');
	assert.equal(sent.options.deadKey, null);
	assert.equal(sent.options.name, 'Drawn');
	for (const [key, value] of Object.entries({ ...drawing, look: 'look:high' }))
		assert.equal(sent[key], value, key);

	await redrawsAndLeaves(kb, host, stored);
}

async function options() {
	for (const [props, extra, exportsShown, controls] of [
		[{ hands: ['left'] }, { hands: ['left'] }, true, {}],
		[{ only: ['KeyA'], downloads: false }, { only: ['KeyA'] }, false, {}],
		[{ selectors: true }, {}, true, { layers: true, geometries: ['first', 'second'] }]
	]) {
		const kb = await open({ id: 'symboles', ...props });
		await kb.models(MODELS);
		// The models alone, before the words, draw nothing.
		assert.deepEqual(await kb.log(), []);
		await kb.settle('locale', 'resolve', 'fr');
		const log = await kb.log();
		assert.deepEqual(log[0][1].extra, extra);
		assert.equal(log[1][1].exports, exportsShown);
		assert.deepEqual(log[1][1].controls, controls);
	}
}

async function navigationLayer() {
	const kb = await open({ id: 'controle' });
	await kb.change('controle', { layer: 'Layer' });
	await kb.settle('locale', 'resolve', 'fr');
	await kb.models(MODELS);
	// The layer's labels are asked for, and nothing is drawn without them.
	assert.deepEqual(await kb.log(), [['nav', 'ergodox', 'plus-model']]);
	await kb.settle('nav-ergodox', 'resolve', 'ergodox-labels');
	const drawn = await kb.log();
	assert.deepEqual(names(drawn), ['options', 'mount', 'register']);
	assert.equal(drawn[0][1].nav, 'ergodox-labels');

	// Kept for that type: no second load.
	await kb.root('a11yContrast', 'high');
	const again = await kb.log();
	assert.deepEqual(names(again), ['options', 'update']);
	assert.equal(again[0][1].nav, 'ergodox-labels');

	// Another type loads its own; a refusal is said, not drawn.
	await kb.change('controle', { type: 'iso' });
	assert.deepEqual(await kb.log(), [['nav', 'iso', 'plus-model']]);
	await kb.settle('nav-iso', 'reject', 'no preset');
	assert.deepEqual(await kb.log(), []);
	assert.deepEqual(await kb.errors(), [[NO_NAV, 'no preset']]);

	// Another layer is drawn with the labels of its type, none for this one.
	await kb.change('controle', { layer: 'Ctrl' });
	assert.equal((await kb.log())[0][1].nav, null);
}

async function goneBeforeItsLoads() {
	// Gone before the words arrive: nothing is drawn, nothing to take apart.
	const early = await open({ id: 'controle' });
	await early.models(MODELS);
	await early.view.unmount();
	await early.settle('locale', 'resolve', 'fr');
	assert.deepEqual(await early.log(), []);

	// Gone before the navigation labels arrive.
	const late = await open({ id: 'controle' });
	await late.change('controle', { layer: 'Layer' });
	await late.settle('locale', 'resolve', 'fr');
	await late.models(MODELS);
	assert.deepEqual(names(await late.log()), ['nav']);
	await late.view.unmount();
	await late.settle('nav-ergodox', 'resolve', 'labels');
	assert.deepEqual(await late.log(), []);
	assert.deepEqual(await late.errors(), []);
}

async function failures() {
	const kb = await open({ id: 'controle' });
	await kb.models(MODELS);
	await kb.settle('locale', 'reject', 'offline');
	assert.deepEqual(await kb.log(), []);
	assert.deepEqual(await kb.errors(), [[NO_LABELS, 'offline']]);

	await assert.rejects(open({ id: 'nowhere' }), /No keyboard store named nowhere/);
}

await run('site keyboard drawing', async () => {
	await drawsAndUpdates();
	await options();
	await navigationLayer();
	await goneBeforeItsLoads();
	await failures();
});
