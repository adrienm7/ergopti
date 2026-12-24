// tools/test/mutation/tools/site-seo/budget.test.js

/**
 * ==============================================================================
 * MODULE: Browser Performance Budget Mutation Suite
 * DESCRIPTION:
 * The build server on the loopback interface (status, type, gzip, base path),
 * the page measurement through a fake browser that runs the page callbacks
 * here, and every limit and target of the budget at and over its value.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import http from 'node:http';
import process from 'node:process';
import test from 'node:test';
import { gunzipSync, gzipSync } from 'node:zlib';

import {
	measurePage,
	runBrowserBudget,
	serveBuild
} from '../../../../site-seo/lib/browser-budget.js';
import { config, folder } from './lib/fixtures.js';

/**
 * One raw request, the body as sent.
 * @param {string} url
 * @param {Record<string, string>} [headers]
 * @returns {Promise<{status: number, headers: object, body: Buffer}>}
 */
const get = (url, headers = {}) =>
	new Promise((resolve, reject) => {
		http
			.get(url, { headers, agent: false }, (response) => {
				const chunks = [];
				response.on('data', (chunk) => chunks.push(chunk));
				response.on('end', () =>
					resolve({
						status: response.statusCode,
						headers: response.headers,
						body: Buffer.concat(chunks)
					})
				);
			})
			.on('error', reject);
	});

/** A server over a temporary build, closed after the test. */
async function serve(t, files, base = '') {
	const root = folder(t, files);
	const server = await serveBuild(root, new Set(Object.keys(files)), base);
	t.after(() => server.close());
	return server;
}

test('every type is served, and text is gzipped when accepted', async (t) => {
	const types = {
		html: ['text/html; charset=utf-8', true],
		js: ['text/javascript; charset=utf-8', true],
		mjs: ['text/javascript; charset=utf-8', true],
		css: ['text/css; charset=utf-8', true],
		json: ['application/json', true],
		svg: ['image/svg+xml', true],
		png: ['image/png', false],
		jpg: ['image/jpeg', false],
		jpeg: ['image/jpeg', false],
		webp: ['image/webp', false],
		avif: ['image/avif', false],
		woff2: ['font/woff2', false],
		ico: ['image/x-icon', false],
		txt: ['text/plain; charset=utf-8', true],
		xml: ['application/xml', true],
		wasm: ['application/wasm', false],
		other: ['application/octet-stream', false],
		PNG: ['image/png', false]
	};
	const text = 'hello '.repeat(50);
	const files = Object.fromEntries(Object.keys(types).map((ext) => [`f-${ext}.${ext}`, text]));
	const server = await serve(t, files);
	assert.match(server.origin, /^http:\/\/127\.0\.0\.1:[1-9]\d*$/);
	for (const [ext, [type, compressed]] of Object.entries(types)) {
		const response = await get(`${server.origin}/f-${ext}.${ext}`, {
			'accept-encoding': 'br, gzip'
		});
		assert.equal(response.status, 200, ext);
		assert.equal(response.headers['content-type'], type, ext);
		assert.equal(response.headers['cache-control'], 'max-age=600');
		assert.equal(response.headers['content-encoding'], compressed ? 'gzip' : undefined, ext);
		const expected = compressed ? gzipSync(Buffer.from(text)) : Buffer.from(text);
		assert.equal(response.headers['content-length'], String(expected.length), ext);
		assert.equal((compressed ? gunzipSync(response.body) : response.body).toString(), text);
	}
	for (const headers of [{}, { 'accept-encoding': 'br' }]) {
		const plain = await get(`${server.origin}/f-html.html`, headers);
		assert.equal(plain.headers['content-encoding'], undefined);
		assert.equal(plain.body.toString(), text);
	}
});

test('the server listens on the loopback address only', async (t) => {
	const listen = t.mock.method(http.Server.prototype, 'listen');
	await serve(t, {});
	assert.deepEqual(listen.mock.calls[0].arguments.slice(0, 2), [0, '127.0.0.1']);
});

test('paths map like Pages, under the base, else the 404 page', async (t) => {
	const files = { 'index.html': 'home', 'a.html': 'A', 'é.html': 'E', '404.html': 'lost' };
	const server = await serve(t, files, '/dev');
	const read = async (url) => {
		const response = await get(server.origin + url);
		return [response.status, response.body.toString()];
	};
	assert.deepEqual(await read('/dev'), [200, 'home']);
	assert.deepEqual(await read('/dev/'), [200, 'home']);
	assert.deepEqual(await read('/dev/a?x=1'), [200, 'A']);
	assert.deepEqual(await read('/a'), [200, 'A']);
	assert.deepEqual(await read('/%C3%A9'), [200, 'E']);
	assert.deepEqual(await read('/device'), [404, 'lost']);
	const bare = await serve(t, { 'a.html': 'A' });
	const missing = await get(`${bare.origin}/none`);
	assert.equal(missing.status, 404);
	assert.equal(missing.body.length, 0);
});

