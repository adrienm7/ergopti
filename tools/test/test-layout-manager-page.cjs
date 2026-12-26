// tools/test/test-layout-manager-page.cjs

/**
 * ==============================================================================
 * MODULE: Layout Manager Page Regression
 * DESCRIPTION:
 * Executes the shared layout manager page (_shared/ui/layout_manager) against
 * a minimal DOM and drives it through the host protocol every driver speaks.
 * Pins what the page decides for all three drivers: the status of each
 * registry layout (available, installed, update, built in, provided by a
 * bundle, removed from the registry), the buttons each status offers, the
 * catalogue line with its error, the result line, the busy state, and that
 * the page only ever posts the allowlisted actions. Every string it shows
 * must exist in every locale. The layout editor's own window
 * (_shared/ui/layout_editor_window) is driven the same way: its host actions,
 * its strings and the install payload it forwards.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const repoPaths = require('../lib/repo-paths.cjs');
const SHARED = path.resolve(__dirname, '../../apps/ergoptia/src/_shared');
const PAGE = path.join(SHARED, 'ui/layout_manager');
const source = fs.readFileSync(path.join(PAGE, 'script.js'), 'utf8');
const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const hostBridge = fs.readFileSync(path.join(SHARED, 'ui/host_bridge.js'), 'utf8');
const EDITOR_PAGE = path.join(SHARED, 'ui/layout_editor_window');
const editorSource = fs.readFileSync(path.join(EDITOR_PAGE, 'script.js'), 'utf8');
const editorHtml = fs.readFileSync(path.join(EDITOR_PAGE, 'index.html'), 'utf8');
const infoPopoverSource = fs.readFileSync(
	path.join(SHARED, 'ui/layout_analysis/info_popover.js'),
	'utf8'
);
// The scripts the Studio window reads « Ma frappe » with (index.html loads them
// before script.js): the analysis engine and the keystats key reader.
const studioReaderPreludes = [
	'ui/layout_analysis/analysis_engine.js',
	'ui/metrics_typing/_generated/keystats_tokens.js',
	'ui/metrics_typing/key_tokens.js'
].map((file) => ({ source: fs.readFileSync(path.join(SHARED, file), 'utf8'), filename: file }));
const LOCALE_DIR = path.join(SHARED, 'core/i18n/data/locales');
const LOCALES = [
	'ar',
	'cs',
	'da',
	'de',
	'en',
	'es',
	'fr',
	'he',
	'hi',
	'it',
	'ja',
	'ko',
	'nl',
	'no',
	'pl',
	'pt',
	'ru',
	'sv',
	'tr',
	'uk',
	'zh'
];

/**
 * Reads one locale file as a flat key -> string map.
 * @param {string} code
 * @returns {Object<string, string>}
 */
function locale(code) {
	return fillCatalogue(
		JSON.parse(
			fs.readFileSync(path.join(LOCALE_DIR, code + '.json'), 'utf8').replace(/^\uFEFF/, '')
		)
	);
}

// ==============================
// ==============================
// ======= 1/ Minimal DOM =======
// ==============================
// ==============================

/**
 * Builds a fresh page with every id declared in its index.html.
 * @param {{html: string, source: string, bridge: string}} [page] - The layout
 *   manager page by default.
 * @returns {{context: object, byId: Map, messages: Array}}
 */
function loadPage(page = { html, source, bridge: 'layout_manager_bridge' }) {
	const byId = new Map();
	const i18nElements = [];
	const messages = [];
	// Whether an element tree holds an element.
	const holds = (root, target) =>
		root === target || root.children.some((child) => holds(child, target));

	function makeElement(tag) {
		const classes = new Set();
		const listeners = {};
		const el = {
			tagName: tag.toUpperCase(),
			textContent: '',
			hidden: false,
			disabled: false,
			title: '',
			type: '',
			dataset: {},
			children: [],
			attributes: {},
			get className() {
				return [...classes].join(' ');
			},
			set className(value) {
				classes.clear();
				for (const name of String(value).split(/\s+/).filter(Boolean)) classes.add(name);
			},
			classList: {
				toggle(name, on) {
					if (on) classes.add(name);
					else classes.delete(name);
				},
				contains: (name) => classes.has(name)
			},
			get firstChild() {
				return el.children[0] || null;
			},
			appendChild(child) {
				el.children.push(child);
				return child;
			},
			removeChild(child) {
				el.children.splice(el.children.indexOf(child), 1);
				// As a browser does, a removed element takes the focus away with it.
				if (holds(child, document.activeElement)) document.activeElement = document.body;
				return child;
			},
			focus() {
				document.activeElement = el;
			},
			getAttribute: (name) => el.attributes[name],
			setAttribute: (name, value) => {
				el.attributes[name] = String(value);
			},
			addEventListener(type, fn) {
				(listeners[type] = listeners[type] || []).push(fn);
			},
			click() {
				for (const fn of listeners.click || []) fn({ type: 'click' });
			}
		};
		return el;
	}

	for (const match of page.html.matchAll(/<(\w+)[^>]*?\bid="([^"]+)"[^>]*>/g)) {
		byId.set(match[2], makeElement(match[1]));
	}
	for (const match of page.html.matchAll(/<(\w+)[^>]*?data-i18n="([^"]+)"[^>]*>/gs)) {
		const id = /\bid="([^"]+)"/.exec(match[0]);
		const el = id ? byId.get(id[1]) : makeElement(match[1]);
		el.attributes['data-i18n'] = match[2];
		i18nElements.push(el);
	}

	const events = [];
	const body = makeElement('body');
	const document = {
		title: '',
		body,
		activeElement: body,
		// The page's declared language, the formatter's last resort.
		documentElement: { lang: (/<html lang="([^"]+)"/.exec(page.html) || [])[1] },
		events,
		dispatchEvent: (event) => events.push(event),
		getElementById: (id) => byId.get(id) || null,
		createElement: makeElement,
		// The Comparer's markup adds placeholders and option prefixes; this
		// fake markup carries none of them.
		querySelectorAll: (selector) => {
			if (selector === '[data-i18n-placeholder]' || selector === 'select[data-i18n-option-prefix]')
				return [];
			assert.equal(selector, '[data-i18n]');
			return i18nElements;
		},
		// Scripts run while the page is still loading, as in a WebView.
		readyState: 'loading',
		listeners: [],
		addEventListener: (type, listener) => events.listeners.push({ type, listener })
	};
	events.listeners = [];
	const window = {
		events: [],
		// Every host seeds the interface language before the page's scripts.
		_i18n_locale: 'locale' in page ? page.locale : 'en',
		dispatchEvent: (event) => window.events.push(event),
		webkit: {
			messageHandlers: {
				[page.bridge]: { postMessage: (payload) => messages.push(payload) }
			}
		}
	};
	const context = vm.createContext({
		LayoutSourceIO: { base64: (bytes) => Buffer.from(bytes).toString('base64') },
		window,
		document,
		console: page.console || console,
		setTimeout: (fn) => fn(),
		TextDecoder,
		Event: class Event {
			constructor(type) {
				this.type = type;
			}
		},
		CustomEvent: class CustomEvent {
			constructor(type, init) {
				this.type = type;
				this.detail = init && init.detail;
			}
		},
		atob: (text) => Buffer.from(text, 'base64').toString('binary'),
		btoa: (text) => Buffer.from(text, 'binary').toString('base64')
	});
	// Every page loads page_locale.js first, which owns the root lang and dir.
	vm.runInContext(fs.readFileSync(path.join(SHARED, 'ui/page_locale.js'), 'utf8'), context, {
		filename: 'page_locale.js'
	});
	vm.runInContext(hostBridge, context, { filename: 'host_bridge.js' });
	for (const prelude of page.preludes || [])
		vm.runInContext(prelude.source, context, { filename: prelude.filename });
	vm.runInContext(page.source, context, { filename: 'script.js' });
	return { context, byId, messages, window, document };
}

/** The layout editor's own window, as the hosts open it. */
function loadEditorPage(options = {}) {
	return loadPage({
		...options,
		html: editorHtml,
		source: editorSource,
		bridge: 'layout_editor_window_bridge',
		// The page's own Studio formatter (index.html loads it before script.js);
		// a browser makes its top-level var a window property, as the second line does.
		preludes: [
			{ source: infoPopoverSource, filename: 'info_popover.js' },
			{
				source: 'window.LAYOUT_ANALYSIS_INFO = LAYOUT_ANALYSIS_INFO;',
				filename: 'window-binding.js'
			},
			...studioReaderPreludes
		]
	});
}

/** A copy of a value made in the page realm, comparable with plain objects. */
function plain(value) {
	return JSON.parse(JSON.stringify(value));
}

/** Collects the text of an element tree. */
function textOf(el) {
	return [el.textContent, ...el.children.map(textOf)].join(' ');
}

/** Finds every descendant matching a predicate. */
function findAll(el, predicate, out = []) {
	for (const child of el.children) {
		if (predicate(child)) out.push(child);
		findAll(child, predicate, out);
	}
	return out;
}

const index = {
	layouts: [
		{
			id: 'ergopti',
			name: 'Ergopti',
			family: 'ergopti',
			version: '2.2.2',
			sha256: 'a',
			author: 'Adrien Moyaux',
			licence: 'MIT',
			homepage: 'https://ergopti.fr',
			platforms: ['linux', 'macos', 'windows']
		},
		{
			id: 'ergol',
			name: 'Ergo-L',
			family: 'ergol',
			version: '1.0.2',
			sha256: 'b',
			author: 'NuclearSquid',
			licence: 'WTFPL',
			homepage: 'https://ergol.org',
			platforms: ['linux', 'macos', 'windows']
		},
		{
			id: 'fresh',
			name: 'Fresh',
			family: 'fresh',
			version: '3.0.0',
			sha256: 'c',
			author: 'Someone',
			licence: 'MIT',
			homepage: 'https://example.org',
			platforms: ['linux', 'macos', 'windows']
		},
		{
			id: 'maconly',
			name: 'Mac only',
			family: 'mac',
			version: '1.0.0',
			sha256: 'd',
			author: 'Someone',
			licence: 'MIT',
			homepage: 'http://insecure.example.org',
			platforms: ['macos']
		}
	]
};

const strings = locale('en');
let failures = 0;
let passes = 0;

// The checks that settle a page promise; the summary waits for them.
const pending = [];

function check(name, fn) {
	const fail = (err) => {
		failures += 1;
		console.error(`  FAIL ${name}\n       ${String(err.message).split('\n').join('\n       ')}`);
	};
	const pass = () => {
		passes += 1;
		console.log(`  ok   ${name}`);
	};
	try {
		const result = fn();
		if (result && typeof result.then === 'function') pending.push(result.then(pass, fail));
		else pass();
	} catch (err) {
		fail(err);
	}
}

// The shortcut menu file each host names in its state, as
// the host test below checks in the host sources.
const SHORTCUT_MENU = {
	windows: 'shortcuts/menu.ahk',
	macos: 'shortcuts/menu.lua',
	linux: 'shortcuts/menu.lua'
};

// What each host declares beside install and select (state.capabilities):
// Windows installs for all users the shipped layouts whose source it ships
// (Ergopti), registering the DLLs the page builds from it, macOS adds any installed
// layout to the input sources, Linux does it through « Use ». Pinned to the hosts'
// declarations below.
/**
 * The registry ids the Linux pkexec installer covers, read from the keys of
 * system_install.lua M.LAYOUTS, sorted as its M.ids() returns them.
 * @returns {string[]}
 */
