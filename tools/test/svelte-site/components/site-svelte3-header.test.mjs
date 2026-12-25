// tools/test/svelte-site/components/site-svelte3-header.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Header Mutation Tests
 * DESCRIPTION:
 * Renders the classic header and drives it in Chromium: the narrow menu, the
 * table of contents it moves, the layout selectors, the measured height and the
 * layout models it loads. Frames and size observations are fired by the test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import {
	componentStub,
	elements,
	openSite,
	run
} from '../../../mutation/modules/svelte-site/index.mjs';
import siteNames from '../support/site-names.cjs';

const { APP_ROUTE } = siteNames;

const COMPONENT = 'lib/components/Header.svelte';
const STORES = 'lib/stores_infos.js';
const LOAD_FAILED = '[Header] The layout of the keyboards did not load:';
const NARROW = { width: 1280, height: 800 };
const WIDE = { width: 1281, height: 800 };
const TOC = '<nav id="page-toc"><a href="#part"><em>Part</em></a><p>Text</p></nav>';
const WITH_TOC = `<div id="page-toc-pc">${TOC}</div><div id="clavier-ref"></div>`;

const KEYBOARD = `
export const loadLayoutModels = (version, layout) => {
	(window.__loads ??= []).push([version, layout]);
	return window.__refuse
		? Promise.reject(new Error('no layout'))
		: Promise.resolve({ version, layout });
};
export const setLayoutModels = (models) => (window.__sets ??= []).push(models);
`;

const stubs = {
	'#lib/keyboard/siteKeyboard.js': KEYBOARD,
	'lib/components/Ergopti.svelte': componentStub('ergopti'),
	'lib/components/A11ySettings.svelte': componentStub('a11y'),
	// An address that is no route id is told apart from the home page.
	'$app/paths': {
		asset: (file) => `/static/${file}`,
		resolve: (route) => (route.startsWith('/') ? route : `/not-a-route(${route})`)
	}
};

/** Takes the frames and the size observer of the page in hand, and notes its errors. */
function takeOver() {
	window.__frames = new Map();
	window.__written = [];
	window.__errors = [];
	let last = 0;
	window.requestAnimationFrame = (callback) => {
		window.__frames.set((last += 1), callback);
		return last;
	};
	window.cancelAnimationFrame = (id) => window.__frames.delete(id);
	window.ResizeObserver = class {
		constructor(callback) {
			window.__observer = this;
			this.callback = callback;
		}
		observe(element) {
			this.element = element;
		}
		disconnect() {
			this.disconnected = true;
		}
	};
	const { setProperty } = CSSStyleDeclaration.prototype;
	CSSStyleDeclaration.prototype.setProperty = function (name, value, priority) {
		if (name.startsWith('--')) window.__written.push([name, value]);
		return setProperty.call(this, name, value, priority);
	};
	console.error = (first, second) => window.__errors.push([first, second?.message]);
	document.addEventListener('click', (event) => event.preventDefault());
}

/** Reads what the header did to the document around it. */
const state = (view) =>
	view.page.evaluate(() => ({
		expanded: document.querySelector('#menu-btn')?.getAttribute('aria-expanded'),
		overflow: document.body.style.overflowY,
		keyboard: document.getElementById('clavier-ref')?.style.zIndex,
		toc: document.querySelector('#page-toc')?.parentElement.id,
		title: document.querySelector('#menu-page-content-title')?.textContent ?? null,
		focus: document.activeElement.id
	}));

/** Puts the document's styles in a state the header is expected to change, or not. */
const soil = (view) =>
	view.page.evaluate(() => {
		document.body.style.overflowY = 'scroll';
		const keyboard = document.getElementById('clavier-ref');
		if (keyboard) keyboard.style.zIndex = '5';
	});

const press = (view, selector) => view.page.locator(selector).dispatchEvent('click');
const resize = async (view, viewport) => {
	await view.page.setViewportSize(viewport);
	await view.page.evaluate(() => window.dispatchEvent(new Event('resize')));
};

function open(url, html, viewport = NARROW) {
	const site = openSite({ stubs, page: { url } });
	return site.mount(
		COMPONENT,
		{},
		{ html, modules: [STORES], init: takeOver, browser: { viewport } }
	);
}

