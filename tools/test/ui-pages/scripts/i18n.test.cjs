// tools/test/ui-pages/scripts/i18n.test.cjs

/**
 * ==============================================================================
 * MODULE: HTML i18n Loader Behaviour Test
 * DESCRIPTION:
 * Runs the real package i18n.js over a fake page: fetch cascade, host strings and DOM.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

process.on('unhandledRejection', (error) => {
	console.error(error);
	process.exit(1);
});

const source = fs.readFileSync(repoPaths.abs('i18n.package', 'src', 'web', 'i18n.js'), 'utf8');
const SCRIPT = 'file:///app/_shared/ui/i18n.js';
const BASE = 'file:///app/_shared/ui/../core/i18n/data/locales/';
const url = (code) => `${BASE}${code}.json`;
const plain = (value) => JSON.parse(JSON.stringify(value));
/** Lets every pending promise of the page settle. */
const settle = () => new Promise((resolve) => setImmediate(resolve));

/** An element carrying attributes. */
function element(attributes, extra = {}) {
	const made = { tagName: 'SPAN', ...extra, getAttribute: (name) => attributes[name] ?? null };
	made.setAttribute = (name, value) => (made[name] = value);
	return made;
}
const text = (key, extra) => element({ 'data-i18n': key }, extra);
const titled = (key) => element({ 'data-i18n-title': key });
const holder = (key) => element({ 'data-i18n-placeholder': key });
const spoken = (key) => element({ 'data-i18n-aria-label': key });
/** A <select> whose options follow prefix.value. */
function select(prefix, values) {
	const options = values.map((value) => ({ value }));
	return element(
		{ 'data-i18n-option-prefix': prefix },
		{ options, querySelectorAll: (query) => (query === 'option' ? options : []) }
	);
}

/**
 * Boots the loader on a fake page.
 * @param {object} config
 * @returns {Promise<object>} What the page did.
 */
async function boot(config = {}) {
	const {
		elements = [],
		files = {},
		window = {},
		script = SCRIPT,
		href,
		readyState = 'complete',
		identifiers = { product_names: { app: 'Ergo', layout_2: 'Plus', a: 'A' } },
		events = true,
		customEvent = true
	} = config;
	const fetched = [];
	const warnings = [];
	const locales = [];
	const dispatched = [];
	const listeners = [];
	const selectors = {
		'[data-i18n]': 'data-i18n',
		'[data-i18n-title]': 'data-i18n-title',
		'[data-i18n-placeholder]': 'data-i18n-placeholder',
		'[data-i18n-aria-label]': 'data-i18n-aria-label',
		'select[data-i18n-option-prefix]': 'data-i18n-option-prefix'
	};
	const document = {
		readyState,
		title: 'initial',
		currentScript: script === null ? null : { src: script },
		addEventListener: (type, fn) => listeners.push({ type, fn }),
		querySelectorAll: (query) =>
			elements.filter((el) => selectors[query] && el.getAttribute(selectors[query]) !== null)
	};
	if (events) document.dispatchEvent = (event) => dispatched.push(event.type);
	window.setPageLocale = (code) => locales.push(code);
	let told = 0;
	window.tellNamedRegions = () => (told += 1);
	const sandbox = {
		window,
		document,
		location: { href },
		console: { warn: (...args) => warnings.push(args) },
		fetch: (address) => {
			fetched.push(address);
			const file = files[address];
			if (file instanceof Error) return Promise.reject(file);
			if (file && file.response) return Promise.resolve(file.response);
			return Promise.resolve({ ok: file !== undefined, json: () => Promise.resolve(file) });
		}
	};
	if (identifiers) sandbox.ERGOPTI_IDENTIFIERS = identifiers;
	if (customEvent)
		sandbox.CustomEvent = class {
			constructor(type) {
				this.type = type;
			}
		};
	vm.runInContext(source, vm.createContext(withMutant(sandbox)));
	await settle();
	const store = () => plain(window._i18n_strings ?? null);
	return {
		window,
		document,
		fetched,
		warnings,
		locales,
		dispatched,
		listeners,
		store,
		told: () => told
	};
}