function linuxSystemIds() {
	const source = fs.readFileSync(
		repoPaths.abs('ergoptia.linux', 'layouts/engine/registry/system_install.lua'),
		'utf8'
	);
	const layouts = /^M\.LAYOUTS = \{\n([\s\S]*?)\n\}/m.exec(source);
	assert.ok(layouts, 'system_install.lua declares M.LAYOUTS');
	return [...layouts[1].matchAll(/^\t([a-z_]+) = \{/gm)].map((match) => match[1]).sort();
}

const CAPABILITIES = {
	windows: {
		install_system: {
			scope: 'listed',
			ids: ['ergopti'],
			reason: 'layout_manager.reason_system_install_windows'
		},
		add_source: { scope: 'none', reason: 'layout_manager.reason_add_source_windows' }
	},
	macos: {
		install_system: { scope: 'none', reason: 'layout_manager.reason_system_install_macos' },
		add_source: { scope: 'all' }
	},
	linux: {
		install_system: {
			scope: 'listed',
			ids: linuxSystemIds(),
			reason: 'layout_manager.reason_system_install_linux'
		},
		add_source: { scope: 'none', reason: 'layout_manager.reason_add_source_linux' }
	}
};

// What a Flatpak or an AppImage greys Linux « Install for all users » with
// (system_install.lua M.capability), in place of the pinned capability.
const LINUX_SANDBOX_REASON = 'layout_manager.reason_system_install_linux_sandbox';

console.log('Layout manager page');

// =======================
// =======================
// ======= 2/ Rows =======
// =======================
// =======================

// The window fixture the accessibility walks and screen readers open: a state
// the page refuses leaves it without a row, and every reader run unreached.
check(
	'the window fixture sends a state the page renders, with the Windows declarations',
	async () => {
		const fixture = require('./browser/app-windows-fixtures.cjs').WINDOWS.find(
			(window) => window.id === 'layout_manager'
		);
		assert.ok(fixture, 'the layout_manager window fixture exists');
		let sent = null;
		const sandbox = {
			window: { initData: (data) => (sent = data) },
			fetch: async () => ({ json: async () => ({}) })
		};
		const host = vm.runInNewContext('(' + fixture.host.toString() + ')', sandbox);
		await host({ action: 'ready' });
		assert.ok(sent && sent.state, 'the fixture host answers ready with a state');
		assert.equal(sent.state.platform, 'windows');
		assert.deepEqual(JSON.parse(JSON.stringify(sent.state.capabilities)), CAPABILITIES.windows);
		const { context } = loadPage();
		assert.ok(context.layoutRows(sent.state).length > 0, 'the page renders the fixture rows');
	}
);

check('every status is decided from the host state, per platform', () => {
	const { context } = loadPage();
	const rows = context.layoutRows({
		platform: 'windows',
		shortcut_menu_path: SHORTCUT_MENU.windows,
		capabilities: CAPABILITIES.windows,
		index,
		installed: {
			ergol: { id: 'ergol', name: 'Ergo-L', version: '1.0.1', sha256: 'old' },
			fresh: { id: 'fresh', name: 'Fresh', version: '3.0.0', sha256: 'c' },
			gone: { id: 'gone', name: 'Gone', version: '0.1.0', sha256: 'e' }
		},
		builtin: { ergopti: true },
		active: 'fresh'
	});
	const byId = Object.fromEntries(rows.map((row) => [row.id, row]));
	assert.deepEqual(
		[...rows].map((row) => row.id),
		['ergopti', 'ergol', 'fresh', 'gone'],
		'maconly is not published for windows'
	);
	assert.equal(byId.ergopti.status, 'builtin');
	assert.deepEqual([...byId.ergopti.actions], ['select', 'install_system', 'add_source']);
	assert.deepEqual(
		plain(byId.ergopti.blocked),
		{ add_source: 'layout_manager.reason_add_source_windows' },
		'Windows installs Ergopti for all users and greys the rest with its reason'
	);
	assert.equal(byId.ergol.status, 'update');
	assert.deepEqual(
		[...byId.ergol.actions],
		['update', 'select', 'uninstall', 'install_system', 'add_source']
	);
	assert.deepEqual(
		plain(byId.ergol.blocked),
		{
			install_system: 'layout_manager.reason_system_install_windows',
			add_source: 'layout_manager.reason_add_source_windows'
		},
		'a layout outside the declared ids is greyed with the declared reason'
	);
	assert.equal(byId.ergol.installedVersion, '1.0.1');
	assert.equal(byId.fresh.status, 'installed');
	assert.equal(byId.fresh.active, true);
	assert.deepEqual(
		[...byId.fresh.actions],
		['uninstall', 'install_system', 'add_source'],
		'the active layout is not offered again'
	);
	assert.equal(byId.gone.removed, true, 'an installed layout the registry dropped stays listed');
	assert.deepEqual(
		[...byId.gone.actions],
		['select', 'uninstall', 'add_source'],
		'a layout the catalogue dropped cannot be installed for all users'
	);

	const mac = context.layoutRows({
		platform: 'macos',
		shortcut_menu_path: SHORTCUT_MENU.macos,
		capabilities: CAPABILITIES.macos,
		index,
		installed: {},
		provided: { ergopti: 'bundle' }
	});
	const macById = Object.fromEntries(mac.map((row) => [row.id, row]));
	assert.equal(macById.ergopti.status, 'provided');
	assert.deepEqual([...macById.ergopti.actions], [], 'a bundle-provided layout offers no action');
	assert.equal(macById.ergol.status, 'available');
	assert.deepEqual([...macById.ergol.actions], ['install', 'install_system']);
	assert.deepEqual(plain(macById.ergol.blocked), {
		install_system: 'layout_manager.reason_system_install_macos'
	});
	const macInstalled = context
		.layoutRows({
			platform: 'macos',
			shortcut_menu_path: SHORTCUT_MENU.macos,
			capabilities: CAPABILITIES.macos,
			index,
			installed: { ergol: { id: 'ergol', name: 'Ergo-L', version: '1.0.0', sha256: 'b' } }
		})
		.find((row) => row.id === 'ergol');
	assert.ok(
		macInstalled.actions.includes('add_source') && !('add_source' in macInstalled.blocked),
		'macOS adds any installed layout to the input sources'
	);
	assert.equal(macById.maconly.homepage, '', 'only an https homepage is offered');
	assert.deepEqual([...context.layoutRows(null)], []);
});

// ========================================
// ========================================
// ======= 3/ Rendering and actions =======
// ========================================
// ========================================

check('a built-in layout is recognised when the Windows host sends its flag as 1', () => {
	const { context } = loadPage();
	const rows = context.layoutRows({
		platform: 'windows',
		shortcut_menu_path: SHORTCUT_MENU.windows,
		capabilities: CAPABILITIES.windows,
		index,
		installed: {},
		builtin: { ergopti: 1 }
	});
	assert.equal(rows.find((row) => row.id === 'ergopti').status, 'builtin');
});

check('extension updates remain visible when the layout bytes did not change', () => {
	const { context } = loadPage();
	const entry = { ...index.layouts[1], extension: { sha256: 'new-content', files: [] } };
	const rows = context.layoutRows({
		platform: 'windows',
		shortcut_menu_path: SHORTCUT_MENU.windows,
		capabilities: CAPABILITIES.windows,
		index: { layouts: [entry] },
		installed: { ergol: { ...entry, extension: { sha256: 'old-content', files: [] } } }
	});
	assert.equal(rows[0].status, 'update');
	assert.ok(rows[0].actions.includes('update'));
});

check('the shortcut menu counted is the file the host names, never a platform guess', () => {
	const { context } = loadPage();
	const entry = {
		...index.layouts[1],
		extension: { sha256: 'payload', files: [{ path: 'shortcuts/menu.lua' }] }
	};
	const count = (shortcutMenuPath) =>
		context.layoutRows({
			platform: 'windows',
			shortcut_menu_path: shortcutMenuPath,
			capabilities: CAPABILITIES.windows,
			index: { layouts: [entry] },
			installed: {}
		})[0].shortcuts;
	assert.equal(count('shortcuts/menu.lua'), 1, 'the named file is counted');
	assert.equal(count('shortcuts/menu.ahk'), 0, 'another host file is not');
	assert.throws(
		() => context.layoutRows({ platform: 'windows', index: { layouts: [entry] }, installed: {} }),
		/shortcut_menu_path/,
		'a host that names no shortcut menu file is refused'
	);
});

check(
	'optional content is counted for the host and never presented as automatically enabled',
	() => {
		for (const platform of ['windows', 'macos', 'linux']) {
			const { byId, messages, window } = loadPage();
			const entry = {
				...index.layouts[1],
				extension: {
					sha256: 'payload',
					files: [
						{ path: 'ergol.keylayout' },
						{ path: 'manifest.toml' },
						{ path: 'hotstrings/rolls.toml' },
						{ path: 'hotstrings/sfbs.toml' },
						{ path: 'shortcuts/menu.ahk' },
						{ path: 'shortcuts/menu.lua' }
					]
				}
			};
			window.initData({
				strings,
				state: {
					platform,
					shortcut_menu_path: SHORTCUT_MENU[platform],
					capabilities: CAPABILITIES[platform],
					index: { layouts: [entry] },
					installed: {}
				}
			});
			const text = textOf(byId.get('layout-list'));
			assert.ok(
				text.includes(
					strings['layout_manager.extension_content'].replace('%s', '2').replace('%s', '1')
				)
			);
			assert.ok(text.includes(strings['layout_manager.extension_opt_in']));
			assert.deepEqual(plain(messages), [{ action: 'ready' }]);
		}
	}
);

check('the page renders the rows and posts the action of each button', () => {
	const { context, byId, messages, window } = loadPage();
	assert.deepEqual(plain(messages), [{ action: 'ready' }], 'the page announces itself');
	window.initData({
		strings,
		state: {
			platform: 'linux',
			shortcut_menu_path: SHORTCUT_MENU.linux,
			capabilities: CAPABILITIES.linux,
			index,
			source: 'network',
			error: null,
			installed: {},
			active: ''
		}
	});
	const list = byId.get('layout-list');
	assert.equal(list.children.length, 3);
	assert.ok(textOf(list).includes(strings['layout_manager.status_available']));
	assert.ok(
		textOf(list).includes(strings['layout_manager.meta_author'].replace('%s', 'Adrien Moyaux'))
	);
	assert.equal(byId.get('catalogue-status').textContent, strings['layout_manager.source_network']);
	assert.equal(byId.get('empty').hidden, true);

	const install = findAll(list, (el) => el.dataset.action === 'install')[1];
	install.click();
	assert.deepEqual(plain(messages[messages.length - 1]), { action: 'install', id: 'ergol' });
	const homepage = findAll(list, (el) => el.dataset.action === 'open_homepage')[0];
	homepage.click();
	assert.deepEqual(plain(messages[messages.length - 1]), {
		action: 'open_homepage',
		id: 'ergopti'
	});
	byId.get('btn-refresh').click();
	assert.deepEqual(plain(messages[messages.length - 1]), { action: 'refresh' });
	byId.get('btn-close').click();
	assert.deepEqual(plain(messages[messages.length - 1]), { action: 'close' });
	assert.throws(() => context.send('delete_everything'), /unknown action/);
});

// The tray's per-platform install rows moved here (maintainer decision,
// 2026-12-20): install for all users and add to the input sources, declared by
// each host, greyed with the host's reason where it cannot.
check(
	'a declared action runs for the listed layouts and is greyed with its reason elsewhere',
	() => {
		const { byId, window, messages } = loadPage();
		window.initData({
			strings,
			state: {
				platform: 'windows',
				shortcut_menu_path: SHORTCUT_MENU.windows,
				capabilities: CAPABILITIES.windows,
				index,
				installed: {},
				builtin: { ergopti: true },
				active: ''
			}
		});
		const list = byId.get('layout-list');
		const buttons = findAll(list, (el) => el.dataset.action === 'install_system');
		const ergopti = buttons.find((el) => !el.disabled);
		assert.ok(ergopti, 'the Ergopti package can be installed for all users');
		assert.equal(textOf(ergopti), strings['layout_manager.btn_install_system']);
		ergopti.click();
		assert.deepEqual(plain(messages[messages.length - 1]), {
			action: 'install_system',
			id: 'ergopti'
		});
		const greyed = buttons.filter((el) => el.disabled);
		assert.ok(greyed.length >= 1, 'another layout greys the action');
		for (const button of greyed) {
			const noteId = button.getAttribute('aria-describedby');
			assert.ok(noteId, 'a greyed action points to its reason');
			const note = findAll(list, (el) => el.id === noteId)[0];
			assert.ok(note, 'the reason is on the page');
			assert.equal(textOf(note), strings['layout_manager.reason_system_install_windows']);
		}
		const addSource = findAll(list, (el) => el.dataset.action === 'add_source');
		assert.ok(addSource.length > 0 && addSource.every((el) => el.disabled));
	}
);

check('a host that declares no capability, or a free-text reason, is refused', () => {
	const { context } = loadPage();
	const state = (capabilities) => ({
		platform: 'linux',
		shortcut_menu_path: SHORTCUT_MENU.linux,
		capabilities,
		index,
		installed: {}
	});
	assert.throws(() => context.layoutRows(state(undefined)), /declare its capabilities/);
	assert.throws(
		() => context.layoutRows(state({ install_system: { scope: 'all' } })),
		/declare add_source/
	);
	assert.throws(
		() =>
			context.layoutRows(
				state({ ...CAPABILITIES.linux, add_source: { scope: 'none', reason: 'Plain text' } })
			),
		/layout_manager\.reason_\* key/
	);
	assert.throws(
		() => context.layoutRows(state({ ...CAPABILITIES.linux, add_source: { scope: 'some' } })),
		/all, none or listed/
	);
});

check('the capabilities pinned here are the ones each host declares', () => {
	const read = (rel) => fs.readFileSync(path.join(SHARED, '..', rel), 'utf8');
	const lua = (platform, file, pinned = CAPABILITIES[platform]) => {
		const text = read(file);
		for (const [action, capability] of Object.entries(pinned)) {
			const fields = [`scope = "${capability.scope}"`];
			if (capability.reason) fields.push(`reason = "${capability.reason}"`);
			assert.ok(
				text.includes(`${action} = { ${fields.join(', ')} }`),
				`${file} declares ${action} as pinned here`
			);
		}
	};
	lua('macos', 'macos/layouts/engine/registry/registry.lua');
	const { install_system: linuxSystem, ...linuxRest } = CAPABILITIES.linux;
	lua('linux', 'linux/layouts/engine/registry/registry.lua', linuxRest);
	// Linux lists the Ergopti variants its pkexec installer covers
	// (system_install.lua M.LAYOUTS); a Flatpak or an AppImage greys them all.
	const systemInstall = read('linux/layouts/engine/registry/system_install.lua');
	assert.ok(
		systemInstall.includes(
			`return { scope = "listed", ids = M.ids(), reason = "${linuxSystem.reason}" }`
		),
		'system_install.lua lists its layouts with the pinned reason'
	);
	assert.ok(
		systemInstall.includes(`return { scope = "none", reason = "${LINUX_SANDBOX_REASON}" }`),
		'system_install.lua greys a sandboxed install with the pinned reason'
	);
	// The listed ids are the shipped catalogue's Linux layouts.
	const catalogue = repoPaths.abs('layouts.registry');
	const shipped = JSON.parse(fs.readFileSync(path.join(catalogue, 'index.json'), 'utf8')).layouts;
	assert.ok(linuxSystem.ids.length > 0, 'Linux lists layouts for « Install for all users »');
	for (const id of linuxSystem.ids)
		assert.ok(
			shipped.some((entry) => entry.id === id && entry.platforms.includes('linux')),
			`${id} is a shipped Linux layout`
		);
	const ahk = read('windows/layouts/ui/layout_manager/init.ahk');
	assert.ok(ahk.includes('"install_system", Map("scope", "listed", "ids", Ids,'));
	assert.ok(ahk.includes('"reason", "layout_manager.reason_system_install_windows"'));
	assert.ok(
		ahk.includes(
			'"add_source", Map("scope", "none", "reason", "layout_manager.reason_add_source_windows")'
		)
	);
	// The Windows host lists the shipped catalogue's Windows layouts that ship
	// their source (LayoutManager_Capabilities): the pinned ids are those.
	assert.deepEqual(CAPABILITIES.windows.install_system.ids, shippedWindowsSources());
});

// ==============================================================
// ======= Windows « Install for all users »: the DLL images =======
// ==============================================================

/**
 * The Windows layouts of the shipped catalogue that ship their layout source,
 * as the Windows host lists them for install_system.
 * @returns {string[]}
 */
function shippedWindowsSources() {
	const catalogue = repoPaths.abs('layouts.registry');
	const shipped = JSON.parse(fs.readFileSync(path.join(catalogue, 'index.json'), 'utf8'));
	return shipped.layouts
		.filter((entry) => Array.isArray(entry.platforms) && entry.platforms.includes('windows'))
		.map((entry) => entry.id)
		.filter((id) => fs.existsSync(path.join(catalogue, id, 'sources', id + '.toml')));
}

/** The shipped source of a catalogue layout, as the Windows host sends it. */
function shippedSource(id) {
	return fs.readFileSync(repoPaths.abs('layouts.registry', id, 'sources', id + '.toml'), 'utf8');
}

// The compiler scripts index.html loads before script.js: the layout editor's
// own (source_io.js and what it reads), never a second one.
const COMPILER_PRELUDES = [...html.matchAll(/<script src="([^"]+)"><\/script>/g)]
	.map((match) => match[1])
	.filter(
		(src) =>
			!['script.js', '../a11y_prefs.js', '../page_locale.js', '../host_bridge.js'].includes(src)
	)
	.map((src) => ({
		source: fs.readFileSync(path.join(PAGE, src), 'utf8'),
		filename: src
	}));

/** The layout manager page with the compiler its index.html loads. */
function loadCompilingPage(extra = {}) {
	return loadPage({
		html,
		source,
		bridge: 'layout_manager_bridge',
		preludes: COMPILER_PRELUDES,
		...extra
	});
}

// A key's text as the page shows it (_t): the key itself until a locale has it.
const shown = (key) => (typeof strings[key] === 'string' ? strings[key] : key);

const WINDOWS_STATE = {
	platform: 'windows',
	shortcut_menu_path: SHORTCUT_MENU.windows,
	capabilities: CAPABILITIES.windows,
	index,
	installed: {},
	builtin: { ergopti: true },
	active: ''
};

check(
	'(system-install-dll) the page builds with the layout editor compiler, not one of its own',
	() => {
		assert.deepEqual(
			COMPILER_PRELUDES.map((prelude) => prelude.filename).slice(-1),
			['../layout_editor/source_io.js'],
			'index.html loads the editor source I/O last, before script.js'
		);
		assert.ok(
			source.includes('LayoutSourceIO.windowsImages('),
			'script.js asks the editor compiler'
		);
		assert.ok(!/LayoutKbdDll|writeDlls/.test(source), 'script.js builds no DLL itself');
		const io = fs.readFileSync(path.join(SHARED, 'ui/layout_editor/source_io.js'), 'utf8');
		assert.ok(
			/windows: \(doc\) => windowsImages\(doc\)/.test(io),
			"the editor's « Install » sends the same images (installPayload)"
		);
	}
);

check(
	'(system-install-dll) Install for all users asks the host for the source and holds the rows',
	() => {
		const { byId, window, messages } = loadCompilingPage();
		window.initData({ strings, state: WINDOWS_STATE });
		const list = byId.get('layout-list');
		const offered = findAll(list, (el) => el.dataset.action === 'install_system' && !el.disabled);
		assert.equal(offered.length, 1, 'only Ergopti ships its source');
		offered[0].click();
		assert.deepEqual(plain(messages[messages.length - 1]), {
			action: 'install_system',
			id: 'ergopti'
		});
		const buttons = findAll(
			list,
			(el) => el.tagName === 'BUTTON' && el.dataset.action !== 'open_homepage'
		);
		assert.ok(
			buttons.length > 0 && buttons.every((el) => el.disabled),
			'no second operation meanwhile'
		);
		assert.ok(textOf(list.children[0]).includes(strings['layout_manager.busy_install']));
		assert.equal(
			byId.get('btn-refresh').disabled,
			false,
			'Refresh stays, its state clears the wait'
		);
		window.updateState(WINDOWS_STATE);
		assert.ok(
			findAll(list, (el) => el.dataset.action === 'install_system').some((el) => !el.disabled)
		);
	}
);

check('(system-install-dll) the source the host sends comes back as the four DLL images', () => {
	const { context, window, messages } = loadCompilingPage();
	window.initData({ strings, state: WINDOWS_STATE });
	const text = shippedSource('ergopti');
	window.compileSystemLayout({ id: 'ergopti', source: text });
	const sent = plain(messages[messages.length - 1]);
	assert.equal(sent.action, 'install_system');
	assert.equal(sent.id, 'ergopti');
	assert.equal(sent.dll_name, 'kbdergop', 'the DLL the source names (exports.windows.dll_name)');
	assert.deepEqual(Object.keys(sent.dlls).sort(), ['arm64', 'wow64', 'x64', 'x86']);
	for (const [arch, image] of Object.entries(sent.dlls))
		assert.equal(Buffer.from(image, 'base64').subarray(0, 2).toString('latin1'), 'MZ', arch);
	// The very bytes the editor's compiler writes for that source (windowsDlls,
	// which its « Install » and its Windows package send).
	context.__text = text;
	const editor = vm.runInContext(
		'LayoutSourceIO.windowsDlls(LayoutSourceIO.parse(__text).doc)',
		context
	);
	assert.equal(sent.dll_name, editor.dllName);
	for (const [arch, bytes] of Object.entries(editor.dlls))
		assert.equal(sent.dlls[arch], Buffer.from(bytes).toString('base64'), arch);
});

check(
	'(system-install-dll) a source the page cannot build is reported here and sent nowhere',
	() => {
		const logged = [];
		const { byId, window, messages } = loadCompilingPage({
			console: { error: (...args) => logged.push(args.join(' ')), log() {}, warn() {} }
		});
		window.initData({ strings, state: WINDOWS_STATE });
		findAll(
			byId.get('layout-list'),
			(el) => el.dataset.action === 'install_system' && !el.disabled
		)[0].click();
		const before = messages.length;
		const noWindows = shippedSource('ergopti').replace(/\n\[exports\.windows\][^[]*/, '\n');
		assert.ok(!noWindows.includes('[exports.windows]'), 'the fixture drops the Windows export');
		window.compileSystemLayout({ id: 'ergopti', source: noWindows });
		assert.equal(messages.length, before, 'no image reaches the host');
		const result = byId.get('result');
		assert.equal(result.hidden, false);
		assert.ok(result.classList.contains('is-error'));
		assert.ok(result.textContent.includes(shown('layout_manager.failure_compile')));
		assert.notEqual(result.title, '', 'the compiler refusal is the detail');
		assert.equal(logged.length, 1, 'the refusal is logged');
		assert.ok(
			findAll(byId.get('layout-list'), (el) => el.dataset.action === 'install_system').some(
				(el) => !el.disabled
			),
			'the rows are free again'
		);
		window.compileSystemLayout({ id: 'ergopti', source: 'not = [toml' });
		assert.equal(messages.length, before);
		assert.throws(() => window.compileSystemLayout({ id: 'ergopti' }), /needs an id and a source/);
	}
);

check('(system-install-dll) each registration outcome reads as its own line', () => {
	const { context } = loadPage();
	context._strings = strings;
	vm.runInContext('_strings = this._strings', context);
	const rows = [{ id: 'ergopti', name: 'Ergopti' }];
	const line = (result) => context.resultMessage({ id: 'ergopti', ...result }, rows);
	const ok = line({ action: 'install_system', ok: 1 });
	assert.equal(ok.isError, false);
	assert.equal(ok.text, shown('layout_manager.result_install_system').replace('%s', 'Ergopti'));
	const worded = {
		elevation_refused: 'layout_manager.failure_elevation',
		foreign_layout: 'layout_manager.failure_foreign_layout',
		profile_not_added: 'layout_manager.failure_profile_not_added',
		install_failed: 'layout_manager.failure_system_install',
		compile_failed: 'layout_manager.failure_compile'
	};
	for (const [code, key] of Object.entries(worded)) {
		const failed = line({ action: 'install_system', ok: 0, code, detail: 'why' });
		assert.ok(failed.isError, code);
		assert.equal(
			failed.text,
			strings['layout_manager.result_failed'].replace('%s', 'Ergopti').replace('%s', shown(key)),
			code
		);
		assert.equal(failed.detail, 'why');
	}
	const cancelled = line({ action: 'install_system', ok: 0, code: 'elevation_refused' }).text;
	assert.ok(
		!cancelled.includes(shown('layout_manager.failure_system_install')),
		'a cancelled prompt is not worded as a failed install'
	);
	assert.ok(
		line({ action: 'install_system', ok: 0, code: 'invalid' }).text.includes(
			strings['layout_manager.failure_other']
		)
	);
	assert.ok(
		line({ action: 'install', ok: 0, code: 'elevation_refused' }).text.includes(
			strings['layout_manager.failure_other']
		),
		'the Windows registration codes word install_system only'
	);
});

check('adding a layout to the input sources reports its own outcome', () => {
	const { context } = loadPage();
	context._strings = strings;
	vm.runInContext('_strings = this._strings', context);
	const rows = [{ id: 'ergol', name: 'Ergo-L' }];
	const added = context.resultMessage({ id: 'ergol', action: 'add_source', ok: true }, rows);
	assert.equal(added.text, strings['layout_manager.result_source_added'].replace('%s', 'Ergo-L'));
	const later = context.resultMessage(
		{ id: 'ergol', action: 'add_source', ok: true, warning: 'pending_logout' },
		rows
	);
	assert.equal(
		later.text,
		strings['layout_manager.result_source_added_pending_logout'].replace('%s', 'Ergo-L')
	);
	const failed = context.resultMessage(
		{ id: 'ergol', action: 'add_source', ok: false, code: 'add_source_failed' },
		rows
	);
	assert.ok(failed.isError);
	assert.ok(failed.text.includes(strings['layout_manager.failure_add_source']));
});

// The layout manager listed no DLL Studio registered on Windows: removing one
// went through Windows Settings › Apps (kbd-dll-manager).
check('(kbd-dll-manager) a Windows layout DLL is a row that can only be uninstalled', () => {
	const { byId, window, messages } = loadPage();
	const state = {
		platform: 'windows',
		shortcut_menu_path: SHORTCUT_MENU.windows,
		capabilities: CAPABILITIES.windows,
		index,
		installed: {},
		native: [
			{ dll: 'kbdsrcfx', name: 'Source Fixture', author: 'Me', klid: 'a002040c' },
			{ dll: '../evil', name: 'Refused' }
		]
	};
	window.initData({ strings, state });
	const list = byId.get('layout-list');
	assert.equal(list.children.length, 4, 'the three catalogue layouts and the one valid DLL');
	const row = list.children[3];
	assert.equal(row.dataset.id, 'native:kbdsrcfx');
	assert.ok(textOf(row).includes('Source Fixture'));
	assert.ok(textOf(row).includes(strings['layout_manager.status_native']));
	assert.ok(textOf(row).includes(strings['layout_manager.meta_dll'].replace('%s', 'kbdsrcfx')));
	const buttons = findAll(row, (el) => el.tagName === 'BUTTON');
	assert.deepEqual(
		buttons.map((button) => button.dataset.action),
		['uninstall'],
		'a DLL is neither installed again nor selected from here'
	);
	buttons[0].click();
	assert.deepEqual(plain(messages[messages.length - 1]), { action: 'uninstall', dll: 'kbdsrcfx' });
	// Removed, the row is gone and the result still names it.
	window.updateState({
		...state,
		native: [],
		result: { id: 'native:kbdsrcfx', action: 'uninstall', ok: 1, name: 'Source Fixture' }
	});
	assert.equal(list.children.length, 3);
	assert.ok(byId.get('result').textContent.includes('Source Fixture'));
	// A host that registers no DLL sends no `native`: nothing changes.
	window.updateState({ ...state, native: undefined, result: null });
	assert.equal(list.children.length, 3);
});

check('an operation in flight disables every button and says what runs', () => {
	const { byId, window } = loadPage();
	window.initData({
		strings,
		state: {
			platform: 'linux',
			shortcut_menu_path: SHORTCUT_MENU.linux,
			capabilities: CAPABILITIES.linux,
			index,
			source: 'cache',
			installed: {},
			busy: { id: 'ergol', action: 'install' }
		}
	});
	const list = byId.get('layout-list');
	const buttons = findAll(
		list,
		(el) => el.tagName === 'BUTTON' && el.dataset.action !== 'open_homepage'
	);
	assert.ok(buttons.length >= 3);
	assert.ok(
		buttons.every((button) => button.disabled),
		'no second operation can start'
	);
	assert.equal(byId.get('btn-refresh').disabled, true);
	assert.ok(textOf(list).includes(strings['layout_manager.busy_install']));
});

for (const action of ['select', 'uninstall']) {
	check(`(layout-selection-owner) ${action} disables mutations with an honest busy label`, () => {
		const { byId, window } = loadPage();
		window.initData({
			strings,
			state: {
				platform: 'linux',
				shortcut_menu_path: SHORTCUT_MENU.linux,
				capabilities: CAPABILITIES.linux,
				index,
				source: 'cache',
				installed: { ergol: index.layouts.find((entry) => entry.id === 'ergol') },
				active: 'ergopti',
				busy: { id: 'ergol', action }
			}
		});
		const list = byId.get('layout-list');
		const buttons = findAll(
			list,
			(el) => el.tagName === 'BUTTON' && el.dataset.action !== 'open_homepage'
		);
		assert.ok(buttons.length >= 3);
		assert.ok(buttons.every((button) => button.disabled));
		assert.equal(byId.get('btn-refresh').disabled, true);
		assert.ok(
			!textOf(list).includes(strings['layout_manager.busy_install']),
			'selection is not an installation'
		);
		assert.equal(
			textOf(list).includes(strings['layout_manager.busy_uninstall']),
			action === 'uninstall'
		);
	});
}

check(
	'the catalogue line says where the list comes from and why the network one is missing',
	() => {
		const { byId, window } = loadPage();
		window.initData({
			strings,
			state: {
				platform: 'linux',
				shortcut_menu_path: SHORTCUT_MENU.linux,
				capabilities: CAPABILITIES.linux,
				index,
				source: 'bundled',
				error: { code: 'offline', detail: 'could not resolve host' }
			}
		});
		const status = byId.get('catalogue-status');
		assert.ok(status.textContent.startsWith(strings['layout_manager.source_bundled']));
		assert.ok(status.textContent.includes(strings['layout_manager.error_offline']));
		assert.ok(status.classList.contains('is-error'));
		window.updateState({
			platform: 'linux',
			shortcut_menu_path: SHORTCUT_MENU.linux,
			capabilities: CAPABILITIES.linux,
			index: null,
			source: 'none',
			error: { code: 'too_large', detail: 'x' }
		});
		assert.ok(
			byId
				.get('catalogue-status')
				.textContent.includes(strings['layout_manager.error_generic'].replace('%s', 'too_large'))
		);
		assert.equal(byId.get('empty').hidden, false, 'an empty list says so');
		window.updateState({
			platform: 'linux',
			shortcut_menu_path: SHORTCUT_MENU.linux,
			capabilities: CAPABILITIES.linux,
			index,
			source: 'network',
			record_error: 'damaged'
		});
		assert.ok(
			byId.get('catalogue-status').textContent.includes(strings['layout_manager.error_record'])
		);
	}
);

check('the result line reports success, a translated failure and its detail', () => {
	const { byId, window } = loadPage();
	window.initData({
		strings,
		state: {
			platform: 'macos',
			shortcut_menu_path: SHORTCUT_MENU.macos,
			capabilities: CAPABILITIES.macos,
			index,
			installed: {},
			result: { id: 'ergol', action: 'install', ok: true }
		}
	});
	const result = byId.get('result');
	assert.equal(result.hidden, false);
	assert.equal(
		result.textContent,
		strings['layout_manager.result_installed'].replace('%s', 'Ergo-L')
	);
	window.updateState({
		platform: 'macos',
		shortcut_menu_path: SHORTCUT_MENU.macos,
		capabilities: CAPABILITIES.macos,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: true, warning: 'not_enabled' }
	});
	assert.equal(
		byId.get('result').textContent,
		strings['layout_manager.result_installed_not_enabled'].replace('%s', 'Ergo-L')
	);
	// macOS 26 turns a listed layout on only at the next login: no step is left to the user
	window.updateState({
		platform: 'macos',
		shortcut_menu_path: SHORTCUT_MENU.macos,
		capabilities: CAPABILITIES.macos,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: true, warning: 'pending_logout' }
	});
	assert.equal(
		byId.get('result').textContent,
		strings['layout_manager.result_installed_pending_logout'].replace('%s', 'Ergo-L')
	);
	assert.equal(byId.get('result').classList.contains('is-error'), false);
	window.updateState({
		platform: 'macos',
		shortcut_menu_path: SHORTCUT_MENU.macos,
		capabilities: CAPABILITIES.macos,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: true, warning: 'macos_consent' }
	});
	assert.equal(
		byId.get('result').textContent,
		strings['layout_manager.result_installed_consent'].replace('%s', 'Ergo-L')
	);
	window.updateState({
		platform: 'macos',
		shortcut_menu_path: SHORTCUT_MENU.macos,
		capabilities: CAPABILITIES.macos,
		index,
		installed: {},
		result: {
			id: 'ergol',
			action: 'install',
			ok: false,
			code: 'download_failed',
			detail: 'HTTP 404 for x'
		}
	});
	const failed = byId.get('result');
	assert.ok(failed.textContent.includes(strings['layout_manager.failure_download']));
	assert.equal(failed.title, 'HTTP 404 for x', 'the technical detail stays available');
	assert.ok(failed.classList.contains('is-error'));
	window.updateState({
		platform: 'linux',
		shortcut_menu_path: SHORTCUT_MENU.linux,
		capabilities: CAPABILITIES.linux,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: false, code: 'python_missing' }
	});
	assert.ok(byId.get('result').textContent.includes(strings['layouts.linux_needs_python']));
	window.updateState({
		platform: 'linux',
		shortcut_menu_path: SHORTCUT_MENU.linux,
		capabilities: CAPABILITIES.linux,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: false, code: 'foreign_file' }
	});
	assert.ok(
		byId.get('result').textContent.includes(strings['layout_manager.failure_foreign_file']),
		'a file the driver did not install is named as such'
	);
	window.updateState({
		platform: 'linux',
		shortcut_menu_path: SHORTCUT_MENU.linux,
		capabilities: CAPABILITIES.linux,
		index,
		installed: {},
		result: { id: 'ergol', action: 'install', ok: false, code: 'record_failed' }
	});
	assert.ok(byId.get('result').textContent.includes(strings['layout_manager.failure_other']));
	window.updateState({
		platform: 'linux',
		shortcut_menu_path: SHORTCUT_MENU.linux,
		capabilities: CAPABILITIES.linux,
		index,
		installed: {}
	});
	assert.equal(byId.get('result').hidden, true);
});

