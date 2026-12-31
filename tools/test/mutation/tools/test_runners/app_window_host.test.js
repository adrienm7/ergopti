// tools/test/mutation/tools/test_runners/app_window_host.test.js

/**
 * ==============================================================================
 * MODULE: The Host Of The App Windows In A Browser
 * DESCRIPTION:
 * What the static server gives and refuses, what a page tells the fake host of
 * each system and is answered, and what a fixture's answer finds in the page.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import http from 'node:http';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const require = createRequire(import.meta.url);
const host = require('../../../lib/app-window-host.cjs');

test('the folder served is the one that holds the app', () => {
	const shared = repoPaths.abs('ergoptia.shared');
	assert.equal(path.join(host.APP_SERVE_ROOT, host.APP_FOLDER, path.basename(shared)), shared);
});

/** Asks a server for a path as it is written, which fetch() would clean. */
const ask = (server, asked) =>
	new Promise((resolve, reject) => {
		const request = http.get(
			{ host: '127.0.0.1', port: server.address().port, path: asked },
			(response) => {
				let body = '';
				response.setEncoding('utf8').on('data', (text) => (body += text));
				response.on('end', () =>
					resolve([response.statusCode, response.headers['content-type'], body])
				);
			}
		);
		request.on('error', reject);
	});

test('each file is served with its type, and nothing outside the folder', async (t) => {
	const outer = temporary(t);
	const root = path.join(outer, 'root');
	fs.mkdirSync(path.join(root, 'sub folder'), { recursive: true });
	fs.mkdirSync(path.join(outer, 'root2'));
	fs.writeFileSync(path.join(outer, 'root2', 'secret.txt'), 'secret');
	fs.writeFileSync(path.join(outer, 'secret.txt'), 'secret');
	const types = {
		...{
			html: 'text/html',
			js: 'text/javascript',
			mjs: 'text/javascript',
			css: 'text/css',
			json: 'application/json'
		},
		...{
			svg: 'image/svg+xml',
			png: 'image/png',
			woff2: 'font/woff2',
			toml: 'text/plain',
			bin: 'application/octet-stream'
		}
	};
	for (const name of Object.keys(types)) fs.writeFileSync(path.join(root, `a.${name}`), name);
	fs.writeFileSync(path.join(root, 'sub folder', 'é.html'), 'deep');
	const server = await host.serveStatic(root, 0);
	t.after(() => server.close());
	assert.equal(server.address().address, '127.0.0.1');
	for (const [name, type] of Object.entries(types))
		assert.deepEqual(await ask(server, `/a.${name}?v=1`), [200, type, name]);
	assert.deepEqual(await ask(server, '/sub%20folder/%C3%A9.html'), [200, 'text/html', 'deep']);
	for (const asked of [
		'/none.html',
		'/',
		'/sub%20folder',
		'/..%2Fsecret.txt',
		'/..%2Froot2%2Fsecret.txt'
	])
		assert.deepEqual((await ask(server, asked)).toSpliced(1, 1), [404, ''], asked);
	await assert.rejects(host.serveStatic(root, server.address().port), { code: 'EADDRINUSE' });
});

/** Installs the fake host in a page of its own realm. */
function installed(seed) {
	const window = {};
	const timers = [];
	const context = vm.createContext({ window, setTimeout: (job, ms) => timers.push([job, ms]) });
	context.window = window;
	vm.runInContext(`(${host.installFakeHost})(${JSON.stringify(seed)})`, context);
	return { window, timers, context };
}
const plain = (value) => JSON.parse(JSON.stringify(value));

test('a page speaks to the host of its system', () => {
	const { window: windows } = installed({ family: 'windows', locale: 'fr' });
	assert.equal(windows._i18n_locale, 'fr');
	assert.ok(!('webkit' in windows));
	windows.chrome.webview.addEventListener();
	windows.chrome.webview.removeEventListener();
	windows.chrome.webview.postMessage('{"a":1}');
	windows.chrome.webview.postMessage('not json');
	windows.chrome.webview.postMessage({ b: 2 });
	assert.deepEqual(plain(windows.__hostMessages), [{ a: 1 }, 'not json', { b: 2 }]);
	const { window: webkit, timers } = installed({
		family: 'webkit',
		bridge: 'editor',
		locale: 'en'
	});
	assert.ok(!('chrome' in webkit));
	const sent = { text: 'kept' };
	webkit.webkit.messageHandlers.editor.postMessage(sent);
	sent.text = 'changed since';
	assert.deepEqual(plain(webkit.__hostMessages), [{ text: 'kept' }]);
	assert.deepEqual(timers, [], 'a host without an answer gives none');
});

