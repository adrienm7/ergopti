// tools/test/svelte-site/static/site-static-search.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Search Page Test
 * DESCRIPTION:
 * Behavior of the page script search.js with a stand-in Pagefind index and clock.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, plain, settle, run, check } = require('../support/site-static-page.cjs');

/** A result list item answers for its link. */
function element(tag, focused) {
	const made = new Element(tag);
	if (tag === 'li')
		made.querySelector = (selector) =>
			made.children.find((child) => child.tagName === selector.toUpperCase());
	if (tag === 'a') made.focus = () => focused.push(made.href);
	return made;
}

/** The stand-in elements of the search page, and the list of the links given the focus. */
function searchPage(dialog) {
	const form = new Element('form');
	const input = new Element('input', { value: 'untouched' });
	const scope = new Element('input', { name: 'in', value: 'docs', checked: false });
	const status = new Element('p', { text: 'before' });
	const list = new Element('ol');
	const more = new Element('button', { hidden: true });
	const root = new Element('search', {
		closest: (selector) => (dialog && selector === 'dialog' ? {} : null),
		dataset: {
			index: '../pagefind/pagefind.js',
			none: 'no #',
			one: '# result',
			other: '# results',
			failed: 'failed'
		}
	})
		.on('form', form)
		.on('input', input)
		.on('input[name=in]', scope)
		.on('[role=status]', status)
		.on('ol', list)
		.on(':scope > button', more);
	const focused = [];
	const document = new Element('document', {
		baseURI: 'https://s.test/dev/search/',
		createElement: (tag) => element(tag, focused),
		createDocumentFragment: () => new Element('fragment')
	}).on('search[data-index]', root);
	return { form, input, scope, status, list, more, focused, document, root };
}

/** A parser of the stand-in excerpts, which notes the type it is asked for. */
const parserNoting = (parsed) =>
	class {
		parseFromString(html, type) {
			parsed.push(type);
			const childNodes = JSON.parse(html).map(([nodeName, textContent]) => ({
				nodeName,
				textContent
			}));
			return { body: { childNodes } };
		}
	};

/** The search page at `href`, with an index answering `search`. */
function page({
	href = 'https://s.test/dev/search/',
	search,
	failImports = 0,
	dialog,
	typed
} = {}) {
	const { form, input, scope, status, list, more, focused, document, root } = searchPage(dialog);
	if (typed !== undefined) input.value = typed;
	const parsed = [];
	const timers = new Map();
	let timer = 0;
	const addresses = [];
	const imports = [];
	const options = [];
	const queries = [];
	const filters = [];
	const location = { href };
	const script = run('search.js', {
		document,
		location,
		DOMParser: parserNoting(parsed),
		history: { replaceState: (state, title, url) => addresses.push([state, title, url.href]) },
		setTimeout: (task, delay) => {
			timers.set(++timer, { task, delay });
			return timer;
		},
		clearTimeout: (id) => timers.delete(id),
		__import: async (url) => {
			imports.push(url);
			if (imports.length <= failImports) throw new Error('blocked');
			return {
				options: async (value) => options.push(plain(value)),
				search: async (query, asked) => {
					queries.push(query);
					filters.push(plain(asked));
					return { results: await search(query) };
				}
			};
		}
	});
	const submit = async () => {
		let prevented = 0;
		await form.emit('submit', { preventDefault: () => prevented++ });
		await settle();
		assert.equal(prevented, 1);
	};
	const links = () =>
		list.children.map((item) => [item.children[0].href, item.children[0].textContent]);
	return {
		root,
		input,
		scope,
		filters,
		status,
		list,
		more,
		focused,
		parsed,
		timers,
		addresses,
		imports,
		options,
		queries,
		submit,
		links,
		errors: script.errors
	};
}

/** `count` hits, numbered from zero. */
const hits = (count) =>
	Array.from({ length: count }, (_, at) => ({
		data: async () => ({
			url: `/p${at}.html`,
			meta: { title: `Page ${at}` },
			excerpt: JSON.stringify([
				['#text', 'before '],
				['MARK', 'hit'],
				['B', ' after']
			])
		})
	}));

