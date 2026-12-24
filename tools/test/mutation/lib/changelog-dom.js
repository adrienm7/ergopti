// tools/test/mutation/lib/changelog-dom.js

/**
 * ==============================================================================
 * MODULE: Changelog Page Minimal DOM
 * DESCRIPTION:
 * Runs the real changelog page scripts, in the order index.html lists them, in
 * a vm context over a small hand-written DOM built from that same index.html.
 * Timers, the network and the native bridges are recording stand-ins the tests
 * drive; every collaborator script of the page is the production one.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const UI = path.resolve(HERE, '../../../../apps/ergoptia/src/_shared/ui');
const PAGE = path.join(UI, 'changelog');
const HTML = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const VOID_TAGS = new Set(['meta', 'link', 'br', 'hr', 'img', 'input']);

// The display preferences and the locale loader are left out: the tests seed the
// catalogue as they would, and nothing of script.js reads them.
const HOST_SHELL = ['../a11y_prefs.js', '../page_locale.js', '../i18n.js'];

// Compiled once per test file: every page runs the same scripts again.
const SCRIPTS = [...HTML.matchAll(/<script src="([^"]+)"><\/script>/g)]
	.filter((match) => !HOST_SHELL.includes(match[1]))
	.map((match) => {
		const filename = path.resolve(PAGE, match[1]);
		return new vm.Script(fs.readFileSync(filename, 'utf8'), { filename });
	});

/** A text node. */
class TextNode {
	/** @param {string} text Node content. */
	constructor(text) {
		this.data = String(text);
		this.nodeType = 3;
		this.parentNode = null;
	}
	get textContent() {
		return this.data;
	}
}

/** The subset of Element the changelog page and its renderers use. */
class Element {
	/**
	 * @param {string} tag Lower-case tag name.
	 * @param {Object} doc Owning document.
	 */
	constructor(tag, doc) {
		this.tag = tag;
		this.tagName = tag.toUpperCase();
		this.nodeType = 1;
		this.doc = doc;
		this.childNodes = [];
		this.parentNode = null;
		this.attributes = new Map();
		this.listeners = {};
		this.style = { display: '' };
		this.hidden = false;
		this.disabled = false;
		this.title = '';
		this.value = 0;
		this.onclick = null;
		this.onkeydown = null;
		this.textWrites = 0;
		const element = this;
		this.classList = {
			contains: (name) => element.className.split(' ').includes(name),
			add: (name) => element.classList.toggle(name, true),
			toggle(name, force) {
				const names = element.className.split(' ').filter(Boolean);
				const has = names.includes(name);
				const wanted = force === undefined ? !has : !!force;
				if (wanted && !has) names.push(name);
				if (!wanted && has) names.splice(names.indexOf(name), 1);
				element.className = names.join(' ');
				return wanted;
			}
		};
	}
	get className() {
		return this.attributes.get('class') || '';
	}
	set className(value) {
		this.attributes.set('class', String(value));
	}
	get children() {
		return this.childNodes.filter((node) => node instanceof Element);
	}
	get textContent() {
		return this.childNodes.map((node) => node.textContent).join('');
	}
	set textContent(value) {
		this.textWrites += 1;
		this.childNodes = [];
		if (value !== null && value !== undefined && value !== '') {
			this.appendChild(new TextNode(value));
		}
	}
	appendChild(node) {
		node.parentNode = this;
		this.childNodes.push(node);
		return node;
	}
	replaceChildren(...nodes) {
		for (const node of this.childNodes) node.parentNode = null;
		this.childNodes = [];
		for (const node of nodes) this.appendChild(node);
	}
	setAttribute(name, value) {
		this.attributes.set(name, String(value));
	}
	getAttribute(name) {
		return this.attributes.has(name) ? this.attributes.get(name) : null;
	}
	removeAttribute(name) {
		this.attributes.delete(name);
	}
	addEventListener(type, listener) {
		(this.listeners[type] = this.listeners[type] || []).push(listener);
	}
	/** A user click: a disabled button takes none, as in a browser. */
	click() {
		if (this.disabled) return;
		const event = { currentTarget: this, target: this, preventDefault() {} };
		for (const listener of this.listeners.click || []) listener(event);
		if (this.onclick) this.onclick(event);
	}
	/**
	 * A key press on this element.
	 * @param {string} key KeyboardEvent.key.
	 * @returns {boolean} Whether the default action was prevented.
	 */
	press(key) {
		let prevented = false;
		this.onkeydown({
			key,
			currentTarget: this,
			preventDefault: () => {
				prevented = true;
			}
		});
		return prevented;
	}
	focus() {
		this.doc.activeElement = this;
	}
	/** Every descendant element, in document order. */
	descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants()]);
	}
}

/**
 * Builds the document of index.html.
 * @param {string[]} omit Ids of elements to leave out.
 * @returns {Object} The document.
 */