// ==========================
// ==========================
// ======= 4/ Strings =======
// ==========================
// ==========================

check(
	'every string the page shows is declared once for the hosts and exists in every locale',
	() => {
		const keys = new Set();
		for (const match of html.matchAll(/data-i18n="([^"]+)"/g)) keys.add(match[1]);
		for (const match of source.matchAll(/'((?:layout_manager|layouts)\.[a-z_]+)'/g))
			keys.add(match[1]);
		// The status and source keys are composed from the codes the hosts send.
		for (const status of [
			'installed',
			'update',
			'available',
			'builtin',
			'provided',
			'native',
			'active'
		]) {
			keys.add('layout_manager.status_' + status);
		}
		for (const origin of ['network', 'cache', 'bundled', 'none'])
			keys.add('layout_manager.source_' + origin);
		// The reason of a greyed action is a key the host declares (capabilities).
		for (const platform of Object.values(CAPABILITIES))
			for (const capability of Object.values(platform))
				if (capability.reason) keys.add(capability.reason);
		keys.add(LINUX_SANDBOX_REASON);
		// A literal ending in _ is the prefix of a composed key (status_, source_).
		const literal = [...keys].filter((key) => !key.endsWith('_')).sort();
		assert.ok(literal.length >= 40, `only ${literal.length} keys found`);
		const declared = JSON.parse(fs.readFileSync(path.join(PAGE, 'strings.json'), 'utf8')).keys;
		assert.deepEqual(
			[...declared].sort(),
			literal,
			'strings.json must list exactly the keys the page shows (the hosts send it)'
		);
		for (const code of LOCALES) {
			const table = locale(code);
			const missing = literal.filter((key) => typeof table[key] !== 'string' || table[key] === '');
			assert.deepEqual(missing, [], `${code}.json lacks layout manager strings`);
		}
	}
);

