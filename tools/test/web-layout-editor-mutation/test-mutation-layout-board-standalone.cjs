// tools/test/web-layout-editor-mutation/test-mutation-layout-board-standalone.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Standalone Host Tests
 * DESCRIPTION:
 * The layout editor as a page of the website: standalone.js runs in a vm
 * context over a fake browser, and the test reads what it gives the editor page
 * and what it asks of the browser.
 *
 * WHAT IS CHECKED:
 * 1. Saving a file is a browser download of its exact content.
 * 2. The registry layouts, the XKB and KLC export assets and the Windows
 *    installer are fetched from the site, on demand, and each failure names
 *    what is missing; a failed export load is tried again.
 * 3. The locale, the kept tabs, the handoffs to and from the Studio and the
 *    height posted to the framing page.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const SITE = 'https://ergopti.fr/dev';
const EDITOR = `${SITE}/drivers/common/ui/layout_editor/index.html`;
const SHARED = `${SITE}/drivers/common`;
const XKB = `${SITE}/ergopti/linux/xkb_generation/data`;
const REGISTRY = `${SITE}/layouts/registry`;
const plain = (value) => JSON.parse(JSON.stringify(value));

/** The script of the editor's folder, run in the context, its const exposed. */
function run(context, file, name) {
	const filename = shared('ui', 'layout_editor', ...file.split('/'));
	const tail = name ? `\nthis.${name} = ${name};` : '';
	vm.runInContext(fs.readFileSync(filename, 'utf8') + tail, context, { filename });
}

/** A browser that records what the page asks of it. */
function browser({ search = '', framed = false, resizable = true } = {}) {
	const log = { events: [], scripts: [], fetched: [], posted: [], timers: [], blobs: [] };
	const context = vm.createContext({});
	context.window = context;
	context.location = { href: EDITOR + search, search, origin: 'https://ergopti.fr' };
	context.parent = framed
		? { postMessage: (message, origin) => log.posted.push([plain(message), origin]) }
		: context;
	context.Blob = Blob;
	context.URLSearchParams = URLSearchParams;
	context.URL = class extends URL {
		static createObjectURL(blob) {
			log.blobs.push(blob);
			return `blob:${log.blobs.length}`;
		}
		static revokeObjectURL(url) {
			log.events.push(`revoke ${url}`);
		}
	};
	context.setTimeout = (run_, delay) => log.timers.push([run_, delay]);
	context.document = fakeDocument(log);
	log.files = {};
	context.fetch = async (url) => {
		const at = String(url);
		log.fetched.push(at);
		if (log.files[at] instanceof Error) throw log.files[at];
		const body = log.files[at];
		return {
			ok: body !== undefined,
			status: body === undefined ? 404 : 200,
			json: async () => JSON.parse(body),
			text: async () => String(body),
			arrayBuffer: async () => new Uint8Array(body).buffer
		};
	};
	if (resizable)
		context.ResizeObserver = class {
			constructor(callback) {
				log.resize = callback;
			}
			observe(target) {
				log.observed = target;
			}
		};
	return { context, log };
}

function fakeDocument(log) {
	return {
		createElement(tag) {
			const element = { tag };
			element.click = () => log.events.push(`click ${element.download}`);
			element.remove = () => log.events.push('remove');
			return element;
		},
		body: {
			append: (element) => log.events.push(`append ${element.tag} ${element.href}`)
		},
		head: {
			append(script) {
				log.scripts.push(`${script.tag} ${script.src}`);
				queueMicrotask(() => (log.broken === script.src ? script.onerror() : script.onload()));
			}
		},
		documentElement: { scrollHeight: 640 },
		getElementById: (id) => ({ id })
	};
}

/** The page mounted over a fake browser; `host` is what it gave the editor. */
function mount(options = {}) {
	const { context, log } = browser(options);
	const page = { openLayout: (...args) => log.events.push(['open', ...args]) };
	context.LayoutEditorPage = {
		mount(root, host) {
			log.root = root;
			log.host = host;
			return page;
		}
	};
	const store = { kept: true };
	context.LayoutEditorWorkspace = {
		indexedDbStore(win) {
			log.storeOf = win;
			if (options.storeError) throw options.storeError;
			return store;
		}
	};
	context.LAYOUT_ANALYSIS_FILES = {
		takeEditorHandoff: () => options.handed || null,
		takeEditorIntent: () => options.intent || null,
		handOff: (layout) => log.events.push(['handOff', layout]),
		handOffToOptimizer: (id) => log.events.push(['optimizer', id]),
		OPEN_COMPARER_MESSAGE: 'open-comparer',
		OPEN_OPTIMIZER_MESSAGE: 'open-optimizer'
	};
	run(context, 'lua_runner.js', 'LayoutLuaRunner');
	run(context, '_generated/kbd_setup_stub.js', 'LayoutKbdSetupStub');
	context.LayoutKlcGenerator = { klc: true };
	run(context, 'standalone.js');
	return { context, log, store, page, host: log.host };
}