/** The query of the address, or nothing. */
async function loadsTheAddressQuery() {
	// No query in the address: nothing is loaded.
	const idle = page({ search: () => hits(1) });
	await settle();
	assert.equal(idle.input.value, '');
	assert.equal(idle.imports.length, 0);
	assert.equal(idle.addresses.length, 0);
	assert.equal(idle.status.textContent, 'before');

	// The query of the address runs at once.
	const linked = page({ href: 'https://s.test/dev/search/?q=key', search: () => hits(1) });
	await settle();
	assert.equal(linked.input.value, 'key');
	assert.deepEqual(linked.imports, ['https://s.test/dev/pagefind/pagefind.js']);
	assert.deepEqual(linked.options, [{ baseUrl: '/dev/' }]);
	assert.deepEqual(linked.queries, ['key']);
	assert.deepEqual(linked.addresses, [[null, '', 'https://s.test/dev/search/?q=key']]);
	assert.equal(linked.status.textContent, '1 result');
	assert.deepEqual(linked.links(), [['/p0', 'Page 0']]);
	const [link, text] = linked.list.children[0].children;
	assert.equal(link.tagName, 'A');
	assert.equal(text.tagName, 'P');
	assert.equal(linked.list.children[0].tagName, 'LI');
	const fragment = text.children[0];
	assert.equal(fragment.children[0], 'before ');
	assert.equal(fragment.children[1].tagName, 'MARK');
	assert.equal(fragment.children[1].textContent, 'hit');
	assert.equal(fragment.children[2], ' after');
	assert.deepEqual(linked.parsed, ['text/html']);
	assert.equal(linked.more.hidden, true);
	assert.deepEqual(linked.focused, []);
}

/** Typing, paging, submitting and emptying. */
async function typesAndPages() {
	// Typing waits for a pause; each letter restarts it.
	const typed = page({ search: (query) => hits(query === 'none' ? 0 : 25) });
	typed.input.value = '  ab ';
	await typed.input.emit('input');
	await typed.input.emit('input');
	assert.equal(typed.timers.size, 1);
	const [{ task, delay }] = typed.timers.values();
	assert.equal(delay, 150);
	assert.equal(typed.queries.length, 0);
	task();
	await settle();
	assert.deepEqual(typed.queries, ['ab']);
	assert.equal(typed.status.textContent, '25 results');
	assert.equal(typed.list.children.length, 10);
	assert.equal(typed.more.hidden, false);
	assert.deepEqual(typed.focused, []);
	assert.equal(typed.addresses[0][2], 'https://s.test/dev/search/?q=ab');

	// A page of results at a time, the focus on the first new one.
	await typed.more.emit('click');
	await settle();
	assert.equal(typed.list.children.length, 20);
	assert.equal(typed.more.hidden, false);
	assert.deepEqual(typed.focused, ['/p10']);
	await typed.more.emit('click');
	await settle();
	assert.equal(typed.list.children.length, 25);
	assert.equal(typed.more.hidden, true);
	assert.deepEqual(typed.focused, ['/p10', '/p20']);
	assert.equal(typed.links()[24][1], 'Page 24');
	await typed.more.emit('click');
	await settle();
	assert.equal(typed.list.children.length, 25);
	assert.deepEqual(typed.focused, ['/p10', '/p20']);

	// Submit searches at once and drops the pending pause; the index loads once.
	typed.input.value = 'none';
	await typed.input.emit('input');
	await typed.submit();
	assert.equal(typed.timers.size, 0);
	assert.equal(typed.status.textContent, 'no 0');
	assert.equal(typed.list.children.length, 0);
	assert.equal(typed.more.hidden, true);
	assert.equal(typed.imports.length, 1);

	// An emptied field clears the address, the status and the list without a search.
	typed.input.value = 'ab';
	await typed.submit();
	typed.input.value = '   ';
	await typed.submit();
	assert.equal(typed.status.textContent, '');
	assert.equal(typed.list.children.length, 0);
	assert.equal(typed.more.hidden, true);
	assert.deepEqual(typed.queries, ['ab', 'none', 'ab']);

	const emptied = page({ href: 'https://s.test/dev/search/?q=old&l=fr', search: () => hits(0) });
	await settle();
	emptied.input.value = '';
	await emptied.submit();
	assert.equal(emptied.addresses.at(-1)[2], 'https://s.test/dev/search/?l=fr');
}

