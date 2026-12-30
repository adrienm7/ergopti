// tools/test/ui-pages/pages/gif-search-page.test.cjs

/**
 * ==============================================================================
 * MODULE: GIF Search Page Behavior
 * DESCRIPTION:
 * What the page of the GIF search (_shared/ui/gif_search/) draws from the host's state
 * and from the answers of the sites, and every message it posts: its real index.html
 * and script in one vm context, with a recording host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { test } = require('node:test');
const { shared } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { Document, dispatch, plain } = require('../support/mutation-user-workflows-document.cjs');

const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');
const STRINGS = {
	'gif_search.found': 'pictures: {count}',
	'gif_search.search': 'on {site}',
	'gif_search.copy': 'copy {title}',
	'gif_search.untitled': 'picture {number}',
	'gif_search.key_wrong': '{site} refuses',
	'gif_search.too_many': '{site} waits',
	'gif_search.no_answer': '{site} is silent',
	'gif_search.site_down': '{site} fails {status}',
	'gif_search.kind_gif': 'GIFs',
	'gif_search.kind_meme': 'memes'
};
const GIPHY = { id: 'giphy', name: 'GIPHY', kind: 'gif', credit: 'by GIPHY', needs_key: true };
const IMGFLIP = { id: 'imgflip', name: 'Imgflip', kind: 'meme', credit: 'imgflip', ready: true };
const SITES = [
	{ ...GIPHY, ready: true, rated: true },
	{ ...IMGFLIP, needs_key: false, rated: false }
];
/** Two sizes of a moving picture, a still one beside them, and an entry with nothing to show. */
const GIPHY_ANSWER = JSON.stringify({
	data: [
		{
			title: 'Cat',
			url: 'https://giphy.example/page',
			images: {
				small: { url: 'https://i.example/s.gif?x=1', width: '200' },
				big: { url: 'https://i.example/b.gif', width: '500' },
				still: { url: 'https://i.example/still.png', width: '220' },
				plain: { url: 'http://i.example/plain.gif', width: '220' }
			}
		},
		{ title: 'Nothing', images: {} }
	]
});
const IMGFLIP_ANSWER = JSON.stringify({
	data: {
		memes: [
			{ name: 'Éléphant rose', url: 'https://i.example/1.jpg', width: 700 },
			{ name: 'Two Buttons', url: 'https://i.example/2.png' }
		]
	}
});