/** What the server writes: the links, and the table of contents assumed present. */
async function serverMarkup() {
	const site = openSite({ stubs, page: { url: '/ergopti/installation' } });
	const { html } = await site.render(COMPONENT);
	const links = elements(html, 'a').map(({ attributes }) => attributes.href);
	assert.deepEqual(links.slice(0, 3), [
		'/',
		'/',
		'/fr/learn/blog/what-changed-in-each-ergopti-version'
	]);
	assert.deepEqual(links.slice(3, 6), ['/ergopti', `/${APP_ROUTE}`, '/lab']);
	assert.deepEqual(
		elements(html, 'img').map(({ attributes }) => attributes.src),
		[
			'/static/img/logo/logo.svg',
			'/static/img/logo/logo.svg',
			'/static/img/logo/logo_simple.svg',
			'/static/img/logo/studio.svg'
		]
	);
	assert.equal(elements(html, 'p')[0]?.text, 'Contenu de la page');
	assert.equal(elements(html, 'button')[0].attributes['aria-expanded'], 'false');
}

/** The section of the address: the current product and the layout's selectors. */
async function sections() {
	for (const [url, current, selectors] of [
		['/ergopti', 'disposition', 2],
		['/ergopti/installation', 'disposition', 2],
		[`/${APP_ROUTE}`, APP_ROUTE, 0],
		['/', null, 0]
	]) {
		const view = await open(url, '');
		const marked = await view.page
			.locator('#menu-pages a')
			.evaluateAll((links) =>
				links
					.filter((link) => link.hasAttribute('aria-current'))
					.map((link) => [link.dataset.product, link.getAttribute('aria-current')])
			);
		assert.deepEqual(marked, current ? [[current, 'page']] : [], url);
		assert.equal(await view.page.locator('select').count(), selectors, url);
		await view.close();
	}
}

/** The version is chosen for Ergopti only, and each choice loads its layout. */
async function selectors() {
	const view = await open('/ergopti', '');
	const version = view.page.locator('#version-selection');
	assert.equal(await version.isDisabled(), false);
	const loads = () => view.page.evaluate(() => [window.__loads, window.__sets]);
	assert.deepEqual(await loads(), [[['2.2', 'ergopti']], [{ version: '2.2', layout: 'ergopti' }]]);
	await view.page.evaluate((path) => window.__site.modules[path].layout.set('bepo'), STORES);
	await view.page.evaluate(() => window.__site.flush());
	assert.equal(await version.isDisabled(), true);
	assert.deepEqual((await loads())[1].at(-1), { version: '2.2', layout: 'bepo' });
	assert.deepEqual(await view.page.evaluate(() => window.__errors), []);

	await view.page.evaluate((path) => {
		window.__refuse = true;
		window.__site.modules[path].version.set('2.0');
	}, STORES);
	assert.deepEqual(await view.page.evaluate(() => window.__errors), [[LOAD_FAILED, 'no layout']]);
}

/** The narrow menu: opening, closing, and what closes it. */
async function menu() {
	const view = await open('/', WITH_TOC);
	const closed = {
		expanded: 'false',
		overflow: 'visible',
		keyboard: '',
		toc: 'page-toc-mobile',
		title: 'Contenu de la page',
		focus: ''
	};
	assert.deepEqual(await state(view), closed);

	/** Opens the menu over a soiled document. */
	const openMenu = async () => {
		await soil(view);
		await press(view, '#menu-btn');
		assert.deepEqual(await state(view), {
			...closed,
			expanded: 'true',
			overflow: 'hidden',
			keyboard: '5'
		});
	};
	const shut = { ...closed, keyboard: '-999' };

	// The button itself opens and closes, without touching the keyboard.
	await openMenu();
	await press(view, '#menu-btn');
	assert.deepEqual(await state(view), { ...closed, keyboard: '5' });

	// A product link closes, menu open or not.
	await openMenu();
	await press(view, '#menu-pages a[data-product="lab"]');
	assert.deepEqual(await state(view), shut);
	await soil(view);
	await press(view, '#menu-pages a[data-product="lab"]');
	assert.deepEqual(await state(view), shut);

	// A link of the moved table of contents closes it, its text does not.
	await openMenu();
	await press(view, '#page-toc-mobile p');
	assert.equal((await state(view)).expanded, 'true');
	await press(view, '#page-toc-mobile em');
	assert.deepEqual(await state(view), shut);

	// Escape closes an open menu and gives the focus to its button, nothing else does.
	await openMenu();
	await view.page.keyboard.press('Enter');
	assert.equal((await state(view)).expanded, 'true');
	await view.page.keyboard.press('Escape');
	assert.deepEqual(await state(view), { ...shut, focus: 'menu-btn' });
	await view.page.evaluate(() => document.activeElement.blur());
	await soil(view);
	await view.page.keyboard.press('Escape');
	assert.deepEqual(await state(view), { ...closed, overflow: 'scroll', keyboard: '5' });

	// Gone, the header hears no more clicks from the table of contents.
	await view.page.evaluate(() => (window.__toc = document.querySelector('#page-toc-mobile')));
	await view.unmount();
	await soil(view);
	await view.page.evaluate(() => window.__toc.querySelector('a').click());
	assert.deepEqual(
		await view.page.evaluate(() => [
			document.body.style.overflowY,
			document.getElementById('clavier-ref').style.zIndex
		]),
		['scroll', '5']
	);
}