/** A full page, a blocked index and a last .html. */
async function limitsAndFailures() {
	// Exactly one page of results needs no button.
	const exact = page({ href: 'https://s.test/?q=x', search: () => hits(10) });
	await settle();
	assert.equal(exact.list.children.length, 10);
	assert.equal(exact.more.hidden, true);

	// An index that does not answer is said, and loaded again by the next search.
	const blocked = page({ search: () => hits(1), failImports: 1 });
	blocked.input.value = 'a';
	await blocked.submit();
	assert.equal(blocked.status.textContent, 'failed');
	assert.equal(blocked.errors[0][0], '[search] The index did not answer:');
	assert.equal(blocked.errors[0][1].message, 'blocked');
	await blocked.submit();
	assert.equal(blocked.imports.length, 2);
	assert.equal(blocked.status.textContent, '1 result');

	// Only a final .html leaves the address of a result.
	const odd = page({
		href: 'https://s.test/?q=x',
		search: () => [
			{ data: async () => ({ url: '/a.html/b', meta: { title: 't' }, excerpt: '[]' }) }
		]
	});
	await settle();
	assert.equal(odd.links()[0][0], '/a.html/b');
}

/** Answers that a newer search makes stale. */
async function dropsStaleAnswers() {
	// An answer to an older search is dropped, whether results or pages.
	const releases = [];
	const raced = page({ search: () => new Promise((resolve) => releases.push(resolve)) });
	raced.input.value = 'old';
	await raced.submit();
	raced.input.value = 'new';
	await raced.submit();
	releases[1](hits(1));
	await settle();
	releases[0](hits(0));
	await settle();
	assert.equal(raced.status.textContent, '1 result');
	assert.equal(raced.list.children.length, 1);

	const pages = [];
	const late = page({
		search: (query) =>
			query === 'old' ? [{ data: () => new Promise((resolve) => pages.push(resolve)) }] : hits(0)
	});
	late.input.value = 'old';
	await late.submit();
	late.input.value = 'new';
	await late.submit();
	pages[0]({ url: '/late', meta: { title: 'late' }, excerpt: '[]' });
	await settle();
	assert.equal(late.list.children.length, 0);
	assert.equal(late.status.textContent, 'no 0');

	// A new search hides the button of the former one while its pages load.
	const slow = page({
		search: (query) => (query === 'slow' ? [{ data: () => new Promise(() => {}) }] : hits(11))
	});
	slow.input.value = 'many';
	await slow.submit();
	assert.equal(slow.more.hidden, false);
	slow.input.value = 'slow';
	await slow.submit();
	assert.equal(slow.more.hidden, true);
}

/** The documentation alone, kept in the address. */
async function searchesDocumentationAlone() {
	const whole = page({ href: 'https://s.test/?q=x', search: () => hits(1) });
	await settle();
	assert.equal(whole.scope.checked, false);
	assert.deepEqual(whole.filters, [{ filters: {} }]);

	const linked = page({ href: 'https://s.test/?q=x&in=docs', search: () => hits(1) });
	await settle();
	assert.equal(linked.scope.checked, true);
	assert.deepEqual(linked.filters, [{ filters: { section: 'docs' } }]);
	assert.equal(linked.addresses[0][2], 'https://s.test/?q=x&in=docs');

	// Another value of the address does not tick the box.
	const other = page({ href: 'https://s.test/?q=x&in=all', search: () => hits(1) });
	await settle();
	assert.equal(other.scope.checked, false);
	assert.equal(other.addresses[0][2], 'https://s.test/?q=x');

	// Ticking or clearing the box searches at once.
	linked.scope.checked = false;
	await linked.scope.emit('change');
	await settle();
	assert.deepEqual(linked.filters.at(-1), { filters: {} });
	assert.equal(linked.addresses.at(-1)[2], 'https://s.test/?q=x');
}