/** Every attribute variant, the cascade order and what reaches the DOM. */
async function dom() {
	const label = text('a');
	const title = text('page.title', { tagName: 'TITLE', textContent: 'untouched' });
	const tip = titled('b');
	const input = holder('c');
	const list = select('opt', ['x', 'y']);
	const lost = text('lost', { textContent: 'keep' });
	const lostTip = titled('lost');
	const lostInput = holder('lost');
	lostTip.title = 'keep';
	lostInput.placeholder = 'keep';
	const page = await boot({
		elements: [label, title, tip, input, list, lost, lostTip, lostInput],
		files: {
			[url('fr')]: { a: 'A', 'page.title': 'T', b: 'B', c: 'C', 'opt.x': 'X' }
		}
	});
	assert.equal(label.textContent, 'A');
	assert.equal(page.document.title, 'T');
	assert.equal(title.textContent, 'untouched');
	assert.equal(tip.title, 'B');
	assert.equal(input.placeholder, 'C');
	assert.equal(list.options[0].textContent, 'X');
	assert.equal('textContent' in list.options[1], false);
	assert.equal(lost.textContent, 'keep');
	assert.equal(lostTip.title, 'keep');
	assert.equal(lostInput.placeholder, 'keep');
	assert.deepEqual(page.fetched, [url('fr'), url('en')]);
	assert.deepEqual(page.locales, ['fr', 'fr']);
	assert.deepEqual(page.dispatched, ['i18n:applied']);
	assert.equal(page.told(), 1, 'the readers hear the regions the strings named');
	assert.deepEqual(page.warnings, [
		['[i18n] 4 key(s) unresolved after fr → en: lost, lost, lost, opt.y']
	]);
}

/** A name read by a screen reader only is asked for and applied as the others. */
async function spokenNames() {
	const named = spoken('n');
	const page = await boot({
		elements: [named, spoken('absent')],
		files: { [url('fr')]: { n: 'Name' } }
	});
	assert.equal(named['aria-label'], 'Name');
	assert.deepEqual(page.warnings, [['[i18n] 1 key(s) unresolved after fr → en: absent']]);
}

/** Earlier locales win, each step fills only what is missing, and it stops when done. */
async function cascade() {
	const elements = [text('one'), text('two'), text('three')];
	const files = {
		[url('de')]: { one: 'de1' },
		[url('en')]: { one: 'en1', two: 'en2' },
		[url('fr')]: { one: 'fr1', two: 'fr2', three: 'fr3' }
	};
	const german = await boot({ elements, files, window: { _i18n_locale: 'de' } });
	assert.deepEqual(german.fetched, [url('de'), url('en'), url('fr')]);
	assert.deepEqual(german.store(), { one: 'de1', two: 'en2', three: 'fr3' });
	assert.deepEqual(german.locales, ['de', 'de']);
	assert.deepEqual(german.warnings, []);

	const english = await boot({
		elements: [text('two')],
		files,
		window: { _i18n_locale: 'en' }
	});
	assert.deepEqual(english.fetched, [url('en')], 'a complete locale is one fetch');
	assert.deepEqual(english.store(), { one: 'en1', two: 'en2' });

	const none = await boot({ elements: [text('zz')], window: { _i18n_locale: 'en' } });
	assert.deepEqual(none.fetched, [url('en'), url('fr')]);
	assert.deepEqual(none.warnings, [['[i18n] 1 key(s) unresolved after en → fr: zz']]);

	const empty = await boot({ files: { [url('fr')]: { k: 'v' } } });
	assert.deepEqual(empty.fetched, [url('fr')], 'a page with no key still loads its locale');
	assert.deepEqual(empty.store(), { k: 'v' });
	assert.deepEqual(empty.dispatched, ['i18n:applied']);
}

