// tools/test/svelte-site/components/site-svelte2-legacy-shell.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Legacy Frame Mutation Tests
 * DESCRIPTION:
 * Renders the former site frame on several addresses, then drives it in
 * Chromium: the head it writes, the table of contents and the scroll effects it
 * sets up, the reference keyboard and the banner. The child components and the
 * third-party libraries are stand-ins that record their calls.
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

const COMPONENT = 'lib/components/LegacyShell.svelte';

const STUBS = {
	'#lib/components/Header.svelte': componentStub('header'),
	'#lib/components/Footer.svelte': componentStub('footer'),
	'#lib/keyboard/SiteKeyboard.svelte': componentStub('keyboard'),
	'#lib/keyboard/controls/KeyboardControls.svelte': componentStub('controls'),
	aos: {
		default: {
			init: (options) => {
				window.__aos = { ...options, disable: options.disable() };
				window.__log.push('aos.init');
			},
			refresh: () => window.__log.push('aos.refresh')
		}
	},
	tocbot: {
		default: {
			init: (options) => (window.__toc = options),
			refresh: () => window.__log.push('toc.refresh')
		}
	},
	'#lib/js/wrapKbdWithPunctuation.js': {
		wrapKbdWithPunctuation: (node) => window.__log.push(node === document ? 'wrap' : 'wrap?')
	},
	'#lib/js/make-ids.js': { makeIds: (node) => window.__log.push(`ids ${node.id}`) }
};

/** A site on one address. */
const siteAt = (url, options = {}) => openSite({ stubs: STUBS, page: { url }, ...options });

/** The globals the page's scripts set up before the component starts. */
const globals = (reduced) =>
	`window.__log = []; window.ErgoptiA11yPrefs = { reducedMotion: () => ${reduced} };`;

/** Which parts each address shows: the reference keyboard and the footer. */
const SECTIONS = [
	['/', false, true],
	['/ergopti', true, true],
	['/ergopti/', true, true],
	['/ergopti/benchmarks', true, true],
	[`/${APP_ROUTE}`, false, true],
	['/lab', false, false],
	['/lab/essayer', false, false],
	['/laboratory', false, true]
];

/** The stable address each development address leads to. */
const STABLE = [
	['/dev/ergopti', '/ergopti'],
	['/dev', '/'],
	['/x/dev/y', '/x/dev/y']
];

/** The parts each address shows, its head and a copy under a base path. */
async function rendersEachAddress() {
	for (const [url, keyboard, footer] of SECTIONS) {
		const { html } = await siteAt(url).render(COMPONENT);
		assert.equal(html.includes('class="keyboard-reference"'), keyboard, url);
		assert.equal(html.includes('data-stub="footer"'), footer, url);
		assert.ok(html.includes('data-stub="header"'), url);
	}

	// The head and the closed keyboard, without a browser.
	{
		const { html, head } = await siteAt('/ergopti').render(COMPONENT);
		assert.match(head, /<script src="\/[^"]*a11y_prefs\.js">\s*<\/script>/);
		const meta = (property) =>
			elements(head, 'meta').find((m) => m.attributes.property === property)?.attributes.content;
		assert.equal(meta('og:image'), `https://ergopti.fr/img/${['social', 'preview'].join('-')}.png`);
		assert.equal(meta('og:image:type'), 'image/png');
		assert.equal(meta('og:image:width'), '1280');
		assert.equal(meta('og:image:height'), '640');
		assert.ok(head.includes('French &amp; English'), 'the alternative text is escaped');
		assert.ok(!/French & English/.test(head));
		assert.ok(!head.includes('{@'), 'every product name is filled in');
		assert.ok(!head.includes('name="robots"'));
		assert.ok(!head.includes('rel="canonical"'));

		const [button] = elements(html, 'button');
		assert.equal(button.attributes['aria-expanded'], 'false');
		const icons = elements(html, 'i').map((icon) => icon.attributes.style);
		assert.deepEqual(icons, ['width:100%; display:block', 'width:100%; display:none']);
		const panel = elements(html, 'div').find((d) => d.attributes.id === 'clavier-ref');
		assert.equal(panel.attributes.style, 'z-index: -999; display:none');
		assert.deepEqual(
			elements(panel.inner, 'site-stub').map((s) => JSON.parse(s.attributes['data-props'])),
			[{ id: 'reference' }, { id: 'reference' }]
		);
		const banner = elements(html, 'aside').at(-1);
		assert.equal(
			elements(banner.inner, 'a')[0].attributes.href,
			'/fr/learn/blog/what-changed-in-each-ergopti-version'
		);
		assert.ok(!banner.inner.includes('dev-banner-content'));
	}

	// A copy of the site under a base path is kept out of search engines.
	{
		const { head, html } = await siteAt('/', { base: '/copy' }).render(COMPONENT);
		assert.ok(head.includes('<meta name="robots" content="noindex, nofollow"'));
		assert.ok(!head.includes('rel="canonical"'));
		assert.equal(
			elements(elements(html, 'aside').at(-1).inner, 'a')[0].attributes.href,
			'/copy/fr/learn/blog/what-changed-in-each-ergopti-version'
		);
	}
}

