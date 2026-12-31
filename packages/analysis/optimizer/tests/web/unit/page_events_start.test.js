// packages/analysis/optimizer/tests/web/unit/page_events_start.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Start and Host Corpora Tests
 * DESCRIPTION:
 * The corpora the app gives the Optimiser, the frame that follows the page's
 * height, and the ways the page starts: on the site, in the app's window, on a
 * browser that watches no size, and from a script without an address.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, openPage, said } = require('./support/optimizer_page.js');
const { storedKeys } = require('./support/stored_keys.js');

const ORIGIN = 'http://studio.test';
// More turns of the page than its opening takes.
const OPENING_TURNS = 50;
// The names of what the page and the Studio store, read from a page that writes them.
let keys;
test.before(async () => {
	keys = await storedKeys();
});

const kept = (page) => page.local.json(keys.choices);

// ====================================
// ======= 1/ Corpora of the app ======
// ====================================

/** The corpora of the host in the list, before the reader's own text. */
const hosted = (page) => {
	const [group] = page.$('lo-corpus').children;
	const own = group.children.map((option) => [option.value, option.textContent]);
	return own.slice(
		0,
		own.findIndex(([id]) => id === 'custom')
	);
};

test('the corpora of the host come first, one entry each, chosen only when it says so', async () => {
	const page = openPage({ workers: true, threads: 2 });
	const tables = (text) => page.E.ngramsFromText(text);
	page.api.setCorpus({ id: 'mails', title: 'Mails', tables: tables('un mail') });
	page.api.setCorpus({ id: 'notes', title: 'Notes', tables: tables('une note') });
	assert.deepEqual(hosted(page), [
		['notes', 'Notes'],
		['mails', 'Mails']
	]);
	assert.equal(page.$('lo-corpus').value, 'fr_swann');

	const longer = tables(TEXT);
	page.api.setCorpus({ id: 'notes', title: 'All notes', tables: longer, default: true });
	page.api.setCorpus({ id: 'mails', title: 'All mails', tables: longer });
	assert.deepEqual(hosted(page), [
		['notes', 'All notes'],
		['mails', 'All mails']
	]);
	assert.equal(kept(page).corpus, 'notes');
	page.$('lo-run').click();
	await page.clock.advance(1);
	assert.deepEqual(page.workers[0].sent[0].request.tables, JSON.parse(JSON.stringify(longer)));

	assert.throws(() => page.api.setCorpus({ id: 'bad', title: 'Bad', tables: {} }), {
		message: 'layout_analysis: n-grams need chars and bigrams'
	});
	assert.equal(hosted(page).length, 2);
});

test('the typing the app counted is the default corpus, before and after the page opens', () => {
	const send = (page, text) =>
		page.document.dispatchEvent({ type: 'studio-ngrams', detail: page.E.ngramsFromText(text) });
	const mineFirst = [['my_typing', said('layout_analysis.corpus.my_typing')]];

	const late = openPage({ mount: false });
	send(late, TEXT);
	late.window.LAYOUT_OPTIMIZER_PAGE.mount(late.root);
	assert.deepEqual(hosted(late), mineFirst);
	assert.equal(late.$('lo-corpus').value, 'my_typing');

	change(late.$('lo-corpus'), 'fr_swann');
	send(late, `${TEXT} Encore.`);
	assert.deepEqual(hosted(late), mineFirst);
	assert.equal(late.$('lo-corpus').value, 'my_typing');
});

// ====================================
// ======= 2/ Frame and start =========
// ====================================

/** The heights a frame was told, each in the message the site listens to. */
const heights = (page) =>
	page.posted.map(({ message, origin }) => {
		assert.match(message.type, /-layout-optimizer:height$/);
		assert.equal(origin, ORIGIN);
		return message.height;
	});

/** Waits for the page of the site, which opens in several tasks. */
async function opened(page) {
	for (let turn = 0; turn < OPENING_TURNS && page.observers.length < 2; turn++)
		await new Promise((resolve) => setTimeout(resolve));
	assert.equal(page.observers.length, 2, 'the page is whole');
}

test('the page of the site starts in its own element and tells its frame how high it is', async () => {
	const page = openPage({ mount: false, framed: true });
	const main = page.document.createElement('main');
	main.id = 'layout-optimizer';
	page.document.body.append(main);
	page.document.documentElement.scrollHeight = 700;
	page.document.dispatchEvent({ type: 'DOMContentLoaded' });
	assert.equal(main.querySelector('#lo-start').value, '', 'the page opens in several tasks');
	// Its strings land between two of them: they are written once it is whole.
	page.document.dispatchEvent({ type: 'i18n:applied' });
	await opened(page);
	assert.equal(main.querySelector('#lo-start').value, 'azerty');
	// A browser calls an observer once at first, when the page is laid out.
	const observer = page.observers.find(({ node }) => node === page.document.body);
	observer.callback();
	assert.deepEqual(heights(page), [700]);

	page.document.documentElement.scrollHeight = 900;
	observer.callback();
	assert.deepEqual(heights(page), [700, 900]);
});

test('a script that runs after the page has loaded starts at once', () => {
	const page = openPage({
		mount: false,
		before({ document }) {
			document.readyState = 'complete';
			const main = document.createElement('main');
			main.id = 'layout-optimizer';
			document.body.append(main);
		}
	});
	assert.notEqual(page.document.getElementById('lo-start'), null);
});

test('a window without the element of the site opens nothing until its host mounts the page', () => {
	const page = openPage({ mount: false });
	page.document.dispatchEvent({ type: 'DOMContentLoaded' });
	assert.equal(page.document.getElementById('lo-start'), null);
	page.window.LAYOUT_OPTIMIZER_PAGE.mount(page.root);
	assert.equal(page.$('lo-start').value, 'azerty');
});

test('a frame that did not ask for the height is told nothing, nor is a page alone', () => {
	assert.deepEqual(openPage({ framed: true }).posted, []);
	const alone = openPage({ reportHeight: true });
	assert.equal(alone.observers.length, 1);
});

test('a browser that cannot watch a size opens the page and says its height once', () => {
	const page = openPage({
		framed: true,
		reportHeight: true,
		before(window) {
			window.ResizeObserver = undefined;
		}
	});
	assert.equal(page.$('lo-start').value, 'azerty');
	assert.deepEqual(heights(page), [0]);
});

// ====================================
// ======= 3/ Addresses ===============
// ====================================

test('the other pages are found from the script, wherever the page that holds it is', () => {
	const page = openPage({
		before({ location }) {
			location.href = `${ORIGIN}/index.html`;
		}
	});
	page.$('lo-settings-edit').click();
	assert.equal(page.window.location.href, `${ORIGIN}/ui/layout_analysis/index.html`);
});

test('a script without an address runs the search on the page and starts from its address', async () => {
	const page = openPage({
		workers: true,
		before({ document }) {
			Object.defineProperty(document, 'currentScript', { get: () => null, set() {} });
		}
	});
	change(page.$('lo-iterations'), '10');
	change(page.$('lo-restarts'), '1');
	page.$('lo-run').click();
	await page.clock.advance(1);
	assert.equal(page.workers.length, 0);
	assert.match(page.$('lo-status').textContent, /^layout_optimizer\.status\.done\|/);
	page.$('lo-settings-edit').click();
	assert.equal(page.window.location.href, `${ORIGIN}/ui/layout_analysis/index.html`);
});
