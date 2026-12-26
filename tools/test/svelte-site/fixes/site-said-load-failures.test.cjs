// tools/test/svelte-site/fixes/site-said-load-failures.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Said Load Failures
 * DESCRIPTION:
 * A page of results or the reading settings that do not load are said on the
 * page and in the console, never left as an unhandled rejection
 * (site-said-load-failures).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, settle, run, check } = require('../support/site-static-page.cjs');

/** The rejections nobody handled, instead of the crash check() makes of them. */
const unhandled = [];

/** The search page showing the first of `hits`. */
async function searchPage(hits) {
	const status = new Element('p');
	const list = new Element('ol');
	const more = new Element('button', { hidden: true });
	const form = new Element('form');
	const input = new Element('input');
	const focused = [];
	const dataset = { index: 'p.js', none: 'none', one: 'one', other: '# found', failed: 'failed' };
	const root = new Element('search', { dataset })
		.on('form', form)
		.on('input', input)
		.on('input[name=in]', new Element('input', { name: 'in', value: 'docs', checked: false }))
		.on('[role=status]', status)
		.on('ol', list)
		.on(':scope > button', more);
	const document = new Element('document', {
		baseURI: 'https://s.test/',
		createElement: (tag) => {
			const made = new Element(tag);
			if (tag === 'li') made.querySelector = () => made.children[0];
			if (tag === 'a') made.focus = () => focused.push(made.href);
			return made;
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
	const next = async () => {
		more.emit('click').catch((error) => unhandled.push(error));
		await settle();
	};
	const ask = async () => {
		form.emit('submit', { preventDefault() {} });
		await settle();
	};
	return { status, list, more, focused, next, ask, errors: script.errors };
}

/** A page with site.js on it, whose reading settings do not load. */
function sitePage(attributes = []) {
	const auto = { value: 'auto' };
	const themes = new Element('fieldset', { dataset: { theme: 'theme' } }).on('input', auto);
	themes.querySelector = (selector) => (selector === 'input' ? auto : null);
	const form = new Element('form', { elements: [] });
	const status = new Element('p');
	const dialog = new Element('dialog', {
		dataset: {
			owner: '/a11y.js',
			storage: 'a11y',
			prefix: 'data-a11y-',
			refused: 'refused',
			missing: 'missing'
		}
	})
		.on('form', form)
		.on('[role=status]', status);
	const document = new Element('document', {
		documentElement: new Element('html', { getAttributeNames: () => attributes }),
		head: { append: (script) => setImmediate(() => script.onerror()) },
		createElement: (tag) => new Element(tag)
	})
		.on('.themes', themes)
		.on('.settings', dialog)
		.on('.settings-button', new Element('button'))
		.on('.language', new Element('details'));
	const script = run('site.js', {
		window: {},
		document,
		localStorage: { getItem: () => null },
		location: { hash: '' },
		matchMedia: () => ({ matches: true }),
		FormData: class {
			*[Symbol.iterator]() {}
		}
	});
	return { form, status, window: script.window, errors: script.errors };
}

check(async () => {
	process.removeAllListeners('unhandledRejection');
	process.on('unhandledRejection', (error) => unhandled.push(error));

	// The second page of results is cut once, then comes.
	let cut = true;
	const hits = Array.from({ length: 12 }, (_, at) => ({
		data: async () => {
			if (at >= 10 && cut) throw new Error('cut');
			return { url: `/p${at}`, meta: { title: `P${at}` }, excerpt: '' };
		}
	}));
	const search = await searchPage(hits);
	assert.equal(search.status.textContent, '12 found');
	await search.next();
	assert.deepEqual(unhandled, []);
	assert.equal(search.status.textContent, 'failed');
	assert.equal(search.errors[0][1].message, 'cut');
	assert.equal(search.list.children.length, 10, 'the results already shown stay');
	assert.equal(search.more.hidden, false, 'the button asks again');
	cut = false;
	await search.next();
	assert.equal(search.list.children.length, 12);
	assert.equal(search.status.textContent, '12 found', 'the failure is no longer said');
	assert.deepEqual(search.focused, ['/p10']);

	// A page of results cut after a newer search is not said over it.
	const cuts = [];
	const late = await searchPage([
		...hits.slice(0, 10),
		{ data: () => new Promise((resolve, reject) => cuts.push(reject)) }
	]);
	await late.next();
	await late.ask();
	cuts[0](new Error('late'));
	await settle();
	assert.equal(late.errors[0][1].message, 'late');
	assert.equal(late.status.textContent, '11 found');

	// Every way the site asks for the reading settings outside the button.
	const asks = {
		'another tab': (page) => page.window.emit('storage', { key: 'a11y' }),
		'the Back button': (page) => page.window.emit('pageshow', { persisted: true }),
		'a changed setting': (page) => page.form.emit('change'),
		'a reset': (page) => page.form.emit('reset')
	};
	for (const [name, ask] of Object.entries(asks)) {
		const page = sitePage();
		await settle();
		assert.equal(page.status.textContent, '', name);
		ask(page).catch((error) => unhandled.push(error));
		await settle();
		assert.deepEqual(unhandled, [], name);
		assert.equal(page.status.textContent, 'missing', name);
		assert.equal(page.errors.length, 1, name);
		assert.match(page.errors[0][0].message, /did not load/, name);
	}
	const opened = sitePage(['data-a11y-size']);
	await settle();
	assert.deepEqual(unhandled, [], 'a page opened with kept settings');
	assert.equal(opened.status.textContent, 'missing');
	assert.equal(opened.errors.length, 1);
});