/** The table of contents and the scroll effects. */
async function setsUpThePage() {
	// What the frame sets up in the page.
	for (const reduced of [false, true]) {
		const view = await siteAt('/ergopti').mount(
			COMPONENT,
			{},
			{ init: globals(reduced), html: '<main id="main-content"><h2>a</h2><h3>b</h3></main>' }
		);
		const { page } = view;
		const log = () => page.evaluate(() => window.__log);
		const count = async (entry) => (await log()).filter((e) => e === entry).length;
		assert.deepEqual(await page.evaluate(() => window.__toc), {
			tocSelector: '#page-toc',
			contentSelector: 'main',
			headingSelector: 'h2, h3, h4, h5, h6',
			hasInnerContainers: true,
			headingsOffset: 120,
			scrollSmooth: !reduced,
			scrollSmoothOffset: -120,
			scrollSmoothDuration: 300,
			orderedList: false
		});
		assert.deepEqual(await page.evaluate(() => window.__aos), {
			mirror: true,
			offset: 0,
			anchorPlacement: 'top-bottom',
			disable: reduced
		});
		assert.equal(await page.getAttribute('h2', 'data-aos'), 'zoom-out');
		assert.equal(await page.getAttribute('h3', 'data-aos'), 'fade-right');
		// Once after the frame's own first update, once after the section around it.
		for (const entry of ['wrap', 'ids main-content', 'aos.init', 'toc.refresh'])
			assert.equal(await count(entry), 2, entry);

		// A page that grows moves its sections: the effects are measured again.
		const grow = async () => {
			await page.evaluate(() => {
				const block = document.createElement('div');
				block.style.height = '900px';
				document.body.append(block);
			});
			await page.evaluate(
				() => new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)))
			);
		};
		await grow();
		const measured = await count('aos.refresh');
		await grow();
		assert.equal(await count('aos.refresh'), measured + 1);
		await view.unmount();
		await grow();
		assert.equal(await count('aos.refresh'), measured + 1, 'no watch once the frame is gone');
		await view.close();
	}

	// Without a main content there is nothing to give ids to.
	{
		const view = await siteAt('/').mount(COMPONENT, {}, { init: globals(false) });
		const log = await view.page.evaluate(() => window.__log);
		assert.ok(log.includes('toc.refresh'));
		assert.deepEqual(
			log.filter((entry) => entry.startsWith('ids')),
			[]
		);
		await view.close();
	}
}

/** The reference keyboard. */
async function togglesTheKeyboard() {
	// The reference keyboard opens and closes.
	{
		const view = await siteAt('/ergopti').mount(COMPONENT, {}, { init: globals(false) });
		const { page } = view;
		const state = () =>
			page.evaluate(() => {
				const panel = document.querySelector('#clavier-ref');
				const toggle = document.querySelector('#afficher-clavier-reference');
				return [
					panel.style.zIndex,
					panel.style.display,
					toggle.getAttribute('aria-expanded'),
					...[...toggle.querySelectorAll('i')].map((icon) => icon.style.display),
					document.activeElement === toggle
				];
			});
		const CLOSED = ['-999', 'none', 'false', 'block', 'none'];
		const OPEN = ['80', 'block', 'true', 'none', 'block'];
		/** The keyboard state without the focus. */
		const shown = async () => (await state()).slice(0, -1);
		const click = () =>
			page.evaluate(() => document.querySelector('#afficher-clavier-reference').click());

		await page.keyboard.press('Escape');
		assert.deepEqual(await state(), [...CLOSED, false], 'Escape opens nothing');
		await click();
		assert.deepEqual(await shown(), OPEN);
		await page.keyboard.press('a');
		assert.deepEqual(await state(), [...OPEN, false], 'another key changes nothing');
		await page.keyboard.press('Escape');
		assert.deepEqual(await state(), [...CLOSED, true]);
		await click();
		await click();
		assert.deepEqual(await shown(), CLOSED);
		await view.close();
	}
}

/** The development copy and its banner. */
async function marksTheDevelopmentCopy() {
	// The development copy: its banner leads to the same page of the stable site.
	{
		const site = siteAt('/dev/ergopti');
		const view = await site.mount(COMPONENT, {}, { init: globals(false), url: '/dev/ergopti' });
		const { page } = view;
		assert.equal(await page.getAttribute('head meta[name=robots]', 'content'), 'noindex, nofollow');
		assert.equal(await page.getAttribute('head link[rel=canonical]', 'href'), '/');
		assert.equal(await page.locator('.dev-banner-content').count(), 1);
		for (const [pathname, href] of STABLE) {
			await view.setPage({ url: pathname });
			assert.equal(await page.getAttribute('.banner a', 'href'), href, pathname);
		}
		await view.close();
	}
}

await run('site legacy frame', async () => {
	await rendersEachAddress();
	await setsUpThePage();
	await togglesTheKeyboard();
	await marksTheDevelopmentCopy();
});