check('the three hosts accept exactly the actions each page sends', () => {
	const manager = [...vm.runInContext('LAYOUT_MANAGER_ACTIONS', loadPage().context)].sort();
	// A top-level const is not a property of the context: evaluate it there.
	const editor = [
		...vm.runInContext('LAYOUT_EDITOR_WINDOW_ACTIONS', loadEditorPage().context)
	].sort();
	assert.ok(manager.length >= 8, `the manager page declares only ${manager.length} actions`);
	assert.ok(editor.length >= 8, `the editor window declares only ${editor.length} actions`);
	// macOS and Linux serve both windows with the one shared controller.
	const lua = fs.readFileSync(path.join(SHARED, 'layouts/engine/manager_bridge.lua'), 'utf8');
	const luaBlock = /M\.ACTIONS = \{([\s\S]*?)\n\}/.exec(lua);
	assert.ok(luaBlock, 'manager_bridge.lua declares no M.ACTIONS');
	const luaActions = [...luaBlock[1].matchAll(/^\t([a-z_]+) = true,$/gm)].map((m) => m[1]).sort();
	assert.deepEqual(
		luaActions,
		[...new Set([...manager, ...editor])].sort(),
		'the macOS and Linux hosts accept another list'
	);
	const windows = (file, name) => {
		const ahk = fs.readFileSync(
			path.resolve(SHARED, '../windows/layouts/ui/layout_manager', file),
			'utf8'
		);
		const block = new RegExp(`global ${name} := Map\\(([\\s\\S]*?)\\)\\n`).exec(ahk);
		assert.ok(block, `the Windows host declares no ${name}`);
		return [...block[1].matchAll(/"([a-z_]+)", true/g)].map((m) => m[1]).sort();
	};
	assert.deepEqual(
		windows('init.ahk', 'LAYMGR_ACTIONS'),
		manager,
		'the Windows layout manager accepts another list'
	);
	assert.deepEqual(
		windows('editor_window.ahk', 'LAYOUT_EDITOR_WINDOW_ACTIONS'),
		editor,
		'the Windows layout editor window accepts another list'
	);
});

