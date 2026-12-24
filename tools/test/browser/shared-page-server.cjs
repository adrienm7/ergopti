// tools/test/browser/shared-page-server.cjs

/**
 * ==============================================================================
 * MODULE: Shared Page Server
 * DESCRIPTION:
 * What the browser tests of one shared page have in common: the shared pages on
 * a local port, the English catalogue as the drivers fill it, and the text of an
 * element as it is read.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/products.cjs');

const TYPES = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css' };
const LOCALES = shared('core', 'i18n', 'data', 'locales');

/** The English texts, product names filled in. */
const englishStrings = () =>
	fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, 'en.json'), 'utf8')));

/** Serves the shared pages, and nothing outside their folder. */
function serve() {
	const root = shared('ui');
	const server = http.createServer((request, response) => {
		const file = path.join(root, decodeURIComponent(new URL(request.url, 'http://x').pathname));
		if (!file.startsWith(root + path.sep) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404).end();
			return;
		}
		response.writeHead(200, { 'content-type': TYPES[path.extname(file)] || 'text/plain' });
		response.end(fs.readFileSync(file));
	});
	return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve(server)));
}

/** An element's text, its spaces collapsed. */
const text = (page, selector) =>
	page.locator(selector).evaluate((node) => node.textContent.replace(/\s+/g, ' ').trim());

module.exports = { englishStrings, serve, text };
