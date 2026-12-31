// tools/test/svelte-site/support/site-search-page.cjs

/**
 * ==============================================================================
 * MODULE: Search Page Stand-In
 * DESCRIPTION:
 * The search page of the site with search.js on it, opened on a query whose
 * index answers with the given results.
 * ==============================================================================
 */

'use strict';

const { Element, settle, run } = require('./site-static-page.cjs');

/**
 * @param {Array<{data: function(): Promise<object>}>} hits The results of every search.
 * @param {function(string, Element): void} [made] Told of each element the script creates.
 * @returns {Promise<object>} The page's elements, once the first search has answered.
 */
async function openSearch(hits, made = () => {}) {
	const form = new Element('form');
	const input = new Element('input');
	const scope = new Element('input', { name: 'in', value: 'docs', checked: false });
	const status = new Element('p');
	const list = new Element('ol');
	const more = new Element('button', { hidden: true });
	const dataset = { index: 'p.js', none: 'none', one: 'one', other: '# found', failed: 'failed' };
	const root = new Element('search', { dataset, closest: () => null })
		.on('form', form)
		.on('input', input)
		.on('input[name=in]', scope)
		.on('[role=status]', status)
		.on('ol', list)
		.on(':scope > button', more);
	const document = new Element('document', {
		baseURI: 'https://s.test/',
		createElement: (tag) => {
			const element = new Element(tag);
			made(tag, element);
			return element;
		},
		createDocumentFragment: () => new Element('fragment')
	}).on('search[data-index]', root);
	const script = run('search.js', {
		document,
		location: { href: 'https://s.test/?q=a' },
		history: { replaceState() {} },
		clearTimeout,
		DOMParser: class {
			parseFromString() {
				return { body: { childNodes: [] } };
			}
		},
		__import: async () => ({ options: async () => {}, search: async () => ({ results: hits }) })
	});
	await settle();
	return { form, input, status, list, more, errors: script.errors };
}

module.exports = { openSearch };