function makeDocument(omit) {
	const doc = {
		activeElement: null,
		readyState: 'complete',
		listeners: {},
		createElement: (tag) => new Element(tag, doc),
		createTextNode: (text) => new TextNode(text),
		addEventListener(type, listener) {
			(doc.listeners[type] = doc.listeners[type] || []).push(listener);
		},
		getElementById: (id) =>
			doc.root.descendants().find((el) => el.getAttribute('id') === id) || null,
		querySelectorAll(selector) {
			const all = doc.root.descendants();
			if (selector === '[data-i18n]') return all.filter((el) => el.attributes.has('data-i18n'));
			if (selector === '.release-item') {
				return all.filter((el) => el.classList.contains('release-item'));
			}
			throw new Error(`Unsupported selector: ${selector}`);
		}
	};
	doc.root = new Element('#document', doc);
	doc.documentElement = { lang: 'en' };
	const stack = [doc.root];
	const tokens = HTML.replace(/<!--[\s\S]*?-->|<!doctype[^>]*>/gi, '').matchAll(
		/<\/([a-z0-9]+)\s*>|<([a-z0-9]+)((?:\s+[a-z0-9-]+(?:="[^"]*")?)*)\s*\/?>|([^<]+)/gi
	);
	for (const [, closing, tag, attrs, text] of tokens) {
		if (closing) stack.pop();
		else if (tag) {
			const el = new Element(tag, doc);
			for (const [, name, value] of attrs.matchAll(/([a-z0-9-]+)(?:="([^"]*)")?/gi)) {
				el.setAttribute(name, value || '');
				if (name === 'hidden') el.hidden = true;
				if (name === 'style' && /display:\s*none/.test(value)) el.style.display = 'none';
			}
			if (!omit.includes(el.getAttribute('id'))) stack[stack.length - 1].appendChild(el);
			if (!VOID_TAGS.has(tag)) stack.push(el);
		} else if (text.trim()) stack[stack.length - 1].appendChild(new TextNode(text.trim()));
	}
	return doc;
}

/**
 * Serializes an element's content as compact markup, to compare whole subtrees.
 * @param {Element|TextNode} node
 * @returns {string}
 */
function markup(node) {
	if (node instanceof TextNode) return node.data;
	const attrs = [...node.attributes].map(([name, value]) => ` ${name}="${value}"`).join('');
	return `<${node.tag}${attrs}>${node.childNodes.map(markup).join('')}</${node.tag}>`;
}

/** The catalogue a page receives; templates carry every placeholder they may use. */
const STRINGS = Object.freeze({
	'updater.channel.main': 'Stable',
	'updater.channel.dev': 'Beta',
	'button.confirm': 'Confirm',
	'button.cancel': 'Cancel',
	'update_check.needs_system': '{tag} needs {requirement}',
	'changelog_window.window_title': 'Versions',
	'changelog_window.loading': 'Loading',
	'changelog_window.open_github': 'View on GitHub',
	'changelog_window.retry': 'Retry',
	'changelog_window.open_releases_page': 'Releases page',
	'changelog_window.subscribed_to': 'You follow {channel}',
	'changelog_window.subscribe': 'Follow {channel}',
	'changelog_window.subscribe_restart': 'Restart for {channel}?',
	'changelog_window.subscribe_failed': 'Refused',
	'changelog_window.error_network': 'E-network',
	'changelog_window.error_parse': 'E-parse',
	'changelog_window.error_timeout': 'E-timeout',
	'changelog_window.error_rate_limited': 'E-rate',
	'changelog_window.no_releases': 'No release',
	'changelog_window.no_notes': 'No notes',
	'changelog_window.badge_prerelease': 'Pre',
	'changelog_window.badge_latest': 'Latest',
	'changelog_window.badge_installed': 'Installed',
	'changelog_window.section_changelog': 'Changes',
	'changelog_window.section_downloads': 'Files',
	'changelog_window.install_release': 'Install',
	'changelog_window.rollback_release': 'Go back',
	'changelog_window.installed_note': 'You run it',
	'changelog_window.install_handoff_note': 'Updater does it',
	'changelog_window.install_handed_off': 'handed {tag} [{path}]',
	'changelog_window.install_backing_up': 'backup {tag} [{path}]',
	'changelog_window.install_downloading': 'download {tag} [{path}]',
	'changelog_window.install_installing': 'installing {tag} [{path}]',
	'changelog_window.install_restarting': 'restarting {tag} [{path}]',
	'changelog_window.install_restart_pending': 'pending {tag} [{path}]',
	'changelog_window.install_restart_now': 'Restart now',
	'changelog_window.install_error_unexpected': 'unexpected {tag} {tag} [{path}]',
	'changelog_window.install_error_disk_full': 'disk full for {tag}',
	'changelog_window.install_backup_kept': 'kept {path} {path}',
	'changelog_window.install_blocked_source_run': 'source run',
	'changelog_window.restore_available': 'saved {tag} {date} [{path}]',
	'changelog_window.restore_running': 'restoring {tag} [{path}]',
	'changelog_window.restore_done': 'restored {tag} [{path}]',
	'changelog_window.restore_error_unexpected': 'restore failed {tag} [{path}]',
	'changelog_window.restore_error_locked': 'locked {tag}',
	'changelog_window.restore_button': 'Restore',
	'network.failure.offline': 'You are offline',
	'network.action.retry': 'Try again',
	'error_dialog.open_log': 'Open log'
});

/**
 * Loads one changelog page.
 * @param {Object} [options]
 * @param {string} [options.host] 'webkit' (default), 'webview', 'document' or 'none'.
 * @param {Object} [options.globals] Values the host seeds before the page runs.
 * @param {Object|null} [options.strings] Catalogue, or null before it arrived.
 * @param {string[]} [options.omit] Ids of elements left out of the document.
 * @param {string} [options.readyState] document.readyState while the scripts run.
 * @param {boolean} [options.abort] Whether the engine has AbortController.
 * @param {boolean} [options.fetch] Whether the engine has fetch.
 * @param {function(Object): void} [options.beforeScript] Runs before script.js.
 * @returns {Object} The page and its drivers.
 */
function loadPage(options = {}) {
	const {
		host = 'webkit',
		globals = {},
		strings = STRINGS,
		omit = [],
		readyState = 'complete',
		abort = true,
		fetch = true,
		beforeScript
	} = options;
	const doc = makeDocument(omit);
	doc.readyState = readyState;
	const posted = [];
	const timers = new Map();
	const fetches = [];
	const errors = [];
	let now = 0;
	let nextTimer = 0;
	const record = (message) =>
		posted.push(typeof message === 'string' ? message : JSON.parse(JSON.stringify(message)));
	const g = {
		process,
		document: doc,
		console: { error: (...args) => errors.push(args), log() {}, warn() {} },
		URL,
		TextDecoder,
		atob,
		crypto: { getRandomValues: (bytes) => bytes.fill(1) },
		addEventListener() {},
		setTimeout(fn, delay) {
			nextTimer += 1;
			timers.set(nextTimer, { fn, delay, at: now + delay });
			return nextTimer;
		},
		clearTimeout(id) {
			timers.delete(id);
		}
	};
	g.window = g;
	if (abort) g.AbortController = AbortController;
	if (fetch) {
		g.fetch = (url, init) =>
			new Promise((resolve, reject) => fetches.push({ url, init, resolve, reject }));
	}
	if (host === 'webview') {
		g.chrome = {
			webview: { postMessage: (text) => record(text[0] === '{' ? JSON.parse(text) : text) }
		};
	}
	if (host === 'webkit' || host === 'document') {
		g.webkit = { messageHandlers: { changelog_bridge: { postMessage: record } } };
	}
	if (host === 'document') g.__ergopti_host_capabilities = { document_bridge: true };
	if (strings) g._i18n_strings = strings;
	Object.assign(g, globals);
	vm.createContext(g);
	SCRIPTS.forEach((script, index) => {
		if (index === SCRIPTS.length - 1 && beforeScript) beforeScript(g);
		script.runInContext(g);
	});

	const page = {
		g,
		doc,
		posted,
		fetches,
		timers,
		errors,
		/** @returns {Element|null} */
		$: (id) => doc.getElementById(id),
		/** Text of an element. */
		text: (id) => doc.getElementById(id).textContent,
		/** CSS display of an element, as the page set it. */
		display: (id) => doc.getElementById(id).style.display,
		/** The release rows' buttons. */
		items: () => doc.querySelectorAll('.release-item'),
		/** Tags listed in the sidebar. */
		listed: () => page.items().map((item) => item.children[0].textContent),
		/** Messages posted since the last call. */
		take: () => posted.splice(0),
		/** Delays of the armed timers. */
		delays: () => [...timers.values()].map((timer) => timer.delay),
		/** Moves the clock, firing every timer that falls due. */
		advance(ms) {
			now += ms;
			for (const [id, timer] of [...timers]) {
				if (timer.at <= now && timers.delete(id)) timer.fn();
			}
		},
		/** Lets promise callbacks run. */
		settle: () => new Promise((resolve) => setImmediate(resolve)),
		/** Answers as the Linux host does. */
		respond(response, bridge = 'changelog_bridge') {
			g.__hostBridgeResponse(bridge, false, encodeURIComponent(JSON.stringify(response)));
		}
	};
	return page;
}

/**
 * A release record as the GitHub API shapes it.
 * @param {string} tag Release tag.
 * @param {Object} [extra] Fields to add or replace.
 * @returns {Object}
 */
function release(tag, extra = {}) {
	return {
		tag_name: tag,
		prerelease: tag.includes('-dev'),
		published_at: '2026-03-05T12:30:00Z',
		html_url: `https://github.com/adrienm7/ergopti/releases/tag/${tag}`,
		body: `Notes of ${tag}`,
		...extra
	};
}

/** A plain copy of a value made inside the page's realm. */
function plain(value) {
	return JSON.parse(JSON.stringify(value));
}

export { loadPage, release, markup, plain, STRINGS };