test('the answer of a fixture comes after the message, in the page', () => {
	const { window, timers } = installed({
		family: 'windows',
		locale: 'en',
		host: '(message) => { window.answered = message.a; }'
	});
	window.chrome.webview.postMessage('{"a":5}');
	assert.equal(window.answered, undefined);
	const [[job, ms]] = timers;
	assert.equal(ms, 0);
	job();
	assert.equal(window.answered, 5);
});

test('a fixture keeps its answer, and finds its values and the texts of the host in the page', async () => {
	const own = {
		id: 'one',
		host(more) {
			return [this?.id, typeof limit === 'undefined' ? 'unset' : limit, more];
		}
	};
	const bare = { id: 'two' };
	const targets = [own, bare];
	assert.equal(host.bindHostGlobals({ limit: { a: 3 } }, targets), targets);
	assert.deepEqual(own.host('x'), ['one', 'unset', 'x']);
	assert.ok(!('host' in bare));
	const asked = [];
	const answer = { plain: 'Text', named: '{@app} and {@nobody} {x}', count: 4 };
	const context = vm.createContext({
		window: { _i18n_locale: 'de' },
		fetch: async (url) => (asked.push(url), { json: async () => answer }),
		page: { id: 'page' }
	});
	const inPage = {
		host: async function answers(more) {
			return [this.id, limit.a, more, await hostCatalogue()]; // eslint-disable-line no-undef
		}
	};
	host.bindHostGlobals({ limit: { a: 3 } }, [inPage]);
	const [id, bound, more, texts] = await vm.runInContext(
		`(${inPage.host}).call(page, 'm')`,
		context
	);
	assert.deepEqual([id, bound, more], ['page', 3, 'm']);
	assert.deepEqual(asked, ['../../core/i18n/data/locales/de.json']);
	const { textPlaceholders } = require('../../../../lib/product/products.cjs');
	assert.ok(textPlaceholders().app);
	assert.deepEqual(plain(texts), {
		plain: 'Text',
		named: `${textPlaceholders().app} and {@nobody} {x}`,
		count: '4'
	});
});

/** The module whose page functions run here, on a window the test holds. */
function here(more = {}) {
	const window = {};
	const timers = [];
	const { exports } = load(tool('test', 'lib', 'app-window-host.cjs'), {
		extra: '\nmodule.exports = { ...module.exports, readCatalogue };',
		globals: { window, setTimeout: (job, ms) => timers.push([job, ms]), ...more },
		fakes: { fs, http }
	});
	return { ...exports, window, timers };
}

test('the page functions do the same in the realm of the tests', async () => {
	const webkit = here();
	webkit.installFakeHost({ family: 'webkit', bridge: 'editor', locale: 'fr' });
	webkit.window.webkit.messageHandlers.editor.postMessage({ a: 1 });
	webkit.window.webkit.messageHandlers.editor.postMessage('{"a":2}');
	webkit.window.webkit.messageHandlers.editor.postMessage([3]);
	assert.deepEqual(webkit.window.__hostMessages, [{ a: 1 }, { a: 2 }, [3]]);
	assert.deepEqual([webkit.timers, 'chrome' in webkit.window], [[], false]);
	const windows = here();
	windows.installFakeHost({
		family: 'windows',
		locale: 'en',
		host: 'function (message) { message.answered = true; }'
	});
	windows.window.chrome.webview.postMessage('{"b":1}');
	assert.equal('webkit' in windows.window, false);
	const [[job, ms]] = windows.timers;
	assert.deepEqual([windows.timers.length, ms], [1, 0]);
	job();
	assert.deepEqual(windows.window.__hostMessages, [{ b: 1, answered: true }]);
	const asked = [];
	const texts = { a: '{@app} {@nobody}', b: 2 };
	const reader = here({ fetch: async (url) => (asked.push(url), { json: async () => texts }) });
	reader.window._i18n_locale = 'fr';
	assert.deepEqual(await reader.readCatalogue({ app: 'App' }), { a: 'App {@nobody}', b: '2' });
	assert.deepEqual(asked, ['../../core/i18n/data/locales/fr.json']);
});

test('what is declared before an answer is one statement per line', () => {
	const own = { id: 'one', host: () => {} };
	host.bindHostGlobals({ one: 1, two: 2 }, [own]);
	assert.ok(`${own.host}`.startsWith('function (...hostArgs) { const one = 1;\nconst two = 2;\n'));
});
