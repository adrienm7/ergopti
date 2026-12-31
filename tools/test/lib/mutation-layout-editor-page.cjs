// tools/test/lib/mutation-layout-editor-page.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page Under Node
 * DESCRIPTION:
 * Boots the real layout editor page (its index.html, every script in order in
 * its own vm context, under its absolute filename) with a fake browser, so a
 * test reads and drives it as its user does. One boot takes well under a
 * second and each call builds an independent page.
 *
 * BOOT:
 *   const { boot } = require('./lib/mutation-layout-editor-page.cjs');
 *   const page = await boot(options);
 * Options, all optional:
 *   host: object|function  Changes to the mount host. An object is merged over
 *       standalone.js's host (a value of undefined removes the member); a
 *       function receives it and returns the host to use. Every call of a host
 *       function is recorded in page.hostCalls ({name, args}).
 *   standalone: false      Skip standalone.js: the host is `host` alone.
 *   locale: 'en'           Locale of the page; its whole catalogue is seeded.
 *   storage, sessionStorage  Entries of web storage ({key: text}), or another
 *       page's page.env.storage to share it.
 *   database               Another page's page.env.database: the tabs it saved
 *       are restored (a reload). workspace: text  Preseeds the stored tabs.
 *   indexedDB: false       The browser has no IndexedDB.
 *   search, hash           The page's address ('?lang=de', '#...').
 *   framed: true           Framed by the site: posts go to page.env.posted.
 *   now (ms), clipboard: 'ok'|'refuse'|'none', persist: false, media: [query],
 *   failFetch: RegExp|function(href), failScripts: [basename].
 *   analysis: true         The analysis panel unfolded, as a first visit finds
 *       it. It is folded by default: unfolded, any advance of 150 ms or more
 *       scores the whole library (about 2 s per page).
 *
 * The default page is the website's: standalone.js's host, so its first
 * document is the copy of Ergopti (id ergopti_custom) and « Start from » lists
 * the real registry. host: {startFrom: undefined} starts on a blank layout.
 *
 * PAGE (every selector may instead be an element):
 * Reading
 *   page.$(sel) / page.$$(sel)      first element or null / all, in document order
 *   page.get(sel)                   first element, throws when there is none
 *   page.text(sel)                  textContent of page.get(sel)
 *   page.doc()                      plain copy of the current document
 *   page.source()                   the current document as saved TOML
 *   page.message()                  {kind, text} of the message line, or null
 *   page.question()                 text of the in-page question, or null
 *   page.tabs()                     [{name, current}] of the layout tabs
 *   page.key(code)                  the board's button of a KeyboardEvent code
 *   page.keyText(code)              that key's textContent
 *   page.t(key, values)             the page's translation of a locale key
 *   page.active                     the focused element
 * Acting (each throws on a missing, hidden or disabled control)
 *   page.click(sel, init)           focus and click; init adds event fields
 *   page.dblclick(sel)
 *   page.type(sel, value, {change}) set a field, fire input then change
 *   page.choose(sel, value)         pick a drop-down option, fire input, change
 *   page.check(sel, on)             check or uncheck a box or radio
 *   page.press(sel|null, key, mods) keydown then keyup; null: the focused
 *       element or body. mods: {code, ctrl, shift, alt, meta, repeat}.
 *       Returns the keydown event (defaultPrevented).
 *   page.fire(sel, type, init)      dispatch one event, returns it
 *   page.answer(yes)                answer the in-page question
 * Editor flows
 *   await page.startFrom(id)        « New », then the start button or library
 *       entry of that id; an unsaved document leaves a question open
 *   await page.selectKey(code)      click a board key
 *   await page.openTool(id)         one of the tool tabs (details, export, ...)
 *   await page.openFile(name, content)  « Open… » and pick this file
 *   await page.chooseFiles(sel, files)  give a file input [{name, content}];
 *       content is a string or bytes; sel null: the last input the page clicked
 *   await page.drop(files|text)     drop on the editor
 *   await page.paste(text)          open the paste box, type, press « Open »
 * Time
 *   await page.settle()             run everything pending that needs no delay
 *   await page.advance(ms)          move the clock, running timers in order
 *   await page.until(fn)            real turns until fn() is truthy (streams)
 * Recorded
 *   page.editor      what mount returned (open, openLayout, showNav, ...)
 *   page.downloads   [{name, blob, text(), bytes()}] of the browser downloads
 *   page.hostCalls, page.pickers (file inputs the page clicked)
 *   page.env         storage, session, database, clipboard, clipboardMode,
 *       dialogs, answers {confirm, prompt, alert: []}, prints, posted, console,
 *       fetched, failFetch, observers, clock
 *   page.stored()    the workspace text the database holds, or null
 *   page.document, page.window (the context), page.run(code) evaluates in it
 *
 * The message line keeps the last message: before waiting on a slow export
 * (XKB, KLC load the Lua VM), wait for the download itself:
 *   await page.until(() => page.downloads.length > before)
 *
 * Values returned by the page's own objects belong to its context: compare
 * them through plain(value) (exported), which page.doc() already applies.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const dom = require('./comparer-dom.cjs');
const environment = require('./mutation-layout-editor-env.cjs');
const { addActions } = require('./mutation-layout-editor-actions.cjs');

const UI = shared('ui');
const PAGE_DIR = path.join(UI, 'layout_editor');
const LOCALES = shared('core', 'i18n', 'data', 'locales');
const HTML = fs.readFileSync(path.join(PAGE_DIR, 'index.html'), 'utf8');
const SCRIPTS = [...HTML.matchAll(/<script src="([^"]+)"/g)].map((match) =>
	path.join(PAGE_DIR, match[1])
);
const MAIN = /<body>([\s\S]*?)<script/.exec(HTML)[1];
const compiled = new Map();
const catalogues = new Map();

