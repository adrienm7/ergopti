// tools/test/test-user-features-lists.cjs

/**
 * ==============================================================================
 * MODULE: User Feature Lists Test
 * DESCRIPTION:
 * What the feature pages ask of two parts of the site: the finder keeps the link of
 * a row and finds it by words it does not show, and the full text for language
 * models leaves out the pages that repeat another, which llms.txt still lists.
 *
 * ROOT CAUSE:
 * The finder rebuilt each result from its text alone, so a feature found led
 * nowhere. The French full text stood 36 kB under its ceiling, and one page of
 * features per system says the same features five times.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run } = require('./svelte-site/support/site-static-page.cjs');

/** A row of the results, whose cells can hold a link. */
function resultRow() {
	const element = new Element('tr');
	element.insertCell = () => {
		const cell = new Element('td');
		element.append(cell);
		return cell;
	};
	return element;
}

/** The finder over two rows of the page: one leads somewhere, the other does not. */
async function finderKeepsLinks() {
	const field = new Element('input', { value: '' });
	const body = new Element('tbody');
	const finder = new Element('div', { dataset: { plain: 'true', one: '#', other: '#' } })
		.on('input', field)
		.on('[role=status]', new Element('p'))
		.on('table', new Element('table', { hidden: true, tBodies: [body] }))
		.on('ul', new Element('ul'));
	const rows = [
		{
			cells: [
				{ textContent: 'Copied texts', firstElementChild: { href: '/features/android#clips' } },
				{ textContent: 'They stay at hand.' }
			],
			dataset: { find: 'clipboard history' }
		},
		{ cells: [{ textContent: 'Plain' }, { textContent: 'No link.' }] }
	];
	const document = new Element('document', {
		createElement: (tag) => (tag === 'tr' ? resultRow() : new Element(tag))
	})
		.on('.finder', finder)
		.on('main details', new Element('details').on('tbody tr', ...rows));
	run('find.js', { document });
	const found = async (text) => {
		field.value = text;
		await field.emit('input');
		await settle();
		return body.children.map((row) => row.children[0]);
	};
	const [linked, ...rest] = await found('history');
	assert.equal(rest.length, 0, 'found by a word the row does not show');
	assert.equal(linked.children[0].tagName, 'A');
	assert.equal(linked.children[0].href, '/features/android#clips');
	assert.equal(linked.children[0].textContent, 'Copied texts');
	const [bare] = await found('plain');
	assert.equal(bare.children.length, 0, 'a row without a link stays words');
	assert.equal(plain(bare.textContent), 'Plain');
}

/** The full text leaves out what is below a repeated page, never the page itself. */
async function fullTextSaysItOnce() {
	const { loadConfig } = await import('../site-seo/lib/config.js');
	const { buildLlmsFullTxt, buildLlmsTxt } = await import('../site-seo/lib/llms.js');
	const config = loadConfig();
	const [route] = config.llms.full_leaves_out;
	assert.match(route, /^\/\w+\/features$/, 'the product is filled in the path');
	const page = (path) => ({
		path,
		url: `https://ergopti.fr${path}`,
		title: `T ${path}`,
		description: 'D',
		indexable: true,
		noindex: false,
		scope: { type: 'element', tag: 'main', attrs: {}, children: [] }
	});
	const paths = ['', '/windows', '-more'].map((end) => route + end);
	const pages = [...paths, ...paths.map((path) => `/fr${path}`)].map(page);
	for (const locale of config.locales) {
		const text = buildLlmsFullTxt(config, pages, locale);
		const told = (path) => text.includes(`Source: https://ergopti.fr${locale.prefix}${path}\n`);
		assert.deepEqual(paths.map(told), [true, false, true], locale.code);
	}
	assert.ok(
		buildLlmsTxt(config, pages).includes(`${route}/windows)`),
		'llms.txt still leads there'
	);
}

/** A list that no language changes is whole in the default language, and named in the others. */
async function listsAreToldOnce() {
	const { loadConfig } = await import('../site-seo/lib/config.js');
	const { parseHtml } = await import('../site-seo/lib/html.js');
	const { buildLlmsFullTxt } = await import('../site-seo/lib/llms.js');
	const config = loadConfig();
	const [list] = config.llms.full_once;
	const scope = parseHtml('<p>teh becomes the</p>');
	const page = (path) => ({
		path,
		url: `${config.origin}${path}`,
		title: `T ${path}`,
		description: 'D',
		indexable: true,
		noindex: false,
		scope
	});
	const pages = [list, `${list}-more`].flatMap((path) => [page(path), page(`/fr${path}`)]);
	const told = (locale, own = pages) =>
		buildLlmsFullTxt(config, own, locale).split('teh becomes the').length - 1;
	for (const locale of config.locales) {
		const main = locale.code === config.default_locale;
		assert.equal(told(locale), main ? 2 : 1, locale.code);
		const text = buildLlmsFullTxt(config, pages, locale);
		assert.ok(text.includes(`Source: ${config.origin}${locale.prefix}${list}\n`), locale.code);
		assert.equal(text.includes(`see ${list} in [llms-full.txt](/llms-full.txt)`), !main);
	}
	const french = config.locales.find(({ code }) => code !== config.default_locale);
	assert.throws(
		() => told(french, [page(`/fr${list}`)]),
		/llms\.full_once: \S+ has no page in en/,
		'nothing is left out that no other text holds'
	);
}

Promise.all([finderKeepsLinks(), fullTextSaysItOnce(), listsAreToldOnce()])
	.then(() => console.log('User feature lists: finder and full text OK'))
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
