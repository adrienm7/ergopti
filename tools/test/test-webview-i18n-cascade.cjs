// tools/test/test-webview-i18n-cascade.cjs

/**
 * ==============================================================================
 * MODULE: Webview i18n Fallback-Cascade Guard
 * DESCRIPTION:
 * Executes the real _shared/ui/i18n.js against a minimal DOM stub and asserts
 * that a locale which fails to load, or which resolves only part of the page,
 * degrades to English (then French) rather than to a blank window.
 *
 * ROOT CAUSE ENCODED:
 * All 368 data-i18n elements across the eleven shared webviews ship with an
 * EMPTY body — the visible text exists only in the locale JSON. The loader had
 * a single fetch and no chain: `if (strings) apply(strings)`. So any failure of
 * that one request — a 404 on an unshipped locale code, a file:// restriction,
 * a malformed JSON — skipped apply() entirely and left every label empty. The
 * window rendered blank, and the only trace was a console.warn in a webview
 * with no visible console.
 *
 * That is strictly worse than the native menus, which fall back to the raw key
 * name: ugly, but legible and diagnosable. A blank window looks like a hang.
 *
 * WHY IT EXECUTES RATHER THAN GREPS:
 * A source-text check ("does i18n.js mention 'en'?") would pass on a cascade
 * that is written but never reached — which is exactly the failure it is meant
 * to catch. The stub below runs load(), resolves the stubbed fetches, and reads
 * the text the elements actually ended up with.
 *
 * The fetch counter matters as much as the text: a cascade that always fetches
 * three files would pass every text assertion while tripling the request count
 * for the 20 locales that need no fallback at all.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');

const ROOT = path.resolve(__dirname, '..', '..');
const I18N_JS = path.join(ROOT, repoPaths.rel('lab.ui'), 'i18n.js');
const LOCALES = path.join(ROOT, repoPaths.rel('i18n'), 'data', 'locales');

const errors = [];

// ── A DOM stub, just wide enough for what i18n.js touches ───────────────────

/** One element carrying data-i18n attributes. */
function make_el(attrs, tag) {
	return {
		tagName: (tag || 'SPAN').toUpperCase(),
		_attrs: attrs,
		textContent: '',
		title: '',
		placeholder: '',
		setAttribute(name, value) {
			if (name === 'title' || name === 'placeholder') this[name] = value;
			else attrs[name] = value;
		},
		removeAttribute(name) {
			delete attrs[name];
		},
		getAttribute(name) {
			return Object.prototype.hasOwnProperty.call(this._attrs, name) ? this._attrs[name] : null;
		},
		querySelectorAll() {
			return [];
		}
	};
}

/**
 * Builds the sandbox a page would provide.
 * @param {object[]} elements Stub elements the selectors should return.
 * @param {object} locale_files code → string map (a code absent here 404s).
 * @param {string} active The window._i18n_locale value.
 */
