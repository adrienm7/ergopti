// tools/test/browser/site-languages.cjs

/**
 * ==============================================================================
 * MODULE: Site Languages Checks
 * DESCRIPTION:
 * The French pages: each says its language, leads to its English version and
 * back, and keeps its visitor in French: a link to a page that exists in French
 * is a French one, and a link to a page in English only names its language.
 * site-structure.playwright.cjs runs these.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const { SITE_ROUTES } = require('../../ci/release/site-artifact.cjs');

const FRENCH = '/fr';
const NARROW = { width: 390, height: 844 };
/** The narrowest screen that shows the whole menu: 80rem. */
const WIDE = { width: 1280, height: 800 };

/** What a page says of its language and of its other version, and its links to the site. */
function describe() {
	/** The French texts of the page where a line may break before a double sign or after « « ». */
	const breakable = () => {
		const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
		const found = [];
		while (walker.nextNode()) {
			const { data, parentElement: owner } = walker.currentNode;
			if (owner.closest('script, style, code, samp, kbd, textarea, tbody, [lang=en]')) continue;
			if (/\S [:;!?»%]|« \S/.test(data)) found.push(data.trim().slice(0, 80));
		}
		return found;
	};
	const within = (link) => link.origin === location.origin;
	const links = [...document.querySelectorAll('.top a, main a, .foot a, .settings a')];
	return {
		language: document.documentElement.lang,
		other: document.querySelector('.language a:not([aria-current])').href,
		// The language shown is no link (LanguageChoice.svelte), but it is offered with the others.
		offered: [...document.querySelectorAll('.language a, .language [aria-current]')].map((link) => [
			link.textContent.trim(),
			link.querySelector('img').naturalWidth > 0,
			link.ariaCurrent
		]),
		alternates: [...document.querySelectorAll('link[rel=alternate][hreflang]')].map((link) => [
			link.hreflang,
			new URL(link.href).pathname
		]),
		header: document.querySelector('.top').offsetHeight,
		breakable: breakable(),
		sideways: document.documentElement.scrollWidth > document.documentElement.clientWidth,
		links: links
			.filter((link) => within(link) && !link.closest('.language'))
			// A file to download is no page: it has no language to say.
			.filter((link) => !link.hasAttribute('download'))
			// A document says its own (site-server-documents.test.mjs).
			.filter((link) => link.type !== 'application/pdf')
			.map((link) => [link.pathname, link.hreflang])
	};
}

/** One French page, against the pages that exist in French. */
async function exercisePage(page, address, route, isTranslated) {
	const neutral = route.slice(FRENCH.length) || '/';
	await page.goto(address + route, { waitUntil: 'networkidle' });
	const seen = await page.evaluate(describe);
	const base = new URL(address).pathname.replace(/\/$/, '');
	const local = (pathname) => pathname.slice(base.length).replace(/(?<=.)\/$/, '') || '/';
	assert.equal(seen.language, 'fr', `${route} says it is in French`);
	assert.equal(local(new URL(seen.other).pathname), neutral, `${route} leads to its English page`);
	assert.deepEqual(
		seen.offered,
		[
			['English', true, null],
			['Français', true, 'true']
		],
		`${route} offers each language by its flag and its name`
	);
	assert.deepEqual(
		seen.alternates,
		[
			['en', neutral],
			['fr', route],
			['x-default', neutral]
		],
		`${route} names its two versions`
	);
	assert.equal(seen.sideways, false, `${route} fits its window`);
	assert.deepEqual(seen.breakable, [], `${route} keeps its double signs with their words`);
	for (const [pathname, hreflang] of seen.links) {
		const target = local(pathname);
		if (target === FRENCH || target.startsWith(`${FRENCH}/`))
			assert.equal(hreflang, '', `${route} -> ${target} is in the page's language`);
		else {
			assert.equal(isTranslated(target), false, `${route} -> ${target} leaves French`);
			assert.equal(hreflang, 'en', `${route} -> ${target} says it is in English`);
		}
	}
	return seen;
}

/** Every French page the jobs visit, on a phone; then the header of a wide screen. */
async function exerciseLanguages(page, origin, basePath) {
	const languages = path.join(repoPaths.abs('site.lib'), 'i18n/languages.js');
	const { isTranslated } = await import(pathToFileURL(languages).href);
	const address = origin + basePath;
	const routes = SITE_ROUTES.filter((route) => route === FRENCH || route.startsWith(`${FRENCH}/`));
	assert.ok(routes.length > 10, 'The site has its French pages');
	const before = page.viewportSize();
	await page.setViewportSize(NARROW);
	for (const route of routes) await exercisePage(page, address, route, isTranslated);
	await page.setViewportSize(WIDE);
	const french = await exercisePage(page, address, FRENCH, isTranslated);
	const list = page.locator('.language ul');
	const button = page.locator('.language summary');
	await button.click();
	await list.waitFor({ state: 'visible' });
	await page.keyboard.press('Escape');
	await list.waitFor({ state: 'hidden' });
	await button.click();
	await list.waitFor({ state: 'visible' });
	await page.mouse.click(1, WIDE.height - 1);
	await list.waitFor({ state: 'hidden' });
	await button.click();
	await Promise.all([page.waitForURL(address + '/'), page.locator('.language a').first().click()]);
	const english = await page.evaluate(describe);
	assert.equal(english.language, 'en', 'The language link leads to the English page');
	assert.equal(french.header, english.header, 'The French menu holds on the English one’s height');
	await page.setViewportSize(before);
}

module.exports = { exerciseLanguages };