/**
 * A browser whose page runs the callbacks in this process.
 * @param {object} [plan] What the page answers.
 * @returns {{browser: object, log: unknown[][]}}
 */
function fakeBrowser({
	requests = [],
	finished = [],
	tasks = [],
	paint,
	lcp = 0,
	cls = 0,
	now = () => 1e9
} = {}) {
	const log = [];
	const window = { __siteSeoBudget: { lcp, cls, shifts: [], longTasks: tasks } };
	const run = (callback) => {
		const saved = [globalThis.window, globalThis.performance];
		Object.defineProperty(globalThis, 'window', {
			value: window,
			configurable: true,
			writable: true
		});
		Object.defineProperty(globalThis, 'performance', {
			value: {
				now,
				getEntriesByName: (name) =>
					name === 'first-contentful-paint' && paint !== undefined ? [{ startTime: paint }] : []
			},
			configurable: true,
			writable: true
		});
		try {
			return callback();
		} finally {
			Object.defineProperty(globalThis, 'window', {
				value: saved[0],
				configurable: true,
				writable: true
			});
			Object.defineProperty(globalThis, 'performance', {
				value: saved[1],
				configurable: true,
				writable: true
			});
		}
	};
	let onFinished;
	const cdp = {
		send: async (...args) => log.push(['send', ...args]),
		on: (name, handler) => {
			log.push(['on', name]);
			onFinished = handler;
		}
	};
	let router;
	const page = {
		route: async (pattern, handler) => {
			log.push(['route', pattern]);
			router = handler;
		},
		addInitScript: async (script) => log.push(['init', script]),
		goto: async (url, options) => {
			log.push(['goto', url, options]);
			for (const url of requests)
				router({
					request: () => ({ url: () => url }),
					continue: () => log.push(['continue', url]),
					abort: (reason) => log.push(['abort', url, reason])
				});
			for (const encodedDataLength of finished) onFinished({ encodedDataLength });
		},
		evaluate: async (callback) => run(callback),
		waitForTimeout: async (ms) => log.push(['wait', ms])
	};
	const browser = {
		newContext: async (options) => {
			log.push(['context', options]);
			return {
				newPage: async () => page,
				newCDPSession: async (given) => {
					assert.equal(given, page);
					return cdp;
				},
				close: async () => log.push(['closeContext'])
			};
		},
		close: async () => log.push(['closeBrowser'])
	};
	return { browser, log };
}

const PROFILE = {
	latency_ms: 40,
	download_kbps: 800,
	upload_kbps: 400,
	cpu_slowdown: 2,
	settle_ms: 100
};
const of = (log, kind) => log.filter((entry) => entry[0] === kind);

test('measurePage sets the profile, refuses third parties and counts', async () => {
	const { browser, log } = fakeBrowser({
		requests: [
			'http://local/a',
			'data:x',
			'blob:y',
			'https://cdn.test/z',
			'https://x.test/?u=http://local',
			'https://x.test/data:'
		],
		finished: [10, 5],
		paint: 100,
		lcp: 7,
		cls: 0.5,
		tasks: [
			{ start: 0, duration: 100 },
			{ start: 0, duration: 101 },
			{ start: 90, duration: 200 },
			{ start: 200, duration: 40 },
			{ start: 300, duration: 60 }
		]
	});
	const result = await measurePage(browser, 'http://local/p', PROFILE, 'http://local');
	assert.deepEqual(result, {
		fcp: 100,
		lcp: 7,
		cls: 0.5,
		// 101 and 200 and 60 ms tasks end after the paint; 100 ms ends on it
		tbt: 51 + 150 + 10,
		requests: 2,
		bytes: 15,
		blocked: ['https://cdn.test/z', 'https://x.test/?u=http://local', 'https://x.test/data:']
	});
	assert.deepEqual(of(log, 'context'), [['context', { viewport: { width: 1350, height: 940 } }]]);
	assert.deepEqual(of(log, 'route'), [['route', '**/*']]);
	assert.deepEqual(
		of(log, 'continue').map((entry) => entry[1]),
		['http://local/a', 'data:x', 'blob:y']
	);
	assert.deepEqual(
		of(log, 'abort').map((entry) => entry[2]),
		['blockedbyclient', 'blockedbyclient', 'blockedbyclient']
	);
	assert.deepEqual(of(log, 'send'), [
		['send', 'Network.enable'],
		[
			'send',
			'Network.emulateNetworkConditions',
			{ offline: false, latency: 40, downloadThroughput: 102400, uploadThroughput: 51200 }
		],
		['send', 'Emulation.setCPUThrottlingRate', { rate: 2 }]
	]);
	assert.deepEqual(of(log, 'on'), [['on', 'Network.loadingFinished']]);
	assert.deepEqual(of(log, 'goto'), [['goto', 'http://local/p', { waitUntil: 'load' }]]);
	assert.equal(of(log, 'wait').length, 0);
	assert.equal(of(log, 'closeContext').length, 1);
});

