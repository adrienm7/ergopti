// tools/test/svelte-site/components/site-svelte2-a11y-settings.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Accessibility Settings Mutation Tests
 * DESCRIPTION:
 * Opens the header button and the dialog of the accessibility settings in
 * Chromium, on a fake preferences store, and reads what is shown and saved. The
 * translator is a stand-in that brackets each French key, so every key the
 * component asks for is seen.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { openSite, run } from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { APP_ROUTE, LAB_NAME } = siteNames;

const COMPONENT = 'lib/components/A11ySettings.svelte';

/** Each checkbox: its id, its preference, and the values unchecked and checked. */
const BOXES = [
	['a11y-motion', 'motion', 'system', 'reduce', 'Réduire les animations et les défilements'],
	['a11y-spacing', 'spacing', 'normal', 'wide', 'Espacer les lettres, les mots et les lignes'],
	['a11y-measure', 'measure', 'long', 'short', 'Raccourcir les lignes de texte'],
	['a11y-align', 'align', 'justify', 'start', 'Aligner tout le texte à gauche'],
	['a11y-contrast', 'contrast', 'normal', 'high', 'Contraste élevé'],
	['a11y-colors', 'colors', 'normal', 'cvd', 'Couleurs adaptées au daltonisme']
];
const REFUSED =
	'«Ce navigateur refuse l’enregistrement : les réglages valent pour cette page seulement.»';

/** One value for every checkbox. */
const all = (value) => BOXES.map(() => value);

/** The fake store: what the component reads and what it saves. */
function fakeStore() {
	const boxes = [
		['motion', 'system', 'reduce'],
		['spacing', 'normal', 'wide'],
		['measure', 'long', 'short'],
		['align', 'justify', 'start'],
		['contrast', 'normal', 'high'],
		['colors', 'normal', 'cvd']
	];
	window.__store = {};
	window.__saved = [];
	window.__accept = true;
	window.ErgoptiA11yPrefs = {
		PREFERENCES: Object.fromEntries(boxes.map(([name, off, on]) => [name, { values: [off, on] }])),
		read: () => ({ ...window.__store }),
		save: (prefs) => {
			window.__saved.push({ ...prefs });
			return window.__accept;
		}
	};
	// The statement link must not leave the page under test.
	document.addEventListener(
		'click',
		(event) => event.target.closest?.('a') && event.preventDefault(),
		true
	);
}

/** The same store, holding every checkbox's second value before the page starts. */
function fullStore() {
	window.__initial = {
		motion: 'reduce',
		spacing: 'wide',
		measure: 'short',
		align: 'start',
		contrast: 'high',
		colors: 'cvd',
		font: 'dyslexic',
		text: '150'
	};
}

/** The stored choices and the words. */
async function showsTheStore(page, checked, values, isOpen, status) {
	// What the store holds is shown as soon as the component is there.
	assert.deepEqual(await checked(), all(true));
	assert.deepEqual(await values(), ['dyslexic', '150']);
	assert.equal(await status(), '');
	assert.equal(await isOpen(), false);

	// The words and their language.
	const button = await page.evaluate(() => {
		const b = document.querySelector('#a11y-settings-button');
		return [b.getAttribute('aria-label'), b.title, b.lang];
	});
	assert.deepEqual(button, ['«Réglages d’accessibilité»', '«Réglages d’accessibilité»', 'xx']);
	assert.equal(await page.getAttribute('dialog', 'lang'), 'xx');
	assert.equal(await page.textContent('h2'), '«Réglages d’accessibilité»');
	assert.equal(
		(await page.textContent('.a11y-intro')).trim(),
		`«Ces réglages s’appliquent à tout le site et à ${LAB_NAME}, et sont retenus par ce navigateur.»`
	);
	const options = (id) =>
		page.$$eval(`#${id} option`, (nodes) => nodes.map((o) => [o.value, o.textContent]));
	assert.deepEqual(await options('a11y-font'), [
		['default', '«Police du site»'],
		['hyperlegible', '«Atkinson Hyperlegible (très lisible)»'],
		['dyslexic', '«OpenDyslexic (dyslexie)»']
	]);
	assert.deepEqual(await options('a11y-text'), [
		['100', '100 %'],
		['125', '125 %'],
		['150', '150 %'],
		['200', '200 %']
	]);
	const labels = await page.$$eval('label', (nodes) =>
		nodes.map((label) =>
			[...label.childNodes]
				.filter((node) => node.nodeType === 3)
				.map((node) => node.textContent)
				.join('')
				.trim()
		)
	);
	assert.deepEqual(labels, [
		`«${BOXES[0][4]}»`,
		'«Police»',
		'«Taille du texte»',
		...BOXES.slice(1).map((box) => `«${box[4]}»`)
	]);
	assert.equal(await page.textContent('.a11y-actions button[type=button]'), '«Réinitialiser»');
	assert.equal(await page.textContent('.a11y-close'), '«Fermer»');
	assert.equal(await page.textContent('a'), '«Déclaration d’accessibilité»');
	assert.equal(await page.getAttribute('a', 'href'), '/accessibilite');

	// The button reads the store again, then shows the dialog.
	await page.evaluate(() => (window.__store = {}));
	await page.click('#a11y-settings-button');
	assert.equal(await isOpen(), true);
	assert.deepEqual(await checked(), all(false));
	assert.deepEqual(await values(), ['default', '100']);

	// Values other than the second one leave a box unchecked.
	await page.click('.a11y-close');
	await page.evaluate(() => {
		window.__store = {
			motion: 'system',
			spacing: 'normal',
			measure: 'long',
			align: 'justify',
			contrast: 'normal',
			colors: 'normal'
		};
	});
	await page.click('#a11y-settings-button');
	assert.deepEqual(await checked(), all(false));
	await page.click('.a11y-close');
	await page.evaluate(() => (window.__store = {}));
	await page.click('#a11y-settings-button');
}