/** A broken link of the chain is absent, never fatal. */
async function failures() {
	const boom = new Error('blocked');
	const page = await boot({
		elements: [text('k')],
		window: { _i18n_locale: 'de' },
		files: {
			[url('de')]: boom,
			[url('en')]: { response: { ok: false, json: () => Promise.resolve({ k: 'not ok' }) } },
			[url('fr')]: { k: 'ok' }
		}
	});
	assert.deepEqual(page.fetched, [url('de'), url('en'), url('fr')]);
	assert.deepEqual(page.store(), { k: 'ok' });
	assert.deepEqual(page.warnings, [["[i18n] Could not load locale 'de':", boom]]);

	for (const body of ['abc', null, 7]) {
		const odd = await boot({ files: { [url('fr')]: body } });
		assert.deepEqual(odd.store(), {}, `a ${JSON.stringify(body)} file is no string map`);
		assert.deepEqual(odd.warnings, []);
	}
}

/** The list of unresolved keys is cut after ten names. */
async function warnings() {
	for (const [count, tail] of [
		[10, ''],
		[11, ', …']
	]) {
		const keys = Array.from({ length: count }, (_, i) => `k${i}`);
		const page = await boot({ elements: keys.map((key) => text(key)) });
		assert.deepEqual(page.warnings, [
			[`[i18n] ${count} key(s) unresolved after fr → en: ${keys.slice(0, 10).join(', ')}${tail}`]
		]);
	}
}

/** Where the locale files are looked for. */
async function urls() {
	const based = await boot({ window: { __i18n_base: 'file:///seed/' } });
	assert.equal(based.fetched[0], 'file:///seed/fr.json');
	const bare = await boot({
		script: null,
		href: 'https://h.test/x/_shared/ui/app/index.html'
	});
	assert.equal(bare.fetched[0], 'https://h.test/x/_shared/core/i18n/data/locales/fr.json');
}

/** Waiting for the DOM, and a locale named after the head script ran. */
async function timing() {
	const window = { _i18n_locale: 'de', _i18n_strings: { s: '{@app}' } };
	const page = await boot({ window, elements: [text('zz')], readyState: 'loading' });
	assert.deepEqual(page.fetched, []);
	assert.deepEqual(page.locales, ['de']);
	assert.deepEqual(page.store(), { s: 'Ergo' }, 'seeded values are filled at once');
	assert.deepEqual(
		page.listeners.map((entry) => entry.type),
		['DOMContentLoaded']
	);
	window._i18n_locale = 'es';
	page.listeners[0].fn();
	await settle();
	assert.equal(page.fetched[0], url('es'));
	assert.deepEqual(page.locales, ['de', 'es']);

	const gone = await boot({ window: { _i18n_locale: 'de' }, readyState: 'loading' });
	// The host may also drop the name it gave the head script
	delete gone.window._i18n_locale;
	gone.listeners[0].fn();
	await settle();
	assert.equal(gone.fetched[0], url('de'));
	assert.deepEqual(gone.locales, ['de', 'de']);

	for (const seed of [null, 'ab']) {
		const odd = await boot({ window: { _i18n_strings: seed }, readyState: 'loading' });
		assert.equal(odd.window._i18n_strings, seed, 'only a map is rewritten at load');
	}
	const parsed = await boot({ readyState: 'interactive' });
	assert.equal(parsed.listeners.length, 0);
	assert.equal(parsed.fetched[0], url('fr'));
}

