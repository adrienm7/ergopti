/**
 * tools/test/support/metrics-apps-page.cjs
 * ==============================================================================
 * MODULE: Loaded Metrics Dashboard Page Fixture
 * DESCRIPTION:
 * Executes every script declared by the real HTML with explicit browser ports.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../../lib/product/products.cjs');

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const uiRoot = path.resolve(__dirname, '../../../apps/ergoptia/src/common/ui');
const { computedProperty, themeProperties } = require('./theme-tokens.cjs');
const { scriptElements } = require('../lib/html-scan.cjs');
const { HANG_BOUND_MS } = require('../lib/hang-bound.cjs');
const { requireScripts } = require('./declared_scripts.cjs');

/** Runs a function once per argument: the sources do not change while a test runs. */
function once(load) {
	const results = new Map();
	return (key) => {
		if (!results.has(key)) results.set(key, load(key));
		return results.get(key);
	};
}

const readSource = once((file) => fs.readFileSync(file, 'utf8'));
// Compiled once, run in each page's own context.
const compiledFile = once((filename) => new vm.Script(readSource(filename), { filename }));
// As text: each page parses its own copy, which it may change.
const catalogueText = once((file) => JSON.stringify(fillCatalogue(JSON.parse(readSource(file)))));

/**
 * The custom properties a page's computed root style answers in the light
 * appearance: theme.css's, then the page's own style.css first :root block,
 * as the browser resolves them (the page's charts read their series hues
 * from its stylesheet and fail fast without them).
 * @param {string} app The page's folder under common/ui.
 * @returns {Map<string, string>} Each property name and its declared value.
 */
function readRootProperties(app) {
	const properties = themeProperties();
	const css = fs
		.readFileSync(path.join(uiRoot, app, 'style.css'), 'utf8')
		.replace(/\/\*[\s\S]*?\*\//g, '');
	const root = css.match(/:root\s*\{([^}]*)\}/);
	if (!root) throw new Error(`${app}/style.css declares no :root block`);
	for (const match of root[1].matchAll(/(--[\w-]+)\s*:\s*([^;]+);/g))
		properties.set(match[1], match[2].trim());
	return properties;
}

const rootProperties = once(readRootProperties);

/**
 * Loads the real page declarations; timers, network and canvas remain browser ports.
 * @param {string} host Host transport to expose: macos, linux, windows or edge.
 * @param {function(string, object): void} [afterScript] Read-only observer after each real script.
 * @param {{hash?: string, fetch?: function(string): Promise<object>}} [ports] Browser ports
 *     the Edge sidecar bootstrap reads while the page loads.
 */