check('the manager opens the layout editor in its own window', () => {
	const { window, byId, messages } = loadPage();
	window.initData({
		strings,
		state: {
			platform: 'linux',
			shortcut_menu_path: SHORTCUT_MENU.linux,
			capabilities: CAPABILITIES.linux,
			index,
			installed: {}
		},
		source_editor: true
	});
	assert.equal(byId.get('btn-editor').hidden, false);
	assert.ok(!byId.has('layout-editor'), 'the manager page no longer carries the editor');
	byId.get('btn-editor').click();
	assert.equal(plain(messages[messages.length - 1]).action, 'open_editor');
	assert.ok(!/layout_editor\/editor_page\.js/.test(html), 'the manager loads no editor script');
});

check('the editor window declares its strings for the hosts, present in every locale', () => {
	// The page's own script names the Ergopti Studio status lines it writes.
	const script = fs.readFileSync(path.join(EDITOR_PAGE, 'script.js'), 'utf8');
	const keys = [
		...new Set([
			...[...editorHtml.matchAll(/data-i18n="([^"]+)"/g)].map((m) => m[1]),
			...[...script.matchAll(/'(layout_editor\.studio\.[a-z_.]+)'/g)].map((m) => m[1])
		])
	].sort();
	const declared = JSON.parse(fs.readFileSync(path.join(EDITOR_PAGE, 'strings.json'), 'utf8')).keys;
	assert.deepEqual(
		[...declared].sort(),
		keys,
		'strings.json must list exactly the keys the page shows'
	);
	for (const code of LOCALES) {
		const table = locale(code);
		assert.deepEqual(
			keys.filter((key) => typeof table[key] !== 'string' || table[key] === ''),
			[],
			`${code}.json lacks layout editor window strings`
		);
	}
});

check('a copied layout is named as the user’s own layout, not « My Ergopti »', () => {
	// « Mon Ergopti » read as the Ergopti layout itself (maintainer, 2026-11-18):
	// the copy is « My layout (based on Ergopti) », its name only a label (the
	// stored ids and workspace keys are unchanged).
	for (const code of LOCALES) {
		const table = locale(code);
		const name = table['layout_editor.start.copy_name'];
		const own = table['layout_editor.default_name'];
		assert.ok(
			typeof name === 'string' && name.includes('{name}'),
			`${code}.json: the copy's name lacks {name}`
		);
		assert.ok(
			typeof own === 'string' && own !== '' && name.includes(own),
			`${code}.json: « ${name.replace('{name}', 'Ergopti')} » does not say « ${own} »`
		);
		assert.ok(
			!/^(Mon|My) Ergopti$/.test(name.replace('{name}', 'Ergopti')),
			`${code}.json still says « ${name.replace('{name}', 'Ergopti')} »`
		);
		// The editor's own names: its blank tab and the Comparer's copy of a tab.
		assert.ok(!own.includes('Ergopti'), `${code}.json: the editor's default tab is « ${own} »`);
		const duplicate = table['layout_analysis.mine.copy_name'];
		assert.ok(
			typeof duplicate === 'string' && duplicate.includes('{name}'),
			`${code}.json: the duplicate's name lacks {name}`
		);
		const named = Object.entries(table).filter(([, text]) => /\b(Mon|My) Ergopti\b/.test(text));
		assert.deepEqual(named, [], `${code}.json says « Mon Ergopti »`);
	}
	// No page of the Studio names a tab, a workspace or a layout « Mon Ergopti »
	// in code, the editor included (its restored tabs are renamed, editor_page.js).
	for (const folder of ['layout_editor', 'layout_editor_window', 'layout_analysis']) {
		const dir = path.join(SHARED, 'ui', folder);
		for (const file of fs.readdirSync(dir).filter((name) => /\.(js|html)$/.test(name)))
			assert.ok(
				!/\b(Mon|My) Ergopti\b/.test(fs.readFileSync(path.join(dir, file), 'utf8')),
				`ui/${folder}/${file} names « Mon Ergopti »`
			);
	}
});

check(
	'Ergopti Studio reads « My typing » when the window opens, from a host that offers it',
	() => {
		const keys = JSON.parse(fs.readFileSync(path.join(EDITOR_PAGE, 'strings.json'), 'utf8')).keys;
		const strings = Object.fromEntries(keys.map((key) => [key, 'T:' + key + ' {1}']));
		const contract = JSON.parse(
			fs.readFileSync(path.join(SHARED, 'metrics/data/studio_ngrams.json'), 'utf8')
		);
		assert.deepEqual(
			Object.keys(plain(vm.runInContext('KEYSTATS_REFUSALS', loadEditorPage().context))).sort(),
			Object.values(contract.codes).sort(),
			'the page translates exactly the refusal codes the hosts send'
		);
		// « My typing » is a corpus, not a bar with its own button (maintainer,
		// 2026-11-17): the page announces each state of its read to the Comparer.
		const states = (document) =>
			document.events
				.filter((event) => event.type === 'studio-ngrams-state')
				.map((event) => plain(event.detail));
		const quiet = loadEditorPage();
		quiet.window.initData({ strings, state: { platform: 'linux' } });
		assert.equal(quiet.byId.get('studio-keystats'), undefined, 'the page has no keystats bar');
		assert.deepEqual(states(quiet.document), [], 'a host without keystats offers no « My typing »');
		const { window, messages, document } = loadEditorPage();
		window.initData({ strings, state: { platform: 'linux' }, keystats: true });
		const reads = () => messages.filter((m) => m.action === 'keystats_ngrams').length;
		// « My typing » is the app's default corpus: the window reads it once when it opens.
		assert.equal(reads(), 1, 'the window reads the store when it opens');
		window.initData({ strings, state: { platform: 'linux' }, keystats: true });
		assert.equal(reads(), 1, 'none again for a second initData');
		assert.deepEqual(states(document), [{ state: 'loading', reason: '' }]);
		// No store yet, at the read the window makes by itself: no corpus to offer.
		window.keystatsNgrams({ ok: false, code: 'keystats_absent' });
		assert.deepEqual(states(document)[1], {
			state: 'absent',
			reason: 'T:layout_editor.studio.keystats.keystats_absent {1}'
		});
		const published = () => document.events.filter((event) => event.type === 'studio-ngrams');
		assert.equal(published().length, 0, 'a refusal publishes no data');
		window.keystatsNgrams({ ok: false, code: 'something_else' });
		assert.deepEqual(
			states(document)[2],
			{
				state: 'failed',
				reason: 'T:layout_editor.studio.keystats.keystats_unreadable {1}'
			},
			'an unknown code reads as unreadable'
		);
		// Schema 2 (maintainer, 2026-11-17): the keys typed at the top level, and
		// the final text (every source counted) under the contract's final_field,
		// which the Comparer's text modes read.
		assert.equal(contract.schema, 2, 'the payload carries the final text since schema 2');
		assert.equal(contract.final_field, 'final');
		const ngrams = {
			schema: contract.schema,
			source: 'keystats',
			chars: { e: 7 },
			bigrams: {},
			trigrams: {},
			total: 7,
			[contract.final_field]: { chars: { e: 9 }, bigrams: {}, trigrams: {}, total: 9 }
		};
		window.keystatsNgrams({ ok: true, ngrams });
		assert.equal(published().length, 1);
		const empty = { chars: {}, bigrams: {}, trigrams: {} };
		assert.deepEqual(plain(published()[0].detail), {
			chars: { e: 7 },
			bigrams: {},
			trigrams: {},
			breaks: empty,
			total: 7,
			skipped: 0,
			final: { chars: { e: 9 }, bigrams: {}, trigrams: {}, breaks: empty, total: 9, skipped: 0 }
		});
		// The analysis panels open their « i » links through the host.
		window.LAYOUT_ANALYSIS_HOST.openLink('https://ergopti.fr/studio');
		assert.deepEqual(plain(messages[messages.length - 1]), {
			action: 'open_link',
			url: 'https://ergopti.fr/studio'
		});
	}
);