test('without a paint the FCP is 0 and every long task counts', async () => {
	const { browser } = fakeBrowser({
		tasks: [
			{ start: 0, duration: 70 },
			{ start: 1, duration: 10 }
		]
	});
	const result = await measurePage(browser, 'u', PROFILE, 'l');
	assert.equal(result.fcp, 0);
	assert.equal(result.tbt, 20);
});

test('the page is read once quiet for the settle window', async (t) => {
	// Quiet for exactly the window after the last task
	let reads = [150, 199, 200];
	const settled = fakeBrowser({
		tasks: [
			{ start: 0, duration: 500 },
			{ start: 60, duration: 40 }
		],
		now: () => reads.shift() ?? 1000
	});
	await measurePage(settled.browser, 'u', PROFILE, 'l');
	assert.deepEqual(of(settled.log, 'wait'), [
		['wait', 100],
		['wait', 100]
	]);
	assert.deepEqual(reads, []);
	// With no task, quiet is counted from the navigation
	reads = [99, 100];
	const quiet = fakeBrowser({ now: () => reads.shift() ?? 1000 });
	await measurePage(quiet.browser, 'u', PROFILE, 'l');
	assert.equal(of(quiet.log, 'wait').length, 1);
});

test('a page that never settles is read after five seconds', async (t) => {
	const clock = [1000, 6000, 6001];
	t.mock.method(Date, 'now', () => clock.shift() ?? 7000);
	const busy = fakeBrowser({ now: () => 0 });
	await measurePage(busy.browser, 'u', PROFILE, 'l');
	assert.equal(of(busy.log, 'wait').length, 1);
});

test('the init script records LCP, layout shifts without input and long tasks', async (t) => {
	const { browser, log } = fakeBrowser();
	await measurePage(browser, 'u', PROFILE, 'l');
	const script = of(log, 'init')[0][1];
	const observers = [];
	const window = {};
	const saved = [globalThis.window, globalThis.PerformanceObserver];
	t.after(() => {
		globalThis.window = saved[0];
		globalThis.PerformanceObserver = saved[1];
	});
	globalThis.window = window;
	globalThis.PerformanceObserver = class {
		constructor(callback) {
			this.callback = callback;
		}
		observe(options) {
			observers.push({ options, emit: (entries) => this.callback({ getEntries: () => entries }) });
		}
	};
	script();
	const store = window.__siteSeoBudget;
	assert.deepEqual(store, { lcp: 0, cls: 0, shifts: [], longTasks: [] });
	assert.deepEqual(
		observers.map((observer) => observer.options),
		['largest-contentful-paint', 'layout-shift', 'longtask'].map((type) => ({
			type,
			buffered: true
		}))
	);
	observers[0].emit([{ startTime: 3 }, { startTime: 9 }]);
	observers[1].emit([
		{ value: 0.25, hadRecentInput: false },
		{ value: 1, hadRecentInput: true },
		{ value: 0.5, hadRecentInput: false }
	]);
	observers[2].emit([{ startTime: 4, duration: 60, name: 'x' }]);
	assert.deepEqual(store, {
		lcp: 9,
		cls: 0.75,
		shifts: [0.25, 0.5],
		longTasks: [{ start: 4, duration: 60 }]
	});
});

