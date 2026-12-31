// tools/test/lib/app-window-host.cjs

/**
 * ==============================================================================
 * MODULE: App Window Host
 * DESCRIPTION:
 * What the browser tests of the app's own WebView windows put in place of a
 * native host: a loopback server serving the folder that holds the app folder
 * as the hosts' virtual hosts do, and the fake host run in the page before its scripts (the locale seed,
 * one driver family's bridge and a log of the messages the page posts).
 * The accessibility scan (app-windows-accessibility.playwright.cjs) and the
 * reading preferences check (app-windows-reading.playwright.cjs) share it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { textPlaceholders } = require('../../lib/product/products.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

/** The app folder, the parent of its shared tree. */
const APP_ROOT = path.dirname(repoPaths.abs('ergoptia.shared'));

/** The folder served by default: the one holding the app folder, as on the hosts. */
const APP_SERVE_ROOT = path.dirname(APP_ROOT);

/** The app folder's name below the served folder, the first segment of its URLs. */
const APP_FOLDER = path.basename(APP_ROOT);

const TYPES = {
	'.html': 'text/html',
	'.js': 'text/javascript',
	'.mjs': 'text/javascript',
	'.css': 'text/css',
	'.json': 'application/json',
	'.svg': 'image/svg+xml',
	'.png': 'image/png',
	'.woff2': 'font/woff2',
	'.toml': 'text/plain'
};

/**
 * Serves a folder read-only on loopback, as the hosts' virtual hosts serve a
 * window.
 * @param {string} root - Absolute path of the folder (APP_SERVE_ROOT by default).
 * @param {number} port - 0 for any free port.
 */
function serveStatic(root, port) {
	const server = http.createServer((request, response) => {
		const pathname = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
		const file = path.resolve(root, pathname.slice(1));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404);
			response.end();
			return;
		}
		response.setHeader('Content-Type', TYPES[path.extname(file)] || 'application/octet-stream');
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve, reject) => {
		server.once('error', reject);
		server.listen(port, '127.0.0.1', () => resolve(server));
	});
}

/**
 * The fake host, run in the page before its own scripts: the seed the real
 * hosts prepend (locale), the bridge of one driver family, and a message log.
 * A fixture's host function, when it has one, answers each message the page
 * posts, as the native host does with ExecuteScript / evaluateJavaScript.
 * @param {{bridge: string, family: string, locale: string, host: string|null}} seed
 */
function installFakeHost(seed) {
	window._i18n_locale = seed.locale;
	window.__hostMessages = [];
	// The fixture's answer, compiled from its source in the page's own realm.
	const answer = seed.host ? (0, eval)('(' + seed.host + ')') : null;
	const receive = (raw) => {
		let message = raw;
		if (typeof raw === 'string')
			try {
				message = JSON.parse(raw);
			} catch (_) {
				message = raw;
			}
		window.__hostMessages.push(message);
		if (answer) setTimeout(() => answer(message), 0);
	};
	if (seed.family === 'windows')
		window.chrome = {
			webview: {
				postMessage: receive,
				addEventListener() {},
				removeEventListener() {}
			}
		};
	else
		window.webkit = {
			messageHandlers: {
				[seed.bridge]: { postMessage: (payload) => receive(JSON.parse(JSON.stringify(payload))) }
			}
		};
}

/**
 * The texts a native host sends its window: the catalogue of the window's
 * language with the product names filled in, as every host's reader fills
 * them. Runs in the page, declared in each fixture host by bindHostGlobals.
 * @param {Object<string, string>} names - Placeholder values (products.cjs).
 * @returns {Promise<Object<string, string>>}
 */
async function readCatalogue(names) {
	const answer = await fetch(`../../core/i18n/data/locales/${window._i18n_locale}.json`);
	return Object.fromEntries(
		Object.entries(await answer.json()).map(([key, text]) => [
			key,
			String(text).replace(/\{@([a-z][a-z0-9_]*)\}/g, (whole, name) => names[name] ?? whole)
		])
	);
}

/**
 * Binds Node-side constants into fixture host functions. A host function runs
 * in the page from its source text (installFakeHost compiles host.toString()),
 * where the fixture module's constants do not exist; each host is replaced by
 * one whose source declares those constants and hostCatalogue(), then returns
 * the original host.
 * @param {Object<string, *>} globals JSON-serializable constants, by name.
 * @param {object[]} targets Window fixtures, some with a host function.
 * @returns {object[]} The same fixtures, their hosts bound.
 */
function bindHostGlobals(globals, targets) {
	const declarations = Object.entries(globals)
		.map(([name, value]) => `const ${name} = ${JSON.stringify(value)};`)
		.concat(
			`const hostCatalogue = () => (${readCatalogue})(${JSON.stringify(textPlaceholders())});`
		)
		.join('\n');
	for (const target of targets) {
		if (typeof target.host !== 'function') continue;
		const original = target.host;
		const bound = function (...args) {
			return original.apply(this, args);
		};
		// A function expression, as the fixture checks and installFakeHost compile.
		bound.toString = () =>
			`function (...hostArgs) { ${declarations} return (${original.toString()}).apply(this, hostArgs); }`;
		target.host = bound;
	}
	return targets;
}

/** Waits until the page's locale strings have landed, as a host's late calls do. */
function stringsLoaded(page) {
	return page.waitForFunction(
		() => window._i18n_strings && Object.keys(window._i18n_strings).length > 100
	);
}

module.exports = {
	stringsLoaded,
	APP_SERVE_ROOT,
	APP_FOLDER,
	serveStatic,
	installFakeHost,
	bindHostGlobals
};