check(
	'Ergopti Studio hands the analyses the saved read, then the fresh one, from one request',
	() => {
		// (studio-my-typing-refresh) A host may answer the window's one
		// keystats_ngrams twice: a saved projection at once, then a fresh read.
		// Both reach the Comparer and the analysis panel, in order; a refused
		// refresh publishes nothing over the saved tables.
		const { window, messages, document } = loadEditorPage();
		window.initData({ strings: {}, state: { platform: 'windows' }, keystats: true });
		assert.equal(messages.filter((m) => m.action === 'keystats_ngrams').length, 1);
		const saved = {
			schema: 1,
			source: 'keystats',
			chars: { e: 7 },
			bigrams: {},
			trigrams: {},
			total: 7
		};
		const fresh = {
			schema: 1,
			source: 'keystats',
			chars: { e: 9 },
			bigrams: {},
			trigrams: {},
			total: 9
		};
		window.keystatsNgrams({ ok: true, ngrams: saved });
		window.keystatsNgrams({ ok: true, ngrams: fresh });
		const published = () =>
			document.events
				.filter((event) => event.type === 'studio-ngrams')
				.map((event) => plain(event.detail));
		assert.deepEqual(
			published().map((tables) => tables.chars),
			[{ e: 7 }, { e: 9 }],
			'each answer is published, the fresh one last'
		);
		window.keystatsNgrams({ ok: false, code: 'keystats_unreadable' });
		assert.equal(published().length, 2, 'a refused refresh publishes no data');
		assert.equal(
			messages.filter((m) => m.action === 'keystats_ngrams').length,
			1,
			'the second answer is not a second request'
		);
	}
);

check(
	'(studio-my-typing-markers) « Ma frappe » reaches the tabs as text, not as stored keys',
	() => {
		// The keystats store keeps keys: [BS], [ENTER], the arrows, [[ for a typed
		// bracket, and Escape as U+001B. The saved read with them reached the
		// editor's analysis panel before the editor mounted (the AHK host answers
		// keystats_ngrams while it still builds sourceData); its first table refused
		// "[BS]" as a 1-gram and « Éditer » stayed empty, and the Comparer never
		// listed « Ma frappe ».
		const { window, document, context } = loadEditorPage();
		window.initData({ strings: {}, state: { platform: 'windows' }, keystats: true });
		const stored = {
			chars: { e: 5, '[BS]': 4, '[ENTER]': 2, '\n': 2, '[[': 1, '\u001b': 3, ' ?': 1 },
			bigrams: { 'e[BS]': 3, '[BS][BS]': 2, ee: 1, 'e\n': 2, '[[e': 1 },
			trigrams: { 'e[BS]e': 1, eee: 1, '[ENTER]\ne': 1 },
			total: 18
		};
		window.keystatsNgrams({ ok: true, ngrams: { ...stored, final: stored } });
		const published = document.events.filter((event) => event.type === 'studio-ngrams');
		assert.equal(published.length, 1, 'the read is published');
		const tables = plain(published[0].detail);
		assert.deepEqual(tables.chars, { e: 5, '[': 1 }, 'markers and control keys are not text');
		assert.deepEqual(tables.bigrams, { ee: 1, '[e': 1 });
		assert.deepEqual(tables.trigrams, { eee: 1 });
		assert.deepEqual(tables.breaks, { chars: { '\n': 2 }, bigrams: { 'e\n': 2 }, trigrams: {} });
		assert.equal(tables.skipped, 4 + 2 + 3 + 1, 'every key left out is counted');
		// Every tab prepares the tables it receives: none may refuse them.
		const engine = vm.runInContext('LAYOUT_ANALYSIS', context);
		engine.prepareNgrams(published[0].detail);
		engine.prepareNgrams(published[0].detail.final);
		assert.equal(
			document.events.filter((event) => event.type === 'studio-ngrams-state').length,
			1,
			'only the loading state was announced'
		);
		// Tables the engine still refuses are announced as unreadable, never published.
		window.keystatsNgrams({ ok: true, ngrams: { chars: { e: 'many' }, bigrams: {} } });
		assert.equal(document.events.filter((event) => event.type === 'studio-ngrams').length, 1);
		const states = document.events.filter((event) => event.type === 'studio-ngrams-state');
		assert.equal(states[states.length - 1].detail.state, 'failed');
	}
);

check(
	'(studio-host-hotstrings) the Comparer types with the hotstrings the host reads, only when it offers them',
	async () => {
		// A host that does not answer studio_hotstrings leaves the tick boxes.
		const quiet = loadEditorPage();
		quiet.window.initData({ strings: {}, state: { platform: 'linux' }, studio_store: true });
		assert.equal(typeof quiet.window.LAYOUT_ANALYSIS_HOST.loadHotstrings, 'undefined');

		const { window, messages } = loadEditorPage();
		window.LAYOUT_HOTSTRING_CATALOGUE = {
			sections: [{ id: 'magic_key.base' }, { id: 'rolls.chevron_equal' }]
		};
		window.initData({
			strings: {},
			state: { platform: 'linux' },
			studio_store: true,
			studio_hotstrings: true
		});
		const answer = {
			sections: ['magic_key.base'],
			personal: [
				{
					trigger: 'gm',
					output: 'gmail',
					is_word: true,
					auto_expand: false,
					is_case_sensitive: false,
					is_case_sensitive_strict: false,
					final_result: false,
					priority: 50
				}
			],
			terminators: [{ chars: [' '], consume: false }],
			cascade_max_arrows: 2
		};
		const reading = window.LAYOUT_ANALYSIS_HOST.loadHotstrings();
		await new Promise((resolve) => setImmediate(resolve));
		const read = messages[messages.length - 1];
		assert.deepEqual(plain(read), {
			action: 'studio_hotstrings',
			request: read.request,
			sections: ['magic_key.base', 'rolls.chevron_equal']
		});
		window.studioHotstrings({ request: read.request, ok: true, hotstrings: answer });
		assert.deepEqual(
			plain(await reading),
			answer,
			'the Comparer receives the host answer as it is'
		);

		const refused = window.LAYOUT_ANALYSIS_HOST.loadHotstrings();
		await new Promise((resolve) => setImmediate(resolve));
		window.studioHotstrings({
			request: messages[messages.length - 1].request,
			ok: false,
			code: 'hotstrings_unreadable'
		});
		await assert.rejects(refused, (error) => error.code === 'hotstrings_unreadable');
	}
);

check(
	'(studio-corpus-text) the app reads a built-in text through its host and checks its digest',
	async () => {
		const quiet = loadEditorPage();
		quiet.window.initData({ strings: {}, state: { platform: 'linux' }, studio_store: true });
		assert.equal(typeof quiet.window.LAYOUT_ANALYSIS_HOST.loadCorpusText, 'undefined');

		const { window, messages } = loadEditorPage();
		window.initData({
			strings: {},
			state: { platform: 'linux' },
			studio_store: true,
			studio_corpus_text: true
		});
		// index.html loads the editor's SHA-256 (layout_editor/source_io.js) before script.js.
		const sha256Hex = (bytes) => require('crypto').createHash('sha256').update(bytes).digest('hex');
		window.LayoutSourceIO = { sha256Hex };
		const body = Buffer.from('Longtemps, je me suis couché de bonne heure.', 'utf8');
		const text = {
			path: 'corpus/original/fr/swann.txt',
			sha256: sha256Hex(body),
			bytes: body.length
		};
		const reading = window.LAYOUT_ANALYSIS_HOST.loadCorpusText({ id: 'fr_swann', text });
		await new Promise((resolve) => setImmediate(resolve));
		const ask = messages[messages.length - 1];
		assert.deepEqual(plain(ask), {
			action: 'studio_corpus_text',
			request: ask.request,
			path: text.path,
			sha256: text.sha256,
			bytes: text.bytes,
			refresh: false
		});
		window.studioCorpusText({ request: ask.request, ok: true, data: body.toString('base64') });
		assert.equal(await reading, 'Longtemps, je me suis couché de bonne heure.');

		// A text that does not match is asked again past the cache, then refused.
		const wrong = window.LAYOUT_ANALYSIS_HOST.loadCorpusText({ id: 'fr_swann', text });
		await new Promise((resolve) => setImmediate(resolve));
		window.studioCorpusText({
			request: messages[messages.length - 1].request,
			ok: true,
			data: Buffer.from('tampered').toString('base64')
		});
		await new Promise((resolve) => setImmediate(resolve));
		const again = messages[messages.length - 1];
		assert.equal(again.refresh, true, 'the second ask skips the host cache');
		window.studioCorpusText({
			request: again.request,
			ok: true,
			data: Buffer.from('tampered').toString('base64')
		});
		await assert.rejects(wrong, (error) => error.code === 'corpus_text_unavailable');

		const failed = window.LAYOUT_ANALYSIS_HOST.loadCorpusText({ id: 'fr_swann', text });
		await new Promise((resolve) => setImmediate(resolve));
		window.studioCorpusText({
			request: messages[messages.length - 1].request,
			ok: false,
			code: 'corpus_text_unavailable'
		});
		await assert.rejects(failed, (error) => error.code === 'corpus_text_unavailable');
	}
);