/** @returns {object} The page, up to its « ready » message. */
function loadPage(reducedMotion = false) {
	const document = new Document(readUi('gif_search/index.html'));
	const messages = [];
	const timers = [];
	const sandbox = withMutant({
		document,
		setTimeout: (callback, delay) => timers.push([callback, delay]),
		clearTimeout: () => timers.splice(0),
		matchMedia: () => ({ matches: reducedMotion }),
		webkit: {
			messageHandlers: {
				gif_search_bridge: { postMessage: (message) => messages.push(plain(message)) }
			}
		},
		_i18n_strings: STRINGS
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	for (const file of ['host_bridge.js', 'gif_search/script.js'])
		vm.runInContext(readUi(file), context, { filename: file });
	const byId = (id) => document.getElementById(id);
	const page = {
		document,
		sandbox,
		timers,
		byId,
		take: () => messages.splice(0),
		tell: (state) => sandbox.receiveGifSearch({ session: 's1', ...state }),
		receive(extra) {
			page.tell({ on: true, safe: true, site: 'giphy', sites: SITES, ...extra });
			return page;
		},
		answer(status, body, extra) {
			const [{ number }] = page.take().slice(-1);
			page.tell({ answer: { number, status, body, ...extra } });
		},
		set(id, name, value) {
			byId(id)[name] = value;
			dispatch(byId(id), name === 'checked' || id === 'site' ? 'change' : 'input');
		},
		status: () => byId('status').textContent,
		buttons: () => byId('pictures').querySelectorAll('button'),
		hidden: (...ids) => ids.map((id) => byId(id).hidden)
	};
	return page;
}

/** @returns {object} The page once the host answered. */
function openPage(extra) {
	const page = loadPage();
	page.take();
	return page.receive(extra);
}

test('off, the page asks nothing and only offers its switch', () => {
	const page = loadPage();
	assert.deepEqual(page.take(), ['ready']);
	page.receive({ on: false });
	assert.deepEqual(page.hidden('choices', 'searching', 'credit', 'pictures'), [
		true,
		true,
		true,
		true
	]);
	assert.deepEqual(page.take(), []);
	page.set('on', 'checked', true);
	assert.deepEqual(page.take(), [{ session: 's1', action: 'turn', on: true }]);
});

test('on, it shows what is liked now, moving pictures first, near the size shown', () => {
	const page = openPage();
	assert.deepEqual(page.take(), [
		{ session: 's1', action: 'search', site: 'giphy', words: '', number: 1 }
	]);
	page.tell({ answer: { number: 1, status: 200, body: GIPHY_ANSWER } });
	assert.equal(page.status(), 'pictures: 1');
	const [button] = page.buttons();
	assert.equal(button.getAttribute('aria-label'), 'copy Cat');
	assert.equal(button.children[0].src, 'https://i.example/s.gif?x=1');
	dispatch(button, 'click');
	assert.deepEqual(page.take(), [
		{ session: 's1', action: 'take', address: 'https://i.example/b.gif', number: 1 }
	]);
	assert.equal(page.status(), 'gif_search.copying');
	page.tell({ taken: { number: 0, ok: true } });
	assert.equal(page.status(), 'gif_search.copying');
	page.tell({ taken: { number: 1, ok: true } });
	assert.equal(page.status(), 'gif_search.copied');
	dispatch(button, 'click');
	page.tell({ taken: { number: 2, ok: false } });
	assert.equal(page.status(), 'gif_search.copy_failed');
});

test('typing waits for a pause, Enter does not, and a late answer is dropped', () => {
	const page = openPage();
	page.take();
	page.set('words', 'value', 'c');
	page.set('words', 'value', 'cat ');
	assert.equal(page.timers.length, 1);
	page.timers[0][0]();
	dispatch(page.byId('searching'), 'submit');
	const asked = page.take();
	assert.deepEqual(
		asked.map(({ words, number }) => [words, number]),
		[
			['cat', 2],
			['cat', 3]
		]
	);
	page.tell({ answer: { number: 2, status: 200, body: GIPHY_ANSWER } });
	assert.equal(page.buttons().length, 0);
	assert.equal(page.status(), 'gif_search.searching');
});

test('Imgflip is asked for its list, and its names are searched here', () => {
	const page = openPage({ site: 'imgflip' });
	assert.deepEqual(page.hidden('safe-choice', 'key-form', 'key-kept'), [true, true, true]);
	page.answer(200, IMGFLIP_ANSWER);
	assert.equal(page.status(), 'pictures: 2');
	page.set('words', 'value', 'ROSE elephant');
	page.timers[0][0]();
	page.answer(200, IMGFLIP_ANSWER);
	assert.deepEqual(
		page.buttons().map((button) => button.title),
		['Éléphant rose']
	);
	page.set('words', 'value', 'zzz');
	page.timers[0][0]();
	page.answer(200, IMGFLIP_ANSWER);
	assert.equal(page.status(), 'gif_search.none');
});

test('a site without its key asks for it, tries it at once, and forgets it', () => {
	const sites = [{ ...SITES[0], ready: false }, SITES[1]];
	const page = openPage({ sites });
	assert.deepEqual(page.take(), []);
	assert.deepEqual(page.hidden('key-form', 'key-kept', 'searching'), [false, true, true]);
	dispatch(page.byId('key-form'), 'submit');
	assert.deepEqual(page.take(), []);
	page.byId('key').value = ' abc ';
	dispatch(page.byId('key-form'), 'submit');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'key', site: 'giphy', key: 'abc' }]);
	page.receive({ sites, notice: 'key_refused' });
	assert.equal(page.status(), 'gif_search.key_refused');
	page.receive({ notice: 'key_kept' });
	assert.equal(page.byId('key').value, '');
	page.answer(401, '');
	assert.equal(page.status(), 'GIPHY refuses');
	dispatch(page.byId('key-forget'), 'click');
	assert.deepEqual(page.take(), [{ session: 's1', action: 'key', site: 'giphy', key: '' }]);
	dispatch(page.byId('key-get'), 'click');
	dispatch(page.byId('credit'), 'click');
	assert.deepEqual(
		page.take().map(({ action, page: which }) => [action, which]),
		[
			['visit', 'key'],
			['visit', 'home']
		]
	);
});

