// tools/test/svelte-site/fixes/site-stale-search-failure.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Stale Search Failure
 * DESCRIPTION:
 * A search that fails after a newer one has answered says nothing on the page:
 * the search page and the entry finder both keep what the newer one wrote
 * (site-stale-search-failure).
 *
 * FEATURES & RATIONALE:
 * 1. A failed load is asked for again by the next search, even when the search
 *    that met the failure was no longer the latest.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, settle, run, check } = require('../support/site-static-page.cjs');

/** A promise with its two ends. */
function deferred() {
	const made = {};
	made.promise = new Promise((resolve, reject) => Object.assign(made, { resolve, reject }));
	return made;
}

/** The search page, its index loaded by `load` and asked by `search`. */
function searchPage({ load = async () => {}, search }) {
	const form = new Element('form');
	const input = new Element('input', { value: '' });
	const status = new Element('p');
	const list = new Element('ol');
	const dataset = { index: 'pagefind.js', none: 'none', one: 'one', other: '#', failed: 'failed' };
	const root = new Element('search', {
		closest: () => null,
		dataset
	})
		.on('form', form)
		.on('input', input)
		.on('input[name=in]', new Element('input', { name: 'in', value: 'docs', checked: false }))
		.on('[role=status]', status)
		.on('ol', list)
		.on(':scope > button', new Element('button', { hidden: true }));
	const document = new Element('document', { baseURI: 'https://s.test/search/' }).on(
		'search[data-index]',
		root
	);
	const script = run('search.js', {
		document,
		location: { href: 'https://s.test/search/' },
		history: { replaceState() {} },
		clearTimeout,
		__import: async () => {
			await load();
			return {
				options: async () => {},
				search: async (query) => ({ results: await search(query) })
			};
		}
	});
	const ask = async (query) => {
		input.value = query;
		await form.emit('submit', { preventDefault() {} });
		await settle();
	};
	return { ask, status, errors: script.errors };
}

/** The entry finder over a file answered by `fetch`. */
function finderPage(fetch) {
	const field = new Element('input', { value: '' });
	const status = new Element('p');
	const row = () => {
		const made = new Element('tr');
		made.insertCell = () => {
			const cell = new Element('td');
			made.append(cell);
			return cell;
		};
		return made;
	};
	const dataset = {
		source: '/all.json',
		plain: 'plain',
		none: 'none',
		one: 'one',
		other: '#',
		failed: 'failed'
	};
	const finder = new Element('div', { dataset })
		.on('input', field)
		.on('[role=status]', status)
		.on('table', new Element('table', { tBodies: [new Element('tbody')] }))
		.on('ul', new Element('ul'));
	const document = new Element('document', {
		createElement: (tag) => (tag === 'tr' ? row() : new Element(tag))
	}).on('.finder', finder);
	const script = run('find.js', { document, fetch });
	const ask = async (query) => {
		field.value = query;
		field.emit('input');
		await settle();
	};
	return { ask, status, errors: script.errors };
}

check(async () => {
	// The older of two searches fails last.
	const answers = {};
	const raced = searchPage({ search: (query) => (answers[query] = deferred()).promise });
	await raced.ask('old');
	await raced.ask('new');
	answers.new.resolve([]);
	await settle();
	assert.equal(raced.status.textContent, 'none');
	answers.old.reject(new Error('cut'));
	await settle();
	assert.equal(raced.status.textContent, 'none', 'the newer answer stays');
	assert.equal(raced.errors[0][1].message, 'cut', 'the failure is still logged');

	// The latest search still says its own failure.
	await raced.ask('last');
	answers.last.reject(new Error('cut'));
	await settle();
	assert.equal(raced.status.textContent, 'failed');

	// The field is emptied while the index loads, and the load fails.
	const loads = [];
	const emptied = searchPage({
		load: () => loads[loads.push(deferred()) - 1].promise,
		search: async () => []
	});
	await emptied.ask('a');
	await emptied.ask('');
	loads[0].reject(new Error('blocked'));
	await settle();
	assert.equal(emptied.status.textContent, '', 'an emptied field has no failure to say');
	emptied.ask('b');
	await settle();
	assert.equal(loads.length, 2, 'the next search loads the index again');
	loads[1].resolve();
	await settle();
	assert.equal(emptied.status.textContent, 'none');

	// The same on the entry finder.
	const files = [];
	const finder = finderPage(() => files[files.push(deferred()) - 1].promise);
	await finder.ask('a');
	await finder.ask('');
	files[0].reject(new Error('cut'));
	await settle();
	assert.equal(finder.status.textContent, '');
	assert.equal(finder.errors[0][1].message, 'cut');
	await finder.ask('a');
	assert.equal(files.length, 2, 'the next letter asks for the file again');
	files[1].reject(new Error('cut'));
	await settle();
	assert.equal(finder.status.textContent, 'failed');
	await finder.ask('a');
	files[2].resolve({ ok: true, json: async () => [['abc', 'written']] });
	await settle();
	assert.equal(finder.status.textContent, 'one');
});