/** Next results that do not come, then do. */
async function asksAgainForNextResults() {
	let broken = true;
	const all = hits(15).map((hit, at) => ({
		data: async () => {
			if (at >= 10 && broken) throw new Error('lost');
			return hit.data();
		}
	}));
	const made = page({ href: 'https://s.test/?q=x', search: () => all });
	await settle();
	await made.more.emit('click');
	await settle();
	assert.equal(made.list.children.length, 10);
	assert.equal(made.status.textContent, 'failed');
	assert.equal(made.more.hidden, false, 'the button stays');
	assert.equal(made.errors[0][1].message, 'lost');
	broken = false;
	await made.more.emit('click');
	await settle();
	assert.equal(made.list.children.length, 15);
	assert.equal(made.status.textContent, '15 results', 'the failure is no longer said');
}

/** What an older search does late leaves the newer one's answer alone. */
async function leavesTheNewerSearchAlone() {
	// An older search that fails late says nothing.
	const held = [];
	const raced = page({
		search: (query) =>
			query === 'old' ? new Promise((resolve, reject) => held.push(reject)) : hits(1)
	});
	raced.input.value = 'old';
	await raced.submit();
	raced.input.value = 'new';
	await raced.submit();
	held[0](new Error('late'));
	await settle();
	assert.equal(raced.status.textContent, '1 result');

	// The next results of an older search, late, neither change the status nor free
	// the button of the newer one while its own results are on the way.
	const waiting = [];
	const slowPage = (name) => (hit, at) => ({
		data: () =>
			at < 10 ? hit.data() : new Promise((resolve) => waiting.push({ name, at, resolve, hit }))
	});
	const paged = page({ search: (query) => hits(21).map(slowPage(query)) });
	const answer = async (name) => {
		for (const each of waiting.filter((one) => one.name === name)) {
			waiting.splice(waiting.indexOf(each), 1);
			each.resolve(await each.hit.data());
		}
		await settle();
	};
	paged.input.value = 'one';
	await paged.submit();
	const older = paged.more.emit('click');
	await settle();
	paged.input.value = 'two';
	await paged.submit();
	const newer = paged.more.emit('click');
	await settle();
	paged.status.textContent = 'failed';
	await answer('one');
	await older;
	assert.equal(paged.status.textContent, 'failed', 'an older search restores no status');
	const again = paged.more.emit('click');
	await settle();
	assert.equal(waiting.length, 10, 'a second press of the newer search asks nothing');
	await answer('two');
	await Promise.all([newer, again]);
	assert.equal(paged.list.children.length, 20);
}

/** In a dialog, the address stays the page's, and what was typed early is searched. */
async function searchesOverAPage() {
	const made = page({
		dialog: true,
		typed: 'early',
		href: 'https://s.test/?q=other',
		search: () => hits(1)
	});
	await settle();
	assert.deepEqual(made.queries, ['early']);
	assert.deepEqual(made.addresses, []);
	const quiet = page({ dialog: true, typed: '', href: 'https://s.test/?q=other' });
	await settle();
	assert.deepEqual(quiet.queries, [], "the page's own query is not the search's");
}

/** The arrows go from the field to the results, and stop at both ends. */
async function followsTheArrows() {
	const made = page({ href: 'https://s.test/?q=x', search: () => hits(2) });
	await settle();
	const [first, last] = made.list.children.map((item) => item.children[0]);
	made.list.on('a', first, last);
	made.input.focus = () => made.focused.push('field');
	const press = async (key, target) => {
		let prevented = false;
		made.focused.length = 0;
		await made.root.emit('keydown', { key, target, preventDefault: () => (prevented = true) });
		return [...made.focused, prevented];
	};
	assert.deepEqual(await press('ArrowDown', made.input), ['/p0', true]);
	assert.deepEqual(await press('ArrowDown', first), ['/p1', true]);
	assert.deepEqual(await press('ArrowUp', last), ['/p0', true]);
	assert.deepEqual(await press('ArrowUp', first), ['field', true]);
	assert.deepEqual(await press('ArrowDown', last), [false]);
	assert.deepEqual(await press('ArrowUp', made.input), [false]);
	assert.deepEqual(await press('a', first), [false]);
	assert.deepEqual(await press('ArrowDown', made.scope), [false]);
}

check(async () => {
	await searchesOverAPage();
	await followsTheArrows();
	await leavesTheNewerSearchAlone();
	await searchesDocumentationAlone();
	await asksAgainForNextResults();
	await loadsTheAddressQuery();
	await typesAndPages();
	await limitsAndFailures();
	await dropsStaleAnswers();
});