// ===============================
// ======= 1/ Downloads ==========
// ===============================

test('a saved text file is downloaded as UTF-8 under its name', async () => {
	const { host, log } = mount();
	host.saveFile('mine.toml', 'é = 1', 'application/toml');
	assert.deepEqual(log.events, ['append a blob:1', 'click mine.toml', 'remove']);
	assert.equal(log.blobs[0].type, 'application/toml;charset=utf-8');
	assert.equal(await log.blobs[0].text(), 'é = 1');
	const [[later, delay]] = log.timers;
	assert.equal(delay, 0);
	later();
	assert.equal(log.events.at(-1), 'revoke blob:1');
});

test('saved bytes keep their media type and content', async () => {
	const { host, log } = mount();
	host.saveBinary('pack.zip', new Uint8Array([80, 75]), 'application/zip');
	assert.equal(log.blobs[0].type, 'application/zip');
	assert.deepEqual([...new Uint8Array(await log.blobs[0].arrayBuffer())], [80, 75]);
	assert(log.events.includes('click pack.zip'));
});

// ====================================
// ======= 2/ What is fetched =========
// ====================================

const INDEX = JSON.stringify({
	layouts: [
		{ id: 'a', name: 'A', file: 'a.toml', keycode_convention: 'iso' },
		{ id: 'b', name: 'B', file: 'b.toml', keycode_convention: 'ansi' }
	]
});

test('the layouts a layer can be filled from are the registry of the site', async () => {
	const { host, log } = mount();
	Object.assign(log.files, {
		[`${REGISTRY}/index.json`]: INDEX,
		[`${REGISTRY}/a.toml`]: 'text a',
		[`${REGISTRY}/b.toml`]: 'text b'
	});
	assert.deepEqual(plain(await host.loadSources()), [
		{ id: 'a', name: 'A', convention: 'iso', text: 'text a' },
		{ id: 'b', name: 'B', convention: 'ansi', text: 'text b' }
	]);
});

test('a missing registry index or layout is named', async () => {
	const { host, log } = mount();
	const refusal = (path) => (error) => {
		assert.deepEqual(plain(error), { code: 'registry_unavailable', path });
		return true;
	};
	await assert.rejects(host.loadSources(), refusal('404'));
	log.files[`${REGISTRY}/index.json`] = INDEX;
	log.files[`${REGISTRY}/a.toml`] = 'text a';
	await assert.rejects(host.loadSources(), refusal('b.toml'));
});

/** Serves every file the export assets are made of, and records the assembly. */
function serveExports({ context, log }) {
	for (const name of context.LayoutLuaRunner.MODULES)
		log.files[`${SHARED}/${context.LayoutLuaRunner.modulePath(name)}`] = `-- ${name}`;
	log.files[`${XKB}/key_sym.json`] = '{"a":"agrave"}';
	log.files[`${XKB}/xkb_symbols.txt`] = 'symbols';
	log.files[`${XKB}/xkb_types.txt`] = 'types';
	log.assembled = [];
	context.LayoutLuaRunner.assets = (scope, data, generator) => {
		log.assembled.push({ scope, data: plain(data), generator });
		return { ready: log.assembled.length };
	};
}

test('the export assets load on the first download only', async () => {
	const page = mount();
	const { host, log, context } = page;
	serveExports(page);
	assert.deepEqual(log.scripts, [], 'nothing is loaded with the page');
	assert.deepEqual(log.fetched, []);
	const [first, second] = [host.exportAssets(), host.exportAssets()];
	assert.equal(await first, await second);
	assert.equal(await host.exportAssets(), await first);
	assert.deepEqual(log.scripts, [
		'script ../vendor/fengari-web.js',
		'script _generated/klc_generator.js'
	]);
	const [{ scope, data, generator }] = log.assembled;
	assert.equal(log.assembled.length, 1);
	assert.equal(scope, vm.runInContext('window', context));
	assert.equal(generator, context.LayoutKlcGenerator);
	const names = plain(context.LayoutLuaRunner.MODULES);
	assert(names.length > 0);
	assert.deepEqual(data, {
		sources: Object.fromEntries(names.map((name) => [name, `-- ${name}`])),
		keysyms: { a: 'agrave' },
		template: 'symbols',
		types: 'types'
	});
});

test('a script that does not load refuses the download, and the next click retries', async () => {
	const page = mount();
	const { host, log } = page;
	serveExports(page);
	log.broken = '_generated/klc_generator.js';
	await assert.rejects(host.exportAssets(), (error) => {
		assert.deepEqual(plain(error), {
			code: 'export_assets_unavailable',
			path: '_generated/klc_generator.js'
		});
		return true;
	});
	log.broken = null;
	assert.deepEqual(plain(await host.exportAssets()), { ready: 1 });
});