// Compared values and dates are read in the maintainer's zone on every host.
process.env.TZ = 'Europe/Paris';

/** A copy of a value of the page's context, comparable by deepStrictEqual. */
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

function scriptOf(file) {
	if (!compiled.has(file))
		compiled.set(file, new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));
	return compiled.get(file);
}

/** The context's own byte arrays and clock, so its `instanceof` and dates hold. */
function realmFixes(context, clock) {
	const Bytes = vm.runInContext('Uint8Array', context);
	const encoder = new TextEncoder();
	context.TextEncoder = class {
		encode(text) {
			return new Bytes(encoder.encode(text));
		}
	};
	context.__now = () => clock.now;
	vm.runInContext(
		`Date = class extends Date {
			constructor(...args) { if (args.length) super(...args); else super(__now()); }
			static now() { return __now(); }
		};`,
		context
	);
}

/** Runs one script of the page, as its tag does. */
function runScript(page, file) {
	const relative = path.relative(PAGE_DIR, file).split(path.sep).join('/');
	page.document.currentScript = { src: new URL(relative, environment.PAGE_URL).href };
	scriptOf(file).runInContext(page.window);
	page.document.currentScript = null;
}

/** A script the page adds to its head runs, then loads; a refused one errors. */
function lazyScripts(page, options) {
	const failed = new Set(options.failScripts || []);
	page.document.onInsert = (node) => {
		if (node.localName !== 'script' || !node.getAttribute('src')) return;
		const file = environment.servedFile(new URL(node.getAttribute('src'), environment.PAGE_URL));
		page.env.pending++;
		setImmediate(() => {
			let type = 'load';
			if (!file || failed.has(path.basename(file)) || !fs.existsSync(file)) type = 'error';
			else runScript(page, file);
			page.env.pending--;
			node.dispatchEvent(new dom.Event(type));
		});
	};
}

/** The document of the page: index.html's main element, and the download log. */
function createDocument(env) {
	const document = new dom.Document();
	document.defaultView = env.windowTarget;
	document.body.innerHTML = MAIN.replace(/<!--[\s\S]*?-->/g, '');
	document.readyState = 'loading';
	document.execCommand = (command) => {
		if (command !== 'copy' || env.clipboardMode === 'refuse') return false;
		env.clipboard = document.activeElement.value;
		return true;
	};
	return document;
}

/** Wraps the functions of the host so each call is recorded. */
function recorded(host, calls) {
	const out = {};
	for (const [name, value] of Object.entries(host)) {
		if (value === undefined) continue;
		out[name] =
			typeof value !== 'function'
				? value
				: (...args) => {
						calls.push({ name, args });
						return value(...args);
					};
	}
	return out;
}

/** Puts the test's changes between standalone.js (or none) and the editor. */
function mountWith(page, options) {
	const real = page.window.LayoutEditorPage;
	const change = options.host || {};
	const hostFrom = (base) =>
		recorded(typeof change === 'function' ? change(base) : { ...base, ...change }, page.hostCalls);
	const mount = (root, base) => (page.editor = real.mount(root, hostFrom(base)));
	if (options.standalone === false) {
		mount(page.document.getElementById('layout-editor'), {});
		return;
	}
	page.window.LayoutEditorPage = { mount, t: real.t };
	runScript(page, path.join(PAGE_DIR, 'standalone.js'));
	page.window.LayoutEditorPage = real;
}

function seedLocale(window, locale) {
	if (!catalogues.has(locale))
		catalogues.set(locale, fs.readFileSync(path.join(LOCALES, `${locale}.json`), 'utf8'));
	window._i18n_locale = locale;
	window._i18n_strings = JSON.parse(catalogues.get(locale));
}

/** Puts a workspace text where the standalone store reads it. */
function seedWorkspace(database, text) {
	database.databases.set('ergopti-studio', {
		version: 1,
		stores: new Map([['workspace', new Map([['editor', text]])]])
	});
}

/**
 * Boots one page and waits until its first document is in place.
 * @param {object} [options] - See the header.
 * @returns {Promise<object>} The page.
 */
async function boot(options = {}) {
	const { env, globals } = environment.createEnvironment(options);
	if (options.workspace !== undefined) seedWorkspace(env.database, options.workspace);
	const document = createDocument(env);
	const context = vm.createContext({ ...globals, document });
	context.window = context;
	context.self = context;
	context.parent = options.framed
		? { postMessage: (message, origin) => env.posted.push({ message, origin }) }
		: context;
	context.top = context.parent;
	realmFixes(context, env.clock);
	seedLocale(context, options.locale || 'en');
	const page = { env, document, window: context, hostCalls: [], pickers: [], editor: null };
	addActions(page);
	lazyScripts(page, options);
	for (const file of SCRIPTS) {
		if (file.endsWith('standalone.js')) continue;
		runScript(page, file);
	}
	mountWith(page, options);
	document.dispatchEvent(new dom.Event('DOMContentLoaded', { bubbles: true }));
	document.readyState = 'complete';
	env.windowTarget.dispatchEvent(new dom.Event('load'));
	await page.settle();
	return page;
}

module.exports = {
	boot,
	plain,
	createStorage: environment.createStorage,
	fakeIndexedDb: environment.fakeIndexedDb,
	PAGE_DIR
};