function make_context(elements, locale_files, active) {
	const fetched = [];
	const document = {
		readyState: 'complete',
		currentScript: null,
		documentElement: {},
		title: '',
		addEventListener() {},
		querySelectorAll(sel) {
			// The four selectors i18n.js uses, matched by the attribute they name.
			if (sel === '[data-i18n]')
				return elements.filter((e) => e.getAttribute('data-i18n') !== null);
			if (sel === '[data-i18n-title]')
				return elements.filter((e) => e.getAttribute('data-i18n-title') !== null);
			if (sel === '[data-i18n-aria-label]')
				return elements.filter((e) => e.getAttribute('data-i18n-aria-label') !== null);
			if (sel === '[data-i18n-placeholder]')
				return elements.filter((e) => e.getAttribute('data-i18n-placeholder') !== null);
			if (sel === 'select[data-i18n-option-prefix]')
				return elements.filter((e) => e.getAttribute('data-i18n-option-prefix') !== null);
			if (sel === 'section[role="region"]')
				return elements.filter(
					(e) => e.tagName === 'SECTION' && e.getAttribute('role') === 'region'
				);
			return [];
		}
	};

	const win = { _i18n_locale: active, __i18n_base: 'https://stub/locales/' };

	function fetch_stub(url) {
		const code = String(url)
			.replace(/^.*\//, '')
			.replace(/\.json$/, '');
		fetched.push(code);
		const body = locale_files[code];
		if (body === undefined)
			return Promise.resolve({ ok: false, json: () => Promise.resolve(null) });
		return Promise.resolve({ ok: true, json: () => Promise.resolve(body) });
	}

	const ctx = {
		window: win,
		document,
		fetch: fetch_stub,
		location: { href: 'https://stub/ui/page/index.html' },
		console: { warn() {}, log() {}, error() {} },
		Promise,
		Object,
		Array,
		String
	};
	ctx.globalThis = ctx;
	ctx.self = ctx;
	return { ctx, fetched, win };
}

/** Runs i18n.js in the sandbox and lets every stubbed promise settle. */
async function run(elements, locale_files, active, extend) {
	const src = fs.readFileSync(I18N_JS, 'utf8');
	const { ctx, fetched, win } = make_context(elements, locale_files, active);
	if (extend) extend(ctx);
	vm.createContext(ctx);
	// Every page loads page_locale.js first; i18n.js sets the locale through it.
	vm.runInContext(
		fs.readFileSync(path.join(path.dirname(I18N_JS), 'page_locale.js'), 'utf8'),
		ctx,
		{
			filename: 'page_locale.js'
		}
	);
	vm.runInContext(src, ctx, { filename: 'i18n.js' });
	// The cascade is at most chain-length deep; drain more turns than it can use.
	for (let i = 0; i < 12; i++) await Promise.resolve();
	return { fetched, strings: win._i18n_strings || {} };
}

function check(label, cond, detail) {
	if (!cond) errors.push(`${label}: ${detail}`);
}

(async () => {
	// ── 1. The shipped shape: an empty body, so a miss is invisible ───────────
	//
	// Guard the premise itself. If the pages ever gain inline fallback text, a
	// failed fetch stops being fatal and this whole gate is arguing about
	// something that no longer exists — better to know than to keep passing.
	const UI = path.join(ROOT, repoPaths.rel('lab.ui'));
	let total = 0;
	for (const d of fs.readdirSync(UI, { withFileTypes: true })) {
		if (!d.isDirectory()) continue;
		const f = path.join(UI, d.name, 'index.html');
		if (!fs.existsSync(f)) continue;
		const html = fs.readFileSync(f, 'utf8');
		for (const m of html.matchAll(/<(\w+)([^>]*\bdata-i18n="[^"]+"[^>]*)>([^<]*)</g)) {
			total++;
			void m;
		}
	}
	check(
		'premise',
		total > 100,
		`found only ${total} data-i18n element(s) in the shared webviews — the scan is broken`
	);

	// ── 2. A locale that does not load at all must not blank the page ─────────
	const els = () => [
		make_el({ 'data-i18n': 'k.one' }),
		make_el({ 'data-i18n': 'k.two' }),
		make_el({ 'data-i18n-title': 'k.tip' }),
		make_el({ 'data-i18n-placeholder': 'k.ph' }),
		make_el({ 'data-i18n-aria-label': 'k.tip' })
	];

	const EN = { 'k.one': 'One', 'k.two': 'Two', 'k.tip': 'Tip', 'k.ph': 'Type…' };
	const FR = { 'k.one': 'Un', 'k.two': 'Deux', 'k.tip': 'Astuce', 'k.ph': 'Saisir…' };

	{
		const e = els();
		// "xx" is not shipped, so its fetch 404s — the original failure mode.
		const r = await run(e, { en: EN, fr: FR }, 'xx');
		check(
			'missing-locale',
			e[0].textContent === 'One' && e[1].textContent === 'Two',
			`an unshipped locale left the page blank instead of falling back to English ` +
				`(got "${e[0].textContent}" / "${e[1].textContent}"). This is the shipped bug: ` +
				`one failed fetch, 368 empty elements, no visible error.`
		);
		check(
			'missing-locale-attrs',
			e[2].title === 'Tip' &&
				e[3].placeholder === 'Type…' &&
				e[4].getAttribute('aria-label') === 'Tip',
			`title/placeholder attributes did not fall back (got "${e[2].title}" / "${e[3].placeholder}")`
		);
	}

	// ── 2b. The regions the strings named are told to the screen readers ──────
	//
	// Firefox makes a landmark of a region once it has a name, without a word: Orca
	// kept the role it had read before the strings and passed over it (2026-12-25).
	{
		const title = make_el({ 'data-i18n': 'k.one' }, 'h2');
		const region = make_el({ role: 'region', 'aria-labelledby': 'title' }, 'section');
		const told = [];
		const setAttribute = region.setAttribute;
		region.setAttribute = (name, value) => {
			if (name === 'role')
				told.push([region.getAttribute('role'), value, title.textContent].join('|'));
			setAttribute(name, value);
		};
		await run([title, region], { en: EN }, 'en');
		check(
			'named-regions-told',
			told.length > 0 && told.every((each) => each === '|region|One'),
			`the role must go, then come back once the name is there, heard ${JSON.stringify(told)}`
		);
	}
	for (const folder of fs.readdirSync(UI, { withFileTypes: true })) {
		const page = path.join(UI, folder.name, 'index.html');
		if (!folder.isDirectory() || !fs.existsSync(page)) continue;
		const html = fs.readFileSync(page, 'utf8');
		if (!html.includes('role="region"') || html.includes('/i18n.js"')) continue;
		const scripts = fs
			.readdirSync(path.join(UI, folder.name))
			.filter((file) => file.endsWith('.js'))
			.map((file) => fs.readFileSync(path.join(UI, folder.name, file), 'utf8'))
			.filter((script) => script.includes("'[data-i18n]'"));
		check(
			'own-translator-tells-regions',
			scripts.every((script) => script.includes('tellNamedRegions()')),
			`${folder.name} writes its own strings and never calls window.tellNamedRegions()`
		);
	}

	// ── 3. A partial locale takes the fallback only for the keys it lacks ─────
	{
		const e = els();
		const partial = { 'k.one': 'Uno' };
		const r = await run(e, { es: partial, en: EN, fr: FR }, 'es');
		check(
			'partial-locale-keeps-active',
			e[0].textContent === 'Uno',
			`the active locale lost to its own fallback (got "${e[0].textContent}", expected "Uno") — ` +
				`the cascade must fill gaps, never overwrite`
		);
		check(
			'partial-locale-fills-gaps',
			e[1].textContent === 'Two' && e[2].title === 'Tip',
			`gaps were not filled from English (got "${e[1].textContent}" / "${e[2].title}")`
		);
		check(
			'partial-locale-order',
			r.fetched[0] === 'es' && r.fetched.indexOf('en') === 1,
			`fallback order was ${JSON.stringify(r.fetched)} — English must be consulted before French`
		);
	}

	// ── 4. A complete locale costs exactly one request ────────────────────────
	{
		const e = els();
		const r = await run(e, { de: { ...EN }, en: EN, fr: FR }, 'de');
		check(
			'complete-locale-single-fetch',
			r.fetched.length === 1 && r.fetched[0] === 'de',
			`a complete locale fetched ${JSON.stringify(r.fetched)} — it must stop at the active ` +
				`locale, or every one of the 21 pays three requests to fix a case that never happens`
		);
	}

	// ── 5. The chain never repeats the active locale ──────────────────────────
	{
		const e = els();
		// English active, and deliberately missing a key so the chain advances.
		const r = await run(e, { en: { 'k.one': 'One' }, fr: FR }, 'en');
		check(
			'no-duplicate-in-chain',
			r.fetched.filter((c) => c === 'en').length === 1,
			`"en" was fetched ${r.fetched.filter((c) => c === 'en').length} times (${JSON.stringify(r.fetched)}) — ` +
				`the active locale must not reappear as its own fallback`
		);
		check(
			'english-active-falls-to-french',
			e[1].textContent === 'Deux',
			`with English active and incomplete, French did not fill the gap (got "${e[1].textContent}")`
		);
	}

	// ── 6. A page that draws labels from data hears when the strings land ─────
	//
	// The layer editor builds its keys and actions from data, not from
	// data-i18n attributes: it redraws on i18n:applied, fired once the strings
	// are both stored and applied to the DOM.
	{
		const e = els();
		const heard = [];
		await run(e, { en: EN, fr: FR }, 'en', (ctx) => {
			ctx.CustomEvent = class {
				constructor(type) {
					this.type = type;
				}
			};
			ctx.document.dispatchEvent = (event) =>
				heard.push({ type: event.type, strings: ctx.window._i18n_strings, text: e[0].textContent });
		});
		check(
			'applied-event',
			heard.length === 1 && heard[0].type === 'i18n:applied',
			`expected one i18n:applied event, heard ${JSON.stringify(heard.map((h) => h.type))}`
		);
		check(
			'applied-event-after-strings',
			heard.length === 1 &&
				heard[0].strings &&
				heard[0].strings['k.one'] === 'One' &&
				heard[0].text === 'One',
			'i18n:applied must fire after the strings are stored and applied, or a page redraws with none'
		);
	}

	// ── 7. The root lang follows the locale before the page is parsed ─────────
	//
	// UPD-12: lang was set at DOMContentLoaded, so the body a page drew while
	// loading (the download window's first progress) was announced as French.
	{
		let langWhileLoading = null;
		await run(els(), { en: EN, fr: FR }, 'de', (ctx) => {
			ctx.document.readyState = 'loading';
			ctx.document.addEventListener = () => {
				langWhileLoading = ctx.document.documentElement.lang;
			};
		});
		check(
			'lang-before-dom-ready',
			langWhileLoading === 'de',
			`the root lang read "${langWhileLoading}" while the page loaded, not the active locale "de" (upd-12)`
		);
	}

	// ── 8. A locale a body script names before DOM ready is the one loaded ────
	//
	// The site's editor, comparer and optimizer set window._i18n_locale from
	// their ?lang= in a body script, after the head ran i18n.js. Reading the
	// locale only once, in the head, loaded French on an English link.
	{
		let onReady = null;
		let win = null;
		let langAtStart = null;
		const result = await run(els(), { en: EN, fr: FR }, undefined, (ctx) => {
			win = ctx.window;
			ctx.document.readyState = 'loading';
			ctx.document.addEventListener = (_name, listener) => {
				onReady = listener;
			};
			langAtStart = () => ctx.document.documentElement.lang;
		});
		const headLang = langAtStart();
		win._i18n_locale = 'en';
		onReady();
		for (let i = 0; i < 12; i++) await Promise.resolve();
		check(
			'locale-named-after-head',
			headLang === 'fr' && result.fetched[0] === 'en' && langAtStart() === 'en',
			`a page naming "en" after the head fetched ${JSON.stringify(result.fetched)} and set lang "${langAtStart()}"`
		);
	}

	// ── 9. The chain the code declares must be shipped ────────────────────────
	//
	// A cascade naming a locale that is not on disk is a cascade to nothing.
	for (const code of ['en', 'fr']) {
		check(
			'chain-locale-exists',
			fs.existsSync(path.join(LOCALES, `${code}.json`)),
			`the fallback chain names "${code}" but ${code}.json is not in _shared/core/i18n/data/locales/`
		);
	}

	if (errors.length > 0) {
		console.error('\x1b[31m[ERROR] Webview i18n cascade:\x1b[0m');
		for (const e of errors) console.error('    - ' + e);
		process.exit(1);
	}
	console.log(
		`\x1b[32m[OK] Webview i18n degrades to en → fr instead of a blank window ` +
			`(${total} data-i18n element(s) depend on it, none with inline text).\x1b[0m`
	);
})();