test('a data file the site lacks is named, and the next click retries', async () => {
	const page = mount();
	const { host, log } = page;
	serveExports(page);
	const types = log.files[`${XKB}/xkb_types.txt`];
	delete log.files[`${XKB}/xkb_types.txt`];
	await assert.rejects(host.exportAssets(), (error) => {
		assert.deepEqual(plain(error), {
			code: 'export_assets_unavailable',
			path: '/dev/ergopti/linux/xkb_generation/data/xkb_types.txt'
		});
		return true;
	});
	log.files[`${XKB}/xkb_types.txt`] = types;
	assert.deepEqual(plain(await host.exportAssets()), { ready: 1 });
});

test('the Windows installer is the file the site serves beside the editor', async () => {
	const { host, log, context } = mount();
	const url = `${SHARED}/${context.LayoutKbdSetupStub.path}`;
	log.files[url] = [77, 90, 1];
	const bytes = await host.setupStub();
	assert.deepEqual(log.fetched, [url]);
	assert.deepEqual([...bytes], [77, 90, 1]);
	assert.equal(Object.prototype.toString.call(bytes), '[object Uint8Array]');
});

test('an installer that is missing or unreachable is refused by its path', async () => {
	const { host, log, context } = mount();
	const url = `${SHARED}/${context.LayoutKbdSetupStub.path}`;
	const refusal = (error) => {
		assert.deepEqual(plain(error), {
			code: 'kbd_setup_stub_unavailable',
			path: new URL(url).pathname
		});
		return true;
	};
	await assert.rejects(host.setupStub(), refusal);
	log.files[url] = new Error('offline');
	await assert.rejects(host.setupStub(), refusal);
});

// ====================================================
// ======= 3/ Locale, tabs, Studio and height =========
// ====================================================

test('the site gives the locale as two letters in the address', () => {
	assert.equal(mount({ search: '?lang=de' }).context._i18n_locale, 'de');
	for (const search of ['', '?lang=', '?lang=DE', '?lang=deu', '?lang=a1', '?other=de'])
		assert.equal('_i18n_locale' in mount({ search }).context, false, search);
});

test('the page mounts on its root, starts from Ergopti and keeps its tabs', () => {
	const { context, log, host, store, page } = mount();
	assert.deepEqual(plain(log.root), { id: 'layout-editor' });
	assert.equal(host.startFrom, 'ergopti');
	assert.equal(log.storeOf, vm.runInContext('window', context));
	assert.equal(host.workspace, store);
	assert.equal(context.layoutEditor, page);
});

test('a browser that keeps nothing still edits, and says why at each use', async () => {
	const storeError = new Error('workspace_store_unavailable');
	const { host } = mount({ storeError });
	await assert.rejects(host.workspace.load(), (error) => error === storeError);
	await assert.rejects(host.workspace.save('x'), (error) => error === storeError);
});

test('alone in its tab, the page offers no comparison nor optimization', () => {
	const { host, log } = mount();
	assert.equal(host.compare, undefined);
	assert.equal(host.optimize, undefined);
	assert.deepEqual(log.posted, []);
	assert.equal(log.observed, undefined);
});

test('framed by the Studio, a layout is handed over and the Studio asked for', () => {
	const { host, log } = mount({ framed: true });
	const layout = { id: 'mine' };
	log.posted.length = 0;
	host.compare(layout);
	host.optimize(layout);
	assert.deepEqual(log.events, [
		['handOff', layout],
		['optimizer', 'mine']
	]);
	assert.deepEqual(log.posted, [
		[{ type: 'open-comparer' }, 'https://ergopti.fr'],
		[{ type: 'open-optimizer' }, 'https://ergopti.fr']
	]);
});

test('a layout the optimizer handed over opens, with its download when asked', () => {
	const handed = { id: 'best' };
	assert.deepEqual(mount({ handed }).log.events, [['open', handed, undefined]]);
	assert.deepEqual(mount({ handed, intent: 'download' }).log.events, [
		['open', handed, 'download']
	]);
	assert.deepEqual(mount({ intent: 'download' }).log.events, []);
});

test('the framing page gets the height on load and at every resize', () => {
	const { context, log } = mount({ framed: true });
	const height = (value) => [{ type: 'ergopti-layout-editor:height', height: value }, '*'];
	// Asked before the first drawing, the height would cost a whole layout.
	assert.deepEqual(log.posted, []);
	assert.equal(log.observed, context.document.body);
	// A browser calls a new observer once by itself, after its first layout.
	log.resize();
	assert.deepEqual(log.posted, [height(640)]);
	context.document.documentElement.scrollHeight = 900;
	log.resize();
	assert.deepEqual(log.posted, [height(640), height(900)]);
});

test('a browser without ResizeObserver still sends the height once', () => {
	const { log } = mount({ framed: true, resizable: false });
	assert.equal(log.posted.length, 1);
});