/** Strings the host seeds or delivers are shown, kept and never overwritten. */
async function host() {
	const label = text('k');
	const complete = await boot({
		elements: [label],
		window: { _i18n_strings: { k: 'seed' } },
		files: { [url('fr')]: { k: 'file' } }
	});
	assert.deepEqual(complete.fetched, []);
	assert.equal(label.textContent, 'seed');
	assert.deepEqual(complete.dispatched, ['i18n:applied']);

	// Each kind of attribute alone keeps a seeded page incomplete
	for (const [node, key] of [
		[text('m'), 'm'],
		[titled('m'), 'm'],
		[holder('m'), 'm'],
		[select('p', ['v']), 'p.v']
	]) {
		const partial = await boot({
			elements: [node],
			window: { _i18n_strings: { other: 'o' } },
			files: { [url('fr')]: { [key]: 'found' } }
		});
		assert.deepEqual(partial.fetched, [url('fr')], key);
		assert.deepEqual(partial.store(), { other: 'o', [key]: 'found' });
		assert.deepEqual(partial.warnings, []);

		const done = await boot({ elements: [node], window: { _i18n_strings: { [key]: 's' } } });
		assert.deepEqual(done.fetched, [], key);
	}

	// A page extends the public hook: it sees the seeded pass, then the additions only
	const applied = [];
	const hooked = await boot({
		elements: [text('a'), text('b')],
		window: { _i18n_strings: { a: 'host' } },
		files: { [url('fr')]: { a: 'file', b: 'file' } },
		readyState: 'loading'
	});
	const original = hooked.window.i18n_apply;
	hooked.window.i18n_apply = (strings) => {
		applied.push(plain(strings));
		original(strings);
	};
	hooked.listeners[0].fn();
	await settle();
	assert.deepEqual(applied, [{}, { b: 'file' }]);
	assert.deepEqual(hooked.store(), { a: 'host', b: 'file' });

	// Delivered while the fetch was in flight: it counts, and it outranks the file
	const late = await boot({
		elements: [text('a'), text('b')],
		files: { [url('fr')]: { a: 'file' } },
		readyState: 'loading'
	});
	late.listeners[0].fn();
	late.window.i18n_apply({ b: 'late', a: 'late' });
	await settle();
	assert.deepEqual(late.fetched, [url('fr')], 'the host resolved the rest');
	assert.deepEqual(late.store(), { a: 'late', b: 'late' });
}

/** The public apply(): merge, odd inputs and the announcement. */
async function apply() {
	const page = await boot({ readyState: 'loading' });
	const { i18n_apply: push } = page.window;
	for (const value of [null, undefined, 'ab', 5]) push(value);
	assert.deepEqual(page.store(), {});
	push({ a: '1', b: '2' });
	push({ b: '3' });
	assert.deepEqual(page.store(), { a: '1', b: '3' });
	for (const broken of [null, 'xy']) {
		page.window._i18n_strings = broken;
		push({ c: '4' });
		assert.deepEqual(page.store(), { c: '4' });
	}

	for (const options of [{ events: false }, { customEvent: false }]) {
		const quiet = await boot({ ...options, readyState: 'loading' });
		quiet.window.i18n_apply({ a: '1' });
		assert.deepEqual(quiet.store(), { a: '1' });
		assert.deepEqual(quiet.dispatched, []);
	}
}

/** {@name} placeholders are filled from the generated product names. */
async function products() {
	const page = await boot({ readyState: 'loading' });
	const fill = page.window.i18n_fill_product_names;
	assert.equal(fill('{@app} {@app} {@layout_2} {@a}'), 'Ergo Ergo Plus A');
	assert.equal(fill('x{@app}'), 'xErgo');
	for (const untouched of ['{@App}', '{@1a}', '{@_a}', '{@}', '{app}', 'plain', ''])
		assert.equal(fill(untouched), untouched);
	assert.equal(fill(3), 3);
	assert.equal(fill(null), null);
	for (const name of ['nope', 'constructor'])
		assert.throws(() => fill(`{@${name}}`), {
			message: `[i18n] Unknown product placeholder {@${name}}.`
		});
	page.window.i18n_apply({ k: 'Hi {@app}' });
	assert.deepEqual(page.store(), { k: 'Hi Ergo' });

	const bare = await boot({ readyState: 'loading', identifiers: null });
	assert.equal(bare.window.i18n_fill_product_names('plain'), 'plain');
	assert.equal(bare.window.i18n_fill_product_names('a { b'), 'a { b');
	assert.throws(() => bare.window.i18n_fill_product_names('{@app}'), {
		message: '[i18n] _generated/identifiers.js must load before i18n.js.'
	});
}

(async () => {
	for (const scenario of [
		dom,
		spokenNames,
		cascade,
		failures,
		warnings,
		urls,
		timing,
		host,
		apply,
		products
	])
		await scenario();
	process.exitCode = 0;
	console.log('[OK] i18n: cascade, host strings, DOM effects and product names.');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});

// A scenario left waiting would otherwise exit green
process.exitCode = 1;