/** A budget run over one fake page plan. */
async function budgetRun(t, plan, options = {}, change = () => {}) {
	const made = config((c) => {
		Object.assign(c.gate.browser, { fcp_target_ms: 100, fcp_max_ms: 200 });
		Object.assign(c.gate.budget, {
			max_requests: 2,
			max_third_party_requests: 1,
			max_weight_bytes: 100
		});
		change(c);
	});
	const fake = fakeBrowser(plan);
	const launches = [];
	const chromium = {
		launch: async (given) => {
			launches.push(given);
			return fake.browser;
		}
	};
	const site = {
		files: new Set(),
		pages: [
			{ path: '/p', indexable: true },
			{ path: '/no', indexable: false }
		]
	};
	const root = folder(t);
	const result = await runBrowserBudget(made, site, root, { chromium, ...options });
	return { ...result, launches, log: fake.log };
}

const finding = (rule, message) => ({ page: '/p', rule, message });

test('at its limits a page has no finding, and no note at its targets', async (t) => {
	const lines = [];
	const run = await budgetRun(
		t,
		{ paint: 100, lcp: 300, cls: 0.0004, finished: [60, 40], requests: ['https://a.test/1'] },
		{ base: '/dev', log: (line) => lines.push(line) }
	);
	assert.deepEqual(run.findings, []);
	assert.deepEqual(run.notes, []);
	assert.deepEqual(run.results, [
		{
			page: '/p',
			fcp: 100,
			lcp: 300,
			cls: 0.0004,
			tbt: 0,
			requests: 2,
			bytes: 100,
			blocked: ['https://a.test/1']
		}
	]);
	assert.deepEqual(lines, [
		'  /p: FCP 100 ms, LCP 300 ms, CLS 0.000, TBT 0 ms, 2 requests, 100 bytes'
	]);
	assert.match(of(run.log, 'goto')[0][1], /^http:\/\/127\.0\.0\.1:\d+\/dev\/p$/);
	assert.equal(of(run.log, 'goto').length, 1);
	assert.equal(of(run.log, 'closeBrowser').length, 1);
});

test('over a target is a note, over a limit a finding', async (t) => {
	const targets = await budgetRun(t, { paint: 101, lcp: 301 });
	assert.deepEqual(targets.findings, []);
	assert.deepEqual(targets.notes, [
		finding('fcp', '101 ms, target 100 ms'),
		finding('lcp', '301 ms, target 300 ms')
	]);
	const atMax = await budgetRun(t, { paint: 200, lcp: 400 });
	assert.deepEqual(atMax.findings, []);
	const over = await budgetRun(t, {
		paint: 201,
		lcp: 401,
		cls: 0.001,
		tasks: [{ start: 300, duration: 51 }],
		finished: [50, 50, 1],
		requests: ['https://a.test/1', 'https://a.test/1']
	});
	assert.deepEqual(over.notes, []);
	assert.deepEqual(over.findings, [
		finding('fcp', '201 ms, limit 200 ms'),
		finding('lcp', '401 ms, limit 400 ms'),
		finding('cls', '0.001, limit 0'),
		finding('tbt', '1 ms, limit 0 ms'),
		finding('requests', '3, limit 2'),
		finding('weight', '101 bytes, limit 100 bytes'),
		finding('third-party', '2 third-party requests (https://a.test/1), budget 1')
	]);
	const two = await budgetRun(t, { requests: ['https://a.test/1', 'https://b.test/'] });
	assert.equal(
		two.findings[0].message,
		'2 third-party requests (https://a.test/1, https://b.test/), budget 1'
	);
});

test('CHROMIUM_EXECUTABLE chooses the browser', async (t) => {
	const saved = process.env.CHROMIUM_EXECUTABLE;
	t.after(() => {
		if (saved === undefined) delete process.env.CHROMIUM_EXECUTABLE;
		else process.env.CHROMIUM_EXECUTABLE = saved;
	});
	delete process.env.CHROMIUM_EXECUTABLE;
	assert.deepEqual((await budgetRun(t, {})).launches, [{}]);
	process.env.CHROMIUM_EXECUTABLE = '/x/chrome';
	assert.deepEqual((await budgetRun(t, {})).launches, [{ executablePath: '/x/chrome' }]);
});

test('the browser and the server close when a page fails', async (t) => {
	let origin;
	const closed = [];
	const chromium = {
		launch: async () => ({
			newContext: async () => {
				throw new Error('boom');
			},
			close: async () => closed.push('browser')
		})
	};
	const site = { files: new Set(), pages: [{ path: '/p', indexable: true }] };
	const listen = http.Server.prototype.close;
	t.mock.method(http.Server.prototype, 'close', function (done) {
		origin = 'closed';
		return listen.call(this, done);
	});
	await assert.rejects(runBrowserBudget(config(), site, folder(t), { chromium }), {
		message: 'boom'
	});
	assert.deepEqual(closed, ['browser']);
	assert.equal(origin, 'closed');
});