check(
	'Ergopti Studio keeps the Comparer layouts in the host and runs corpus tables on request',
	async () => {
		const { window, byId, messages } = loadEditorPage();
		const store = window.LAYOUT_ANALYSIS_HOST.store;
		assert.ok(store, 'the Comparer finds the store at its mount, before initData');
		// The Comparer lists the stored layouts when it starts, before initData.
		const early = store.list();
		assert.equal(
			messages.filter((m) => m.action === 'studio_layouts').length,
			0,
			'nothing is asked before the host offers its store'
		);
		window.initData({ strings: {}, state: { platform: 'linux' }, studio_store: true });
		await new Promise((resolve) => setImmediate(resolve));
		const first = messages[messages.length - 1];
		assert.equal(first.action, 'studio_layouts');
		window.studioLayouts({ request: first.request, ok: true, layouts: [] });
		assert.deepEqual(plain(await early), []);
		const layout = { id: 'user_mine', rows: { KeyQ: ['q', null, null, 'Q'] } };
		const saving = store.save(layout);
		await new Promise((resolve) => setImmediate(resolve));
		const save = messages[messages.length - 1];
		assert.equal(save.action, 'studio_layout_save');
		assert.equal(save.id, 'user_mine');
		assert.equal(save.text, JSON.stringify(layout), 'the layout travels as its JSON text');
		window.studioLayoutResult({ request: save.request, ok: true, detail: 'user_mine' });
		await saving;
		const listing = store.list();
		await new Promise((resolve) => setImmediate(resolve));
		const list = messages[messages.length - 1];
		assert.equal(list.action, 'studio_layouts');
		window.studioLayouts({ request: list.request, ok: true, layouts: [save.text] });
		assert.deepEqual(plain(await listing), [layout]);
		const failing = store.list();
		await new Promise((resolve) => setImmediate(resolve));
		window.studioLayouts({
			request: messages[messages.length - 1].request,
			ok: false,
			code: 'studio_unreadable'
		});
		await assert.rejects(failing, (error) => error.code === 'studio_unreadable');
		const removing = store.remove('user_mine');
		await new Promise((resolve) => setImmediate(resolve));
		const remove = messages[messages.length - 1];
		assert.deepEqual(plain(remove), {
			action: 'studio_layout_remove',
			request: remove.request,
			id: 'user_mine'
		});
		window.studioLayoutResult({ request: remove.request, ok: true });
		await removing;

		// The fingering profile: one per user, null for the defaults.
		const profiling = store.loadProfile();
		await new Promise((resolve) => setImmediate(resolve));
		const load = messages[messages.length - 1];
		assert.equal(load.action, 'studio_profile_load');
		window.studioProfile({ request: load.request, ok: true });
		assert.equal(await profiling, null, 'no saved profile is the defaults');
		const profile = { id: 'mine', fingers: { Digit6: 'right_index' }, home: {} };
		const savingProfile = store.saveProfile(profile);
		await new Promise((resolve) => setImmediate(resolve));
		const saveProfile = messages[messages.length - 1];
		assert.deepEqual(plain(saveProfile), {
			action: 'studio_profile_save',
			request: saveProfile.request,
			text: JSON.stringify(profile)
		});
		window.studioProfileResult({ request: saveProfile.request, ok: true });
		await savingProfile;
		const reloading = store.loadProfile();
		await new Promise((resolve) => setImmediate(resolve));
		window.studioProfile({
			request: messages[messages.length - 1].request,
			ok: true,
			profile: JSON.stringify(profile)
		});
		assert.deepEqual(plain(await reloading), profile);
		const resetting = store.saveProfile(null);
		await new Promise((resolve) => setImmediate(resolve));
		const reset = messages[messages.length - 1];
		assert.deepEqual(plain(reset), {
			action: 'studio_profile_save',
			request: reset.request,
			reset: true
		});
		window.studioProfileResult({ request: reset.request, ok: false, code: 'studio_write_failed' });
		await assert.rejects(resetting, (error) => error.code === 'studio_write_failed');

		// A host without a store refuses every call instead of waiting forever.
		const quiet = loadEditorPage();
		const refused = quiet.window.LAYOUT_ANALYSIS_HOST.store.list();
		quiet.window.initData({ strings: {}, state: { platform: 'linux' } });
		await assert.rejects(refused, (error) => error.code === 'studio_store_unavailable');

		// A built-in corpus's tables run in the page through the host.
		const loading = window.LAYOUT_ANALYSIS_HOST.loadCorpus('fr_swann');
		const corpus = messages[messages.length - 1];
		assert.deepEqual(plain(corpus), {
			action: 'studio_corpus',
			request: corpus.request,
			id: 'fr_swann'
		});
		window.LAYOUT_ANALYSIS_CORPORA = { fr_swann: { chars: {} } };
		window.studioCorpus({ request: corpus.request, ok: true });
		await loading;
		const missing = window.LAYOUT_ANALYSIS_HOST.loadCorpus('en_other');
		window.studioCorpus({ request: messages[messages.length - 1].request, ok: true });
		await assert.rejects(missing, /no tables for the corpus en_other/);
		const unavailable = window.LAYOUT_ANALYSIS_HOST.loadCorpus('en_other');
		window.studioCorpus({
			request: messages[messages.length - 1].request,
			ok: false,
			code: 'studio_corpus_unavailable'
		});
		await assert.rejects(unavailable, (error) => error.code === 'studio_corpus_unavailable');

		// The tabs show one panel at a time; the Comparer mounts the first time.
		const mounts = [];
		window.LAYOUT_ANALYSIS_COMPARER = {
			mount: (root, options) => mounts.push({ root, options })
		};
		byId.get('studio-tab-compare').click();
		assert.equal(byId.get('layout-editor').hidden, true);
		assert.equal(byId.get('studio-comparer').hidden, false);
		assert.equal(mounts.length, 1);
		assert.ok(mounts[0].root === byId.get('studio-comparer'));
		assert.ok(mounts[0].options.host === window.LAYOUT_ANALYSIS_HOST, 'the Comparer gets the host');
		byId.get('studio-tab-edit').click();
		assert.equal(byId.get('layout-editor').hidden, false);
		assert.equal(byId.get('studio-comparer').hidden, true);
		byId.get('studio-tab-compare').click();
		assert.equal(mounts.length, 1, 'the Comparer mounts once');
		assert.equal(
			window.events[window.events.length - 1].type,
			'resize',
			'the Comparer lays out again'
		);
	}
);

check(
	'the macOS and Linux windows build the downloads with the host Lua (lua_export)',
	async () => {
		const { context, window, messages } = loadEditorPage();
		context.LayoutExportAssetData = { keysyms: { a: 1 }, template: 'symbols', types: 'types' };
		context.LayoutKlcGenerator = { id: 'klc' };
		window.initData({
			strings: {},
			state: { platform: 'linux' },
			source_export: true,
			lua_export: true
		});
		const assets = vm.runInContext('hostExportAssets()', context);
		assert.equal(assets.template, 'symbols');
		assert.ok(assets.generator === context.LayoutKlcGenerator);
		const running = assets.lua.call('xkb', { name: 'mine' });
		const step = messages[messages.length - 1];
		assert.deepEqual(plain(step), {
			action: 'lua_export',
			request: step.request,
			step: 'xkb',
			input: '{"name":"mine"}'
		});
		window.luaExportResult({ request: step.request, ok: true, output: '{"ok":true,"files":[]}' });
		assert.deepEqual(plain(await running), { ok: true, files: [] }, 'the result is the host JSON');
		const refused = assets.lua.call('read', { xml: '<keyboard/>' });
		window.luaExportResult({
			request: messages[messages.length - 1].request,
			ok: false,
			code: 'target_export_refused',
			detail: 'the export step is not read or xkb'
		});
		await assert.rejects(refused, (error) => error.code === 'target_export_refused');

		// A host without lua_export (Windows) builds them with the page's fengari VM.
		const windows = loadEditorPage();
		windows.context.LayoutExportAssetData = { keysyms: {}, template: '', types: '' };
		windows.context.LayoutKlcGenerator = {};
		windows.context.LayoutLuaRunner = { assets: () => ({ via: 'fengari' }) };
		windows.window.initData({ strings: {}, state: { platform: 'windows' }, source_export: true });
		assert.equal(vm.runInContext('hostExportAssets()', windows.context).via, 'fengari');
	}
);

check(
	'the editor window mounts the editor on sourceData and closes its window on « Close »',
	() => {
		const { context, window, messages } = loadEditorPage();
		window.initData({ strings: {}, state: { platform: 'linux' }, nav_apply: true, emulate: true });
		let host = null;
		const order = [];
		context.LayoutEditorPage = {
			mount: (root, options) => {
				host = options;
				return {
					open: () => {},
					flushAutosave: () => order.push(`flush before ${messages.length} messages`)
				};
			}
		};
		window.sourceData({ text: 'a = 1', filename: 'mine.toml' });
		assert.ok(host, 'the editor is mounted on sourceData');
		assert.equal(host.platform, 'linux');
		assert.equal(host.initial, 'a = 1');
		assert.equal(typeof host.applyNav, 'function');
		assert.equal(typeof host.emulate, 'function');
		assert.equal(host.pickFile, null, 'no native picker without source_pick');
		assert.equal(host.workspace, null, 'no workspace store without studio_workspace');
		const before = messages.length;
		host.onClose();
		// The tabs' last edits are saved before the window closes (layout-editor-workspace).
		assert.deepEqual(order, [`flush before ${before} messages`]);
		assert.equal(plain(messages[messages.length - 1]).action, 'close');
		host.saveFile('mine.toml', 'b = 2');
		assert.deepEqual(plain(messages[messages.length - 1]), {
			action: 'source_save',
			filename: 'mine.toml',
			text: 'b = 2'
		});
		window.sourceResult({ ok: true });
		// (saved-layout-picker) A source carries what the host's emulation needs, so
		// the « Layout to emulate » picker lists it the next time it opens.
		host.saveFile('mine.toml', 'b = 3', 'application/toml', { keylayout: '<keyboard/>' });
		assert.deepEqual(plain(messages[messages.length - 1]), {
			action: 'source_save',
			filename: 'mine.toml',
			text: 'b = 3',
			compiled: { keylayout: '<keyboard/>' }
		});
		window.sourceResult({ ok: true });
	}
);

check(
	'the editor window offers the downloads only when its host writes them (source_export)',
	() => {
		const mounted = (exports) => {
			const page = loadEditorPage();
			page.window.initData({ strings: {}, state: { platform: 'linux' }, source_export: exports });
			let host = null;
			page.context.LayoutEditorPage = {
				mount: (root, options) => {
					host = options;
					return { open: () => {} };
				}
			};
			page.window.sourceData({ text: null });
			return { ...page, host };
		};
		const without = mounted(undefined);
		assert.equal(without.host.saveBinary, null, 'no download without source_export');
		assert.equal(without.host.exportAssets, null, 'no XKB or KLC build without source_export');
		const { context, window, messages, host } = mounted(true);
		const calls = [];
		context.LayoutExportAssetData = { sources: {} };
		context.LayoutKlcGenerator = { generator: true };
		context.LayoutLuaRunner = {
			assets: (scope, data, generator) => {
				calls.push([scope === window, data === context.LayoutExportAssetData, generator]);
				return { built: calls.length };
			}
		};
		assert.equal(host.exportAssets().built, 1, 'the shipped data builds the export assets');
		assert.equal(host.exportAssets().built, 1, 'once per window');
		assert.equal(calls.length, 1);
		assert.deepEqual(plain(calls[0]), [true, true, { generator: true }]);
		const bytes = new Uint8Array(0x8000 + 3).map((_, i) => i % 256);
		let saved = null;
		host.saveBinary('mine_xkb.zip', bytes, 'application/zip').then((path) => (saved = path));
		const sent = plain(messages[messages.length - 1]);
		assert.equal(sent.action, 'source_export');
		assert.equal(sent.filename, 'mine_xkb.zip');
		assert(
			Buffer.from(sent.data, 'base64').equals(Buffer.from(bytes)),
			'the bytes cross as base64, unchanged'
		);
		let busy = null;
		host.saveBinary('other.zip', bytes).catch((error) => (busy = error.code));
		window.exportResult({ ok: true, path: 'Downloads/mine_xkb.zip' });
		let refused = null;
		host.saveBinary('x.zip', bytes).catch((error) => (refused = error));
		window.exportResult({ ok: false, code: 'write_failed', detail: 'disk full' });
		return Promise.resolve().then(() => {
			assert.equal(saved, 'Downloads/mine_xkb.zip', 'settles with the written path');
			assert.equal(busy, 'save_busy', 'one download at a time');
			assert.deepEqual(plain(refused), { code: 'write_failed', path: 'disk full' });
		});
	}
);

check(
	'(kbd-setup-stub-file) the Windows package asks the host for the installer file, never a script',
	() => {
		const mounted = (offer) => {
			const page = loadEditorPage();
			page.window.initData({
				strings: {},
				state: { platform: 'macos' },
				source_export: true,
				setup_stub: offer
			});
			let host = null;
			page.context.LayoutEditorPage = {
				mount: (root, options) => {
					host = options;
					return { open: () => {} };
				}
			};
			page.window.sourceData({ text: null });
			return { ...page, host };
		};
		assert.equal(mounted(undefined).host.setupStub, null, 'no Windows package without setup_stub');
		const { window, messages, host } = mounted(true);
		const bytes = Buffer.from([0x4d, 0x5a, 0x90, 0x00, 0xff]);
		let received = null;
		host.setupStub().then((value) => (received = value));
		const sent = plain(messages[messages.length - 1]);
		assert.equal(sent.action, 'kbd_setup_stub');
		window.kbdSetupStub({ request: sent.request, ok: true, data: bytes.toString('base64') });
		let refused = null;
		host.setupStub().catch((error) => (refused = error));
		const second = plain(messages[messages.length - 1]);
		window.kbdSetupStub({
			request: second.request,
			ok: false,
			code: 'kbd_setup_stub_unavailable',
			detail: 'missing'
		});
		return new Promise((resolve) => setTimeout(resolve, 0)).then(() => {
			assert(Buffer.from(received).equals(bytes), 'the bytes the host read, decoded');
			assert.deepEqual(plain(refused), { code: 'kbd_setup_stub_unavailable', path: 'missing' });
		});
	}
);