/** Saving, refusals and reset. */
async function savesEachChange(page, checked, values, status) {
	const lastSaved = () => page.evaluate(() => window.__saved.at(-1));
	// Each change saves the whole preferences, earlier choices kept.
	const expected = {};
	for (const [id, name, off, on] of BOXES) {
		await page.check(`#${id}`);
		expected[name] = on;
		assert.deepEqual(await lastSaved(), expected, `${name} on`);
		await page.uncheck(`#${id}`);
		expected[name] = off;
		assert.deepEqual(await lastSaved(), expected, `${name} off`);
		await page.check(`#${id}`);
		expected[name] = on;
	}
	await page.selectOption('#a11y-font', 'hyperlegible');
	expected.font = 'hyperlegible';
	assert.deepEqual(await lastSaved(), expected);
	await page.selectOption('#a11y-text', '200');
	expected.text = '200';
	assert.deepEqual(await lastSaved(), expected);
	assert.equal(await status(), '');

	// A refused save is said, and unsaid by the next accepted one.
	await page.evaluate(() => (window.__accept = false));
	await page.selectOption('#a11y-text', '125');
	assert.equal(await status(), REFUSED);
	await page.evaluate(() => (window.__accept = true));
	await page.selectOption('#a11y-text', '150');
	assert.equal(await status(), '');

	// Reset saves nothing chosen, and says a refusal too.
	await page.click('.a11y-actions button[type=button]');
	assert.deepEqual(await lastSaved(), {});
	assert.deepEqual(await checked(), all(false));
	assert.deepEqual(await values(), ['default', '100']);
	assert.equal(await status(), '');
	await page.evaluate(() => (window.__accept = false));
	await page.click('.a11y-actions button[type=button]');
	assert.equal(await status(), REFUSED);
}

/** What closes the dialog. */
async function closesTheDialog(page, isOpen) {
	// Only a click on the dialog itself, its backdrop, closes it.
	await page.click('h2');
	assert.equal(await isOpen(), true);
	await page.evaluate(() => document.querySelector('dialog').click());
	assert.equal(await isOpen(), false);

	// The statement link closes it too.
	await page.click('#a11y-settings-button');
	await page.click('a');
	assert.equal(await isOpen(), false);
}

await run('site accessibility settings', async () => {
	const site = openSite({
		stubs: {
			[`routes/${APP_ROUTE}/i18n.svelte.js`]: { i18n: { lang: 'xx' }, t: (key) => `«${key}»` }
		}
	});
	const init = `(${fullStore})(); (${fakeStore})(); window.__store = { ...window.__initial };`;
	const view = await site.mount(COMPONENT, {}, { init });
	const { page } = view;
	const checked = () =>
		page.evaluate(() =>
			[...document.querySelectorAll('input[type=checkbox]')].map((i) => i.checked)
		);
	const values = () =>
		page.evaluate(() => [...document.querySelectorAll('select')].map((s) => s.value));
	const isOpen = () => page.evaluate(() => document.querySelector('dialog').matches(':modal'));
	const status = async () => (await page.textContent('[role=status]')).trim();

	await showsTheStore(page, checked, values, isOpen, status);
	await savesEachChange(page, checked, values, status);
	await closesTheDialog(page, isOpen);
});
