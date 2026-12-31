// tools/test/svelte-site/components/component-page-wrappers.test.mjs

/**
 * ==============================================================================
 * MODULE: One-Component Page Tests
 * DESCRIPTION:
 * The pages that only hand their data to one component: each gets the right
 * one, with the right words, and every former address forwards from itself.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import { componentStub, run, SITE } from '../../../mutation/modules/svelte-site/index.mjs';
import {
	assert,
	elements,
	given,
	languagePage,
	PAGES,
	stubsOf
} from '../support/component-page.mjs';

const NAMES = ['CompareCatalogue', 'LabTool', 'Legal', 'Reading', 'ToolFamily'];

const FAMILY = { features: ['f'], tools: [{ id: 't' }], more: [{ href: '/h', words: 'w' }] };
const CATALOGUE = { features: ['f'], entries: [{ id: 'e' }] };
const PARTS = { parts: [{ title: 'P', features: ['f'] }], entries: [{ id: 'e' }] };
const PAGE = { page: { title: 'T' } };

/** Each page's folder, the component it shows, the data it gets and what it passes on. */
const WRAPPERS = [
	['compare/apps', 'CompareCatalogue', CATALOGUE, { id: 'apps', ...CATALOGUE }],
	['compare/phone-keyboards', 'CompareCatalogue', PARTS, { id: 'phones', ...PARTS }],
	['compare/trainers', 'CompareCatalogue', CATALOGUE, { id: 'trainers', ...CATALOGUE }],
	['compare/editors', 'ToolFamily', FAMILY, { id: 'editors', ...FAMILY }],
	['compare/optimizers', 'ToolFamily', FAMILY, { id: 'optimizers', ...FAMILY }],
	['compare/remappers', 'ToolFamily', FAMILY, { id: 'remappers', ...FAMILY }],
	['compare/text-expanders', 'ToolFamily', FAMILY, { id: 'expanders', ...FAMILY }],
	['lab', 'LabTool', {}, { tool: 'lab', folder: 'layout_editor' }],
	['lab/comparer', 'LabTool', {}, { tool: 'labCompare', folder: 'layout_analysis' }],
	['lab/ergotype', 'LabTool', {}, { tool: 'trainer', folder: 'ergotype' }],
	['lab/essayer', 'LabTool', {}, { tool: 'labTry', folder: 'layout_try' }],
	['lab/optimiser', 'LabTool', {}, { tool: 'labOptimize', folder: 'layout_optimizer' }],
	['learn/[slug]', 'Reading', PAGE, PAGE],
	['learn/glossary/[slug]', 'Reading', PAGE, PAGE],
	['legal/[page]', 'Legal', { title: 'T', html: 'H' }, { title: 'T', html: 'H' }]
];

/** The head of the page, then its one component with what it needs. */
async function wrapper(site, [folder, name, data, props]) {
	const head = '<meta data-wrapper content="x">';
	const rendered = await site.render(`${PAGES}/${folder}/+page.svelte`, {
		data: { head, ...data }
	});
	assert.equal(elements(rendered.head, 'meta')[0].attributes['data-wrapper'], '', folder);
	const received = given(rendered.html, name);
	assert.equal(received.length, 1, folder);
	// Legal is handed the whole data, the head included.
	const expected = name === 'Legal' ? { head, ...props } : props;
	assert.deepEqual(received[0], expected, folder);
}

/** Every former address has a page, and each forwards from the address it stands at. */
async function formerAddresses() {
	const redirect = { 'lib/components/LegacyRedirect.svelte': componentStub('LegacyRedirect') };
	const page = await languagePage('en', '/', { stubs: redirect });
	const { FORMER_BLOG_ROUTE, LEGACY_PAGES } = await page.site.import('lib/js/siteNavigation.js');
	const routes = path.join(SITE, 'routes');
	const found = fs
		.globSync('**/+page.svelte', { cwd: routes })
		.filter((file) => fs.readFileSync(path.join(routes, file), 'utf8').includes('LegacyRedirect'))
		.map((file) => `/${path.dirname(file)}`)
		.sort();
	assert.deepEqual(found, [...Object.keys(LEGACY_PAGES), FORMER_BLOG_ROUTE].sort());
	for (const from of Object.keys(LEGACY_PAGES)) {
		const html = (await page.site.render(`routes${from}/+page.svelte`, {})).html;
		assert.deepEqual(given(html, 'LegacyRedirect'), [{ from }], from);
	}
	// One file serves the former blog: the address comes from its parameters.
	const { site } = await languagePage('fr', '/fr/learn/blog/a', {
		stubs: redirect,
		page: { params: { lang: 'fr', slug: 'a' }, route: { id: FORMER_BLOG_ROUTE } }
	});
	const html = (await site.render(`routes${FORMER_BLOG_ROUTE}/+page.svelte`, {})).html;
	assert.deepEqual(given(html, 'LegacyRedirect'), [{ from: '/fr/learn/blog/a' }]);
}

await run('one-component pages', async () => {
	const { site } = await languagePage('en', '/', { stubs: stubsOf(NAMES) });
	for (const entry of WRAPPERS) await wrapper(site, entry);
	await formerAddresses();
});