function loadMetricsPage(app, host, afterScript, ports = {}) {
	const page = path.join(uiRoot, app, 'index.html');
	const properties = rootProperties(app);
	const bridge = `${app}_bridge`;
	const listeners = [];
	const timers = [];
	const posts = [];
	const diagnostics = [];
	const elements = new Map();
	const messageListeners = [];
	function element() {
		const node = {
			children: [],
			style: {},
			// The keyboard heatmaps mark their container as wired (table.js).
			dataset: {},
			classList: { toggle() {} },
			addEventListener() {},
			focus() {},
			appendChild(child) {
				child.parentNode = this;
				this.children.push(child);
			},
			insertBefore(child) {
				child.parentNode = this;
				this.children.unshift(child);
			},
			remove() {
				const parent = this.parentNode;
				if (parent) parent.children = parent.children.filter((child) => child !== this);
				this.parentNode = null;
			},
			setAttribute(name, value) {
				this[name] = value;
			},
			querySelectorAll() {
				return [];
			}
		};
		Object.defineProperty(node, 'innerHTML', {
			get() {
				return this.html || '';
			},
			set(value) {
				this.html = value;
				this.children = [];
			}
		});
		return node;
	}
	// Only the selected DOM boundary is supplied. Optional chart canvases and
	// panels are absent, so the actual rendering code skips those native ports.
	for (const id of [
		'date-select',
		'period-select',
		'date-select-container',
		'btn-refresh',
		'btn-add-app',
		'kpi-switches',
		'kpi-unlocks',
		'kpi-wifi',
		'apps-tbody'
	]) {
		elements.set(id, element());
	}
	const document = {
		readyState: 'loading',
		currentScript: null,
		hidden: false,
		// a11y_prefs.js writes the reading preferences on the root (none here).
		documentElement: {
			lang: 'fr',
			style: {},
			setAttribute() {},
			removeAttribute() {},
			getAttribute: () => null
		},
		body: element(),
		head: element(),
		addEventListener(name, callback) {
			listeners.push({ name, callback });
		},
		querySelectorAll() {
			return [];
		},
		// The page's own nodes, then those its scripts appended to the body (a banner).
		getElementById(id) {
			return elements.get(id) || document.body.children.find((child) => child.id === id) || null;
		},
		createElement: element
	};
	const context = vm.createContext({
		document,
		URL,
		URLSearchParams,
		addEventListener(name, callback) {
			listeners.push({ name, callback });
		},
		location: { href: 'about:blank', hash: ports.hash ?? '', search: '', protocol: 'about:' },
		navigator: { language: 'fr-FR', userAgent: 'metrics-page-test' },
		console: Object.fromEntries(
			['log', 'info', 'debug', 'warn', 'error'].map((level) => [
				level,
				(...args) => diagnostics.push({ level, args })
			])
		),
		setTimeout(callback) {
			timers.push(callback);
			return timers.length;
		},
		clearTimeout() {},
		setInterval(callback) {
			timers.push(callback);
			return timers.length;
		},
		clearInterval() {},
		requestAnimationFrame(callback) {
			timers.push(callback);
			return timers.length;
		},
		cancelAnimationFrame() {},
		// The theme's and the page's custom properties, as the browser answers
		// them for the light look.
		// The page stays in the light appearance its colours are read in.
		matchMedia: () => ({ matches: false, addEventListener() {} }),
		getComputedStyle() {
			return { getPropertyValue: (name) => computedProperty(properties, name) };
		},
		fetch:
			ports.fetch ??
			function fetch() {
				return Promise.resolve({ ok: false });
			},
		webkit: {
			messageHandlers: {
				[bridge]: {
					postMessage(body) {
						posts.push(body);
					}
				}
			}
		},
		_i18n_locale: 'fr',
		_i18n_strings: JSON.parse(
			catalogueText(path.resolve(path.dirname(page), '../../core/i18n/data/locales/fr.json'))
		)
	});
	context.window = context;
	context.self = context;
	// Edge --app= has neither the WebKit handlers nor WebView2: only its sidecar fetch.
	if (host === 'edge') delete context.webkit;
	if (host === 'linux') context.__ergopti_host_capabilities = { document_bridge: true };
	if (host === 'windows')
		context.chrome = {
			webview: {
				addEventListener(name, callback) {
					messageListeners.push({ name, callback });
				},
				postMessage(body) {
					posts.push(body);
				}
			}
		};
	const scripts = [];
	const html = readSource(page);
	for (const element of scriptElements(html)) {
		const src = /\bsrc="([^"]+)"/.exec(element.attributes);
		const filename = src ? path.resolve(path.dirname(page), src[1]) : `${page}#inline`;
		scripts.push(src ? src[1] : '#inline');
		const script = src ? compiledFile(filename) : new vm.Script(element.body, { filename });
		script.runInContext(context, { timeout: HANG_BOUND_MS });
		if (afterScript) afterScript(scripts[scripts.length - 1], context);
	}
	requireScripts(scripts, ['charts.js', 'answers.js']);
	return {
		context,
		scripts,
		elements,
		listeners,
		timers,
		posts,
		diagnostics,
		messageListeners,
		html
	};
}

function loadMetricsAppsPage(host = 'macos', afterScript) {
	return loadMetricsPage('metrics_apps', host, afterScript);
}

/**
 * Loads the real typing page; node values and classes come from its HTML.
 * @param {string} [host] Host transport to expose.
 * @param {{hash?: string, fetch?: function(string): Promise<object>}} [ports] Browser ports.
 */
function loadMetricsTypingPage(host = 'macos', ports = {}) {
	const page = loadMetricsPage('metrics_typing', host, undefined, ports);
	for (const match of page.html.matchAll(/<([a-z][a-z0-9]*)\b([^>]*\bid="([^"]+)"[^>]*)>/gi)) {
		// Chart drawing remains an optional browser boundary. The SVG calendar
		// and all text controls are actual production renderers, not replacements.
		if (match[1] === 'canvas') continue;
		const node = page.context.document.createElement(match[1]);
		node.value = match[2].match(/\bvalue="([^"]*)"/)?.[1] || '';
		const classes = new Set((match[2].match(/\bclass="([^"]*)"/)?.[1] || '').split(/\s+/));
		node.classList = {
			contains: (name) => classes.has(name),
			add: (name) => classes.add(name),
			remove: (name) => classes.delete(name),
			toggle: (name) => (classes.has(name) ? classes.delete(name) : classes.add(name))
		};
		page.elements.set(match[3], node);
	}
	return page;
}

/**
 * Keeps the chart each card of the apps window asks for, by the card's id, in
 * place of its markup: the values drawn are read before any rounding.
 * @param {object} context The page's own context.
 * @returns {Object<string, object>} The last chart of each card.
 */
function recordCharts(context) {
	const drawn = {};
	let card = null;
	context.drawCard = (id, draw) => {
		card = id;
		draw({ width: 600, height: 190 });
	};
	const record = (chart) => {
		drawn[card] = chart;
		return '';
	};
	Object.assign(context.AnswerCharts, { columns: record, donut: record });
	Object.assign(context.CardCharts, { stacked: record, pairs: record, spans: record });
	return drawn;
}

module.exports = { loadMetricsAppsPage, loadMetricsTypingPage, recordCharts };
