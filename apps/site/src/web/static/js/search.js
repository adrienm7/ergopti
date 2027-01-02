// apps/site/src/web/static/js/search.js

/**
 * ==============================================================================
 * MODULE: Site Search
 * DESCRIPTION:
 * Runs the search box of the page, in the search page or in the dialog of any
 * other, over the Pagefind index the build writes. The index is loaded at the
 * first search, and a page of results at a time.
 *
 * FEATURES & RATIONALE:
 * 1. Plain elements: results are links in a list, their count is a status a
 *    screen reader announces, and the focus never moves while typing.
 * 2. On the search page, the query is in the address, so a search can be
 *    linked and reloaded. So is its scope: the documentation alone when the box
 *    is ticked. In the dialog, the address stays the one of the page read.
 * 3. The arrows go from the field to the results and back.
 * 4. A failure is said on the page: the index is a file that can be blocked.
 * ==============================================================================
 */

const PAGE_SIZE = 10;
const TYPING_PAUSE_MS = 150;

const root = document.querySelector('search[data-index]');
const form = root.querySelector('form');
const input = root.querySelector('input');
const scope = root.querySelector('input[name=in]');
const status = root.querySelector('[role=status]');
const list = root.querySelector('ol');
const more = root.querySelector(':scope > button');
const words = root.dataset;
/** Whether the page is the search itself: its address then holds the query. */
const addressed = !root.closest('dialog');

let engine;
let found = [];
// Each search takes the next number; an answer to an older one is dropped.
let latest = 0;

/** The search engine, loaded once and told where the site starts (/dev/ on the development site). */
function load() {
	const index = new URL(words.index, document.baseURI);
	engine ??= import(index.href)
		.then(async (pagefind) => {
			await pagefind.options({ baseUrl: new URL('..', index).pathname });
			return pagefind;
		})
		.catch((error) => {
			// The next search tries to load the index again.
			engine = undefined;
			throw error;
		});
	return engine;
}

/**
 * Pagefind's excerpt as text with its marks, nothing else of its HTML.
 * @param {string} html The excerpt.
 * @returns {DocumentFragment} Text nodes and mark elements.
 */
function excerpt(html) {
	const parsed = new DOMParser().parseFromString(html, 'text/html');
	const fragment = document.createDocumentFragment();
	for (const node of parsed.body.childNodes) {
		if (node.nodeName !== 'MARK') fragment.append(node.textContent);
		else {
			const mark = document.createElement('mark');
			mark.textContent = node.textContent;
			fragment.append(mark);
		}
	}
	return fragment;
}

/** Add the next page of results; `focus` moves to its first link. */
async function show(search, focus) {
	const from = list.children.length;
	const pages = await Promise.all(found.slice(from, from + PAGE_SIZE).map((hit) => hit.data()));
	if (search !== latest) return;
	for (const page of pages) {
		const item = document.createElement('li');
		const link = document.createElement('a');
		const text = document.createElement('p');
		link.href = page.url.replace(/\.html$/, '');
		link.textContent = page.meta.title;
		text.append(excerpt(page.excerpt));
		item.append(link, text);
		list.append(item);
	}
	more.hidden = list.children.length >= found.length;
	if (focus) list.children[from]?.querySelector('a').focus();
}

/** What the status says of the results found. */
function summary() {
	const text = found.length === 0 ? words.none : found.length === 1 ? words.one : words.other;
	return text.replace('#', found.length);
}

/** Say that a search failed, unless a newer one has its own answer on the page. */
function fail(search, error) {
	console.error('[search] The index did not answer:', error);
	if (search !== latest) return;
	// The next search tries to load the index again.
	engine = undefined;
	status.textContent = words.failed;
}

/** Keep the query and its scope in the address of the search page. */
function keepAddress(query) {
	const address = new URL(location.href);
	if (query) address.searchParams.set('q', query);
	else address.searchParams.delete('q');
	if (scope.checked) address.searchParams.set(scope.name, scope.value);
	else address.searchParams.delete(scope.name);
	history.replaceState(null, '', address);
}

/** Search what the field holds. */
async function run() {
	const search = ++latest;
	const query = input.value.trim();
	if (addressed) keepAddress(query);
	try {
		const filters = scope.checked ? { section: scope.value } : {};
		const results = query ? (await (await load()).search(query, { filters })).results : [];
		if (search !== latest) return;
		found = results;
		list.replaceChildren();
		more.hidden = true;
		status.textContent = query ? summary() : '';
		await show(search, false);
	} catch (error) {
		fail(search, error);
	}
}

/** The search whose next results are on their way. */
let adding;

/** Add the next results; after a failure the button stays, and asks for them again. */
async function showMore() {
	const search = latest;
	// A second press while they load would add the same results again.
	if (adding === search) return;
	adding = search;
	try {
		await show(search, true);
		if (search === latest && status.textContent === words.failed) status.textContent = summary();
	} catch (error) {
		fail(search, error);
	} finally {
		if (adding === search) adding = undefined;
	}
}

let pause;
input.addEventListener('input', () => {
	clearTimeout(pause);
	pause = setTimeout(run, TYPING_PAUSE_MS);
});
scope.addEventListener('change', run);
form.addEventListener('submit', (event) => {
	event.preventDefault();
	clearTimeout(pause);
	run();
});
more.addEventListener('click', showMore);

const STEPS = { ArrowDown: 1, ArrowUp: -1 };

// From the field down to the first result, then from one to the next.
root.addEventListener('keydown', (event) => {
	const step = STEPS[event.key];
	const stops = [input, ...list.querySelectorAll('a')];
	const from = stops.indexOf(event.target);
	const to = stops[from + step];
	// A field with nothing above it, the last result: the key keeps its own use.
	if (from === -1 || !to) return;
	event.preventDefault();
	to.focus();
});

if (addressed) {
	const { searchParams } = new URL(location.href);
	// What the visitor typed or ticked while this file loaded wins over the address.
	input.value ||= searchParams.get('q') ?? '';
	scope.checked ||= searchParams.get(scope.name) === scope.value;
}
// The query of the address, or what was typed while this file loaded.
if (input.value) run();