/** Without a reference keyboard the menu still closes. */
async function menuAlone() {
	const view = await open('/', '');
	await press(view, '#menu-btn');
	await press(view, '#menu-pages a[data-product="lab"]');
	assert.equal((await state(view)).expanded, 'false');
}

/** The table of contents sits in the menu up to 1280 px, beside the page above. */
async function tableOfContents() {
	const view = await open('/', WITH_TOC, WIDE);
	assert.equal(await view.page.evaluate(() => document.documentElement.clientWidth), 1281);
	const where = async () => {
		const { overflow, toc } = await state(view);
		return [overflow, toc];
	};
	assert.deepEqual(await where(), ['visible', 'page-toc-pc']);
	await press(view, '#menu-btn');
	assert.deepEqual(await where(), ['visible', 'page-toc-pc']);
	await press(view, '#menu-btn');

	await soil(view);
	await resize(view, NARROW);
	assert.deepEqual(await where(), ['visible', 'page-toc-mobile']);
	await soil(view);
	await resize(view, WIDE);
	assert.deepEqual(await where(), ['visible', 'page-toc-pc']);

	// Gone, the header no longer follows the window.
	await view.unmount();
	await view.page.evaluate((toc) => {
		document.body.insertAdjacentHTML('beforeend', `<div id="elsewhere">${toc}</div>`);
		document.querySelector('#page-toc-pc').replaceChildren();
		document.body.insertAdjacentHTML('beforeend', '<div id="page-toc-mobile"></div>');
		document.body.style.overflowY = 'scroll';
		window.dispatchEvent(new Event('resize'));
	}, TOC);
	assert.deepEqual(await where(), ['scroll', 'elsewhere']);
}

/** A page lacking either place has no table of contents to move or to title. */
async function withoutTableOfContents() {
	for (const [html, parent] of [
		['', undefined],
		['<div id="page-toc-pc"></div>', undefined],
		[`<div id="elsewhere">${TOC}</div>`, 'elsewhere']
	]) {
		const view = await open('/', html);
		const { title, toc } = await state(view);
		assert.deepEqual([title, toc], [null, parent], html);
		assert.equal(await view.page.locator('#menu-page-content hr').count(), 0, html);
		await view.close();
	}
}

/** The measured height goes on the root at the next frame, once for each value. */
async function headerHeight() {
	const view = await open('/', '');
	const { page } = view;
	const observe = (height) =>
		page.evaluate((blockSize) => {
			window.__observer.callback([{ borderBoxSize: [{ blockSize }] }]);
		}, height);
	const frame = () =>
		page.evaluate(() => {
			const callbacks = [...window.__frames.values()];
			window.__frames.clear();
			for (const callback of callbacks) callback(0);
			return callbacks.length;
		});
	const written = () => page.evaluate(() => window.__written);
	const offset = () =>
		page.evaluate(() => document.documentElement.style.getPropertyValue('--header-offset'));

	assert.equal(await page.evaluate(() => window.__observer.element.tagName), 'HEADER');
	await observe(90);
	await observe(96);
	assert.deepEqual(await written(), []);
	assert.equal(await frame(), 1);
	assert.deepEqual(await written(), [['--header-offset', '96px']]);
	await observe(96);
	await frame();
	assert.deepEqual(await written(), [['--header-offset', '96px']]);
	await observe(120);
	await frame();
	assert.equal(await offset(), '120px');

	await observe(130);
	await view.unmount();
	assert.equal(await page.evaluate(() => window.__observer.disconnected), true);
	assert.equal(await page.evaluate(() => window.__frames.size), 0);
	assert.equal(await offset(), '');
}

await run('site header', async () => {
	const checks = [serverMarkup, sections, selectors, menu, menuAlone];
	for (const check of [...checks, tableOfContents, withoutTableOfContents, headerHeight])
		await check();
});