check('« Install and use » forwards the Windows layout DLL images the page wrote', () => {
	const { context, window, messages } = loadEditorPage();
	window.initData({
		strings: {},
		state: { platform: 'windows' },
		source_editor: true
	});
	let host = null;
	context.LayoutEditorPage = {
		mount: (root, options) => {
			host = options;
			return { open: () => {} };
		}
	};
	window.sourceData({ text: null, strings: { 'layout_editor.btn.install': 'Install' } });
	assert.ok(host, 'the editor is mounted on sourceData');
	assert.equal(
		window._i18n_strings['layout_editor.btn.install'],
		'Install',
		'the strings sent with sourceData reach the editor'
	);
	host.install({
		source: 'format = "ergopti-layout"\n',
		keylayout: '<?xml?>',
		emulation: '{}',
		dll_name: 'kbdmine',
		dlls: { x86: 'TVo=', wow64: 'TVo=', x64: 'TVo=', arm64: 'TVo=' }
	});
	const sent = plain(messages[messages.length - 1]);
	assert.equal(sent.action, 'composer_save');
	assert.equal(sent.dll_name, 'kbdmine');
	assert.deepEqual(Object.keys(sent.dlls).sort(), ['arm64', 'wow64', 'x64', 'x86']);
	window.composerResult({ action: 'composer_save', ok: true });
	host.install({ source: 's', keylayout: 'k' });
	const plainSave = plain(messages[messages.length - 1]);
	assert.ok(!('dlls' in plainSave), 'a host without images sends none');
});

check('every host names the shortcut menu file the page counts', () => {
	const ahk = fs.readFileSync(
		path.resolve(SHARED, '../windows/layouts/ui/layout_manager/init.ahk'),
		'utf8'
	);
	assert.ok(
		ahk.includes(`"shortcut_menu_path", "${SHORTCUT_MENU.windows}"`),
		'the Windows host names another shortcut menu file'
	);
	const lua = fs.readFileSync(path.join(SHARED, 'layouts/engine/manager_bridge.lua'), 'utf8');
	assert.ok(
		lua.includes(`M.SHORTCUT_MENU_PATH = "${SHORTCUT_MENU.linux}"`) &&
			SHORTCUT_MENU.linux === SHORTCUT_MENU.macos &&
			lua.includes('shortcut_menu_path = M.SHORTCUT_MENU_PATH'),
		'the macOS and Linux hosts name another shortcut menu file'
	);
});

// =========================================
// =========================================
// ======= Keyboard and screen reader ======
// =========================================
// =========================================

// Both pages declared lang="fr" and kept it in every locale on the three
// hosts, so a screen reader read an English or a German window with a French
// voice (LTP-02).
check('(ltp-02) both pages name the interface language the host seeds', () => {
	for (const [name, load] of [
		[
			'the layout manager',
			(options) => loadPage({ html, source, bridge: 'layout_manager_bridge', ...options })
		],
		['the Studio', loadEditorPage]
	]) {
		assert.equal(
			load({ locale: 'de' }).document.documentElement.lang,
			'de',
			`${name} reads in German`
		);
		const errors = [];
		const unseeded = load({
			locale: undefined,
			console: { ...console, error: (m) => errors.push(m) }
		});
		assert.equal(
			unseeded.document.documentElement.lang,
			'fr',
			`${name} keeps its declared language`
		);
		assert.equal(errors.length, 1, `${name} says that its host seeded no language`);
	}
});

const focusState = (extra = {}) => ({
	platform: 'linux',
	shortcut_menu_path: SHORTCUT_MENU.linux,
	capabilities: CAPABILITIES.linux,
	index,
	source: 'network',
	installed: { ergol: index.layouts.find((entry) => entry.id === 'ergol') },
	active: 'ergopti',
	...extra
});
/** The button of one action in one row of the list. */
function rowButton(byId, id, action) {
	const row = byId.get('layout-list').children.find((item) => item.dataset.id === id);
	return findAll(row, (el) => el.dataset.action === action)[0];
}

// Every push redrew the list from scratch and the focus fell to the document:
// after « Install » a keyboard or screen reader user started again from the
// top of the window (LTP-06).
check('(ltp-06) a redraw keeps the focus on the row the user acted on', () => {
	const { byId, window, document } = loadPage();
	window.initData({ strings, state: focusState() });
	const select = rowButton(byId, 'ergol', 'select');
	select.focus();
	select.click();
	// The same state again (a refresh): the new « Use » button of that row has it.
	window.updateState(focusState());
	assert.notEqual(document.activeElement, select, 'the list was drawn again');
	assert.equal(
		document.activeElement,
		rowButton(byId, 'ergol', 'select'),
		'the same button keeps it'
	);
	// In flight, every button is disabled: the row's heading has the focus.
	window.updateState(focusState({ busy: { id: 'ergol', action: 'select' } }));
	const heading = findAll(
		byId.get('layout-list'),
		(el) => el.tagName === 'H2' && el.textContent === 'Ergo-L'
	)[0];
	assert.equal(document.activeElement, heading, 'the row keeps it while its buttons are disabled');
	assert.equal(
		heading.getAttribute('tabindex'),
		'-1',
		'the heading takes the focus out of the Tab order'
	);
	// A row that leaves the list: the result line that names it has the focus.
	const fresh = focusState({ installed: {} });
	window.updateState({
		...fresh,
		index: { layouts: [] },
		result: { id: 'ergol', action: 'uninstall', ok: true, name: 'Ergo-L' }
	});
	assert.equal(document.activeElement, byId.get('result'), 'the result line takes it');
	// Focus outside the list is left where it is.
	byId.get('btn-close').focus();
	window.updateState(focusState());
	assert.equal(document.activeElement, byId.get('btn-close'));
});

// Escape did nothing in the layout manager on the three hosts, where it closes
// the Updates window (UPD-03): the WebView holds the focus (LTP-07).
check('(ltp-07) Escape closes the layout manager', () => {
	const { document, messages } = loadPage();
	const keydown = document.events.listeners.filter((entry) => entry.type === 'keydown');
	assert.equal(keydown.length, 1, 'the page listens to the keyboard');
	let prevented = false;
	keydown[0].listener({
		key: 'Escape',
		defaultPrevented: false,
		preventDefault: () => (prevented = true)
	});
	assert.deepEqual(plain(messages[messages.length - 1]), { action: 'close' });
	assert.ok(prevented);
	const count = messages.length;
	keydown[0].listener({ key: 'Escape', defaultPrevented: true, preventDefault() {} });
	keydown[0].listener({ key: 'Enter', defaultPrevented: false, preventDefault() {} });
	assert.equal(
		messages.length,
		count,
		'an Escape another control handled, or another key, closes nothing'
	);
});

// =========================================
// =========================================
// ======= Localized host refusals =========
// =========================================
// =========================================

const TREE = path.resolve(SHARED, '..');

/** Every code of one source matching a pattern, as a sorted list. */
function codesIn(relative, pattern) {
	const text = fs.readFileSync(path.join(TREE, relative), 'utf8');
	return [...text.matchAll(pattern)].map((match) => match[1]).sort();
}

/**
 * The refusal codes a host answers the Studio's Install, Emulate, Save,
 * Download and Apply with: the shared composer's (composer.lua, which the
 * Windows composer repeats), the layout defaults' composer and source
 * failures, and the busy code of the three registries.
 * @returns {string[]}
 */
function hostRefusalCodes() {
	const composer = codesIn(
		'_shared/layouts/engine/composer/composer.lua',
		/^M\.FAILURE_\w+ = "([a-z_]+)"/gm
	);
	assert.ok(composer.length >= 3, 'composer.lua declares its failure codes');
	assert.deepEqual(
		codesIn(
			'windows/layouts/ui/layout_manager/composer.ahk',
			/^global LAYOUT_COMPOSER_FAILURE_\w+ := "([a-z_]+)"/gm
		),
		composer,
		'the Windows composer answers with the shared composer codes'
	);
	const busy = [
		...codesIn(
			'windows/layouts/engine/keylayout/catalogue.ahk',
			/^global LAYOUT_CATALOGUE_FAILURE_BUSY := "([a-z_]+)"/gm
		),
		...codesIn('macos/layouts/engine/registry/registry.lua', /^M\.FAILURE_BUSY = "([a-z_]+)"/gm),
		// The Linux registry reads its codes from the layout defaults (registry.failures).
		JSON.parse(fs.readFileSync(path.join(SHARED, 'layouts/data/defaults.json'), 'utf8')).registry
			.failures.busy
	];
	assert.deepEqual(busy, ['busy', 'busy', 'busy'], 'the three registries share the busy code');
	const defaults = JSON.parse(
		fs.readFileSync(path.join(SHARED, 'layouts/data/defaults.json'), 'utf8')
	);
	return [
		...new Set([
			...composer,
			...Object.values(defaults.composer.failures),
			...Object.values(defaults.source.failures),
			busy[0]
		])
	].sort();
}

/** The codes of a list without `layout_editor.error.<code>` in one locale. */
function unwordedCodes(codes, strings) {
	return codes.filter((code) => {
		const text = strings['layout_editor.error.' + code];
		return typeof text !== 'string' || text.trim() === '';
	});
}

// A host refusal without its own text read « Refused (write_failed). » in the
// editor (problemText's error.generic), on the three hosts (LTP-05).
check('(ltp-05) every refusal a host answers the Studio with has its text in every locale', () => {
	const codes = hostRefusalCodes();
	for (const code of ['invalid', 'write_failed', 'use_failed', 'source_invalid_file', 'busy'])
		assert.ok(codes.includes(code), `${code} is a host refusal`);
	for (const code of LOCALES)
		assert.deepEqual(
			unwordedCodes(codes, locale(code)),
			[],
			`${code}.json words every host refusal`
		);
	const english = { ...locale('en') };
	delete english['layout_editor.error.use_failed'];
	assert.deepEqual(unwordedCodes(codes, english), ['use_failed'], 'a missing text is named');
});

// A code the page words but no host answers is dead text, and a renamed code
// falls back to the generic failure line without a word (2026-11-25).
check('every failure the page words is a code a host answers', () => {
	const script = fs.readFileSync(path.join(PAGE, 'script.js'), 'utf8');
	const block = script.match(/const FAILURE_KEYS = Object\.freeze\(\{([\s\S]*?)\}\);/);
	assert.ok(block, 'script.js declares FAILURE_KEYS');
	const worded = [...block[1].matchAll(/^\s*([a-z_]+):/gm)].map((match) => match[1]);
	assert.ok(worded.includes('helpers_missing'), 'the Linux helpers failure is worded');
	const linux = Object.values(
		JSON.parse(fs.readFileSync(path.join(SHARED, 'layouts/data/defaults.json'), 'utf8')).registry
			.failures
	);
	const macos = codesIn(
		'macos/layouts/engine/registry/registry.lua',
		/^M\.FAILURE_\w+ = "([a-z_]+)"/gm
	);
	assert.deepEqual(
		worded.filter((code) => !linux.includes(code) && !macos.includes(code)),
		[],
		'each worded failure is a Linux (registry.failures) or macOS registry code'
	);
	// install_system: the Windows composer's registration codes, the Linux pkexec
	// run's (registry.failures), then the page's own.
	const system = script.match(
		/const SYSTEM_INSTALL_FAILURE_KEYS = Object\.freeze\(\{([\s\S]*?)\}\);/
	);
	assert.ok(system, 'script.js declares SYSTEM_INSTALL_FAILURE_KEYS');
	const systemCodes = [...system[1].matchAll(/^\s*([a-z_]+):/gm)].map((match) => match[1]);
	const composer = Object.values(
		JSON.parse(fs.readFileSync(path.join(SHARED, 'layouts/data/defaults.json'), 'utf8')).composer
			.failures
	);
	assert.deepEqual(
		systemCodes.filter(
			(code) => !composer.includes(code) && !linux.includes(code) && code !== 'compile_failed'
		),
		[],
		'each worded install_system failure is a Windows registration code, a Linux registry code or the page compile failure'
	);
	for (const code of [
		'elevation_refused',
		'foreign_layout',
		'profile_not_added',
		'install_failed',
		'pkexec_missing',
		'auth_cancelled',
		'system_install_failed'
	])
		assert.ok(systemCodes.includes(code), `${code} is worded`);
});

Promise.all(pending).then(() => {
	console.log(`\n${passes} passed, ${failures} failed`);
	if (failures > 0) process.exit(1);
});