test('an answer without a picture says why', () => {
	const page = openPage();
	const cases = [
		[429, '', 'GIPHY waits'],
		[0, '', 'GIPHY is silent'],
		[500, '', 'GIPHY fails 500'],
		[200, '<html>', 'GIPHY fails 200'],
		[200, '{"data":null}', 'GIPHY fails 200']
	];
	for (const [status, body, text] of cases) {
		page.answer(status, body);
		assert.equal(page.status(), text);
		dispatch(page.byId('searching'), 'submit');
	}
	page.answer(0, '', { key_lost: true });
	assert.equal(page.status(), 'gif_search.key_lost');
});

test('the names of the pictures follow the texts of the page when these arrive later', () => {
	const page = loadPage();
	page.sandbox._i18n_strings = {};
	page.receive().answer(200, GIPHY_ANSWER);
	assert.equal(page.buttons()[0].getAttribute('aria-label'), 'gif_search.copy');
	page.sandbox._i18n_strings = STRINGS;
	dispatch(page.document, 'i18n:applied');
	assert.deepEqual(
		page.buttons().map((button) => button.getAttribute('aria-label')),
		['copy Cat']
	);
	assert.equal(page.status(), 'pictures: 1');
	assert.deepEqual(page.take(), [], 'nothing is asked again');
});

test('a state redrawn asks nothing twice; another site or choice asks again', () => {
	const page = openPage();
	page.take();
	page.receive();
	assert.deepEqual(page.take(), []);
	page.set('safe', 'checked', false);
	page.set('site', 'value', 'imgflip');
	assert.deepEqual(page.take(), [
		{ session: 's1', action: 'safe', on: false },
		{ session: 's1', action: 'site', site: 'imgflip' }
	]);
	page.receive({ safe: false });
	page.receive({ safe: false, site: 'imgflip', notice: 'not_kept' });
	assert.equal(page.take().length, 2);
	assert.equal(page.status(), 'gif_search.not_kept');
});

test('a picture stands still when the user wants less motion', () => {
	const page = loadPage(true);
	page.take();
	page.receive();
	assert.equal(page.byId('still').checked, true);
	page.answer(200, GIPHY_ANSWER);
	const [picture] = page.buttons()[0].children;
	const drawn = [];
	page.document.createElement = ((create) => (name) => {
		const element = create.call(page.document, name);
		element.getContext = () => ({ drawImage: (...from) => drawn.push(from) });
		return element;
	})(page.document.createElement);
	let put = null;
	picture.replaceWith = (element) => (put = element);
	dispatch(picture, 'load');
	assert.equal(put.tagName.toLowerCase(), 'canvas');
	assert.equal(drawn.length, 1);
});

test('Escape and the button close, and a state of another session changes nothing', () => {
	const page = openPage();
	page.take();
	page.tell({ session: 's2', on: false });
	assert.deepEqual(page.hidden('choices', 'searching'), [false, false]);
	dispatch(page.document, 'keydown', { key: 'Escape', isComposing: true });
	dispatch(page.document, 'keydown', { key: 'Escape' });
	dispatch(page.byId('close'), 'click');
	assert.deepEqual(page.take(), [
		{ action: 'cancel', session: 's1' },
		{ action: 'cancel', session: 's1' }
	]);
});

test('the sites and the limits are those of the Android keyboard', () => {
	const { limits, sites } = JSON.parse(
		fs.readFileSync(shared('keyboard', 'data', 'gif_sites.json'), 'utf8')
	);
	const java = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'src', 'keyboard', 'Web.java'),
		'utf8'
	);
	const spelled = [
		`TIMEOUT_MS = ${limits.timeout_ms},`,
		`JSON_MOST = ${limits.bytes.search / 2 ** 20} << 20,`,
		`PICTURE_MOST = ${limits.bytes.picture / 2 ** 20} << 20,`
	];
	for (const site of sites) {
		const texts = [site.key, site.key_page, site.credit, site.home];
		spelled.push(texts.map((text) => (text ? `"${text}"` : 'null')).join(', '));
		// Up to the user's key, which the keyboard writes itself.
		for (const address of [site.liked, site.search])
			spelled.push(`"${/^https:\/\/[^{]*?(?=\{|trending|search|$)/.exec(address)[0]}"`);
	}
	for (const text of spelled) assert.ok(java.includes(text), `Web.java does not spell ${text}`);
});
