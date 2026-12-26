// tools/test/mutation/tools/bench-ai/metrics-windows.test.js

/**
 * ==============================================================================
 * MODULE: Metrics Windows Speed Measure Tests
 * DESCRIPTION:
 * bench/metrics-windows.cjs with a fake browser and generator: its static
 * server on 127.0.0.1, the page probe, the alternating runs, the medians it
 * prints and when a slowdown fails it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createServer, request } from 'node:http';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';
import loader from '../lib/load.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { load, fakeProcess, until } = loader;
const SCRIPT = 'bench/metrics-windows.cjs';
const APPS = ['metrics_typing', 'metrics_apps'];
const SHARED = path.dirname(repoPaths.rel('lab.ui'));

/** One GET, its path sent as written. */
function get(origin, target) {
	return new Promise((resolve, reject) => {
		const { hostname, port } = new URL(origin);
		request({ hostname, port, path: target, agent: false }, (response) => {
			let body = '';
			response.on('data', (chunk) => (body += chunk));
			response.on('end', () =>
				resolve({ status: response.statusCode, type: response.headers['content-type'], body })
			);
		})
			.on('error', reject)
			.end();
	});
}

/** A browser whose pages record what they are asked and answer the figures. */
function fakeBrowser(seen, { figures, pageError, probe, broken }) {
	const counts = {};
	return {
		close: async () => seen.closed++,
		newContext: async (settings) => {
			seen.contexts.push(settings);
			let onError;
			let url;
			const page = {
				on: (name, handler) => name === 'pageerror' && (onError = handler),
				addInitScript: async (script) => seen.scripts.push(script),
				goto: async (target, how) => {
					url = new URL(target);
					seen.opened.push([target, how]);
					if (!seen.origins.includes(url.origin)) seen.origins.push(url.origin);
					if (probe && seen.opened.length === 1) await probe(url.origin);
					if (pageError) {
						onError(new Error('one'));
						onError(new Error('two'));
					}
					if (broken) throw new Error(broken);
				},
				waitForFunction: async (ready, arg, options) => seen.waits.push([ready, arg, options]),
				waitForTimeout: async (ms) => seen.waits.push(ms),
				evaluate: async (script) => {
					seen.evaluate = script;
					const app = url.pathname.split('/')[2];
					const key = `${url.origin} ${app}`;
					const run = (counts[key] = (counts[key] ?? -1) + 1);
					return figures(seen.origins.indexOf(url.origin), app, run - 1);
				}
			};
			return { newPage: async () => page, close: async () => seen.closedContexts++ };
		}
	};
}

/**
 * Runs the whole measure with a fake browser.
 * @param {object} t The test.
 * @param {{argv?: string[], env?: object, figures?: (tree: string, app: string, run: number) => object,
 *   pageError?: boolean, probe?: (origin: string) => Promise<void>, broken?: string}} [world]
 */
async function measure(t, world = {}) {
	const {
		argv = [],
		env = {},
		figures = () => ({ first: 10, longest: 5, elements: 3 }),
		pageError = false,
		probe,
		broken,
		servers = [],
		refuse = Infinity
	} = world;
	const seen = {
		opened: [],
		contexts: [],
		launches: [],
		generated: null,
		closed: 0,
		closedContexts: 0,
		scripts: [],
		waits: [],
		origins: [],
		data: null
	};
	const proc = fakeProcess({ argv: ['node', 'measure', ...argv], env, execPath: '/node' });
	const logs = [];
	const errors = [];
	const browser = fakeBrowser(seen, { figures, pageError, probe, broken });
	let created = 0;
	const stubs = {
		'node:http': {
			createServer: (handler) => {
				if (++created >= refuse) throw new Error('no server');
				const server = createServer(handler);
				server.on('listening', () => servers.push([server, server.address().address]));
				return server;
			}
		},
		'node:child_process': {
			execFileSync: (command, args, options) => {
				const out = args.at(-1).slice('--out='.length);
				seen.generated = [command, args, options];
				seen.data = out;
				fs.writeFileSync(path.join(out, 'a.json'), '{"demo":1}');
			}
		},
		playwright: {
			chromium: { launch: async (settings) => (seen.launches.push(settings), browser) }
		}
	};
	const originalArgv = process.argv;
	// cli-option reads the real command line.
	process.argv = ['node', 'measure', ...argv];
	t.after(() => (process.argv = originalArgv));
	load(SCRIPT, {
		stubs,
		process: proc,
		globals: { console: { log: (line) => logs.push(line), error: (error) => errors.push(error) } }
	});
	await until(() => errors.length > 0 || (seen.closed === 1 && !fs.existsSync(seen.data)));
	await new Promise((resolve) => setImmediate(resolve));
	process.argv = originalArgv;
	return { seen, proc, logs, errors };
}

test('seven measured openings by default, after one that warms up', async (t) => {
	const { seen, proc, logs, errors } = await measure(t, {
		// The warm-up figures are absurd: none may reach the medians.
		figures: (tree, app, run) =>
			run < 0
				? { first: 0, longest: 0, elements: 0 }
				: { first: [50, 10, 70, 20.4, 60, 30, 40][run], longest: run, elements: 100 + run }
	});
	assert.deepEqual(errors, []);
	assert.equal(seen.opened.length, 16);
	assert.deepEqual(logs, [
		'metrics_typing first: 40 ms',
		'metrics_typing longest: 3 ms',
		'metrics_typing elements: 103',
		'metrics_apps first: 40 ms',
		'metrics_apps longest: 3 ms',
		'metrics_apps elements: 103'
	]);
	assert.equal(proc.exitCode, undefined);
	const [command, args, options] = seen.generated;
	assert.equal(command, '/node');
	assert.deepEqual(args, [
		repoPaths.abs('tools', 'dev', 'site/gen-demo-metrics.cjs'),
		'--days=365',
		`--out=${seen.data}`
	]);
	assert.deepEqual(options, { stdio: 'pipe' });
	assert.equal(path.dirname(seen.data), os.tmpdir());
	assert.ok(path.basename(seen.data).startsWith('ergopti-metrics-speed-'));
	assert.equal(fs.existsSync(seen.data), false);
	assert.deepEqual(seen.launches, [{}]);
	assert.deepEqual(seen.contexts[0], { viewport: { width: 1440, height: 900 }, locale: 'fr-FR' });
	assert.equal(seen.closedContexts, 16);
	const origin = seen.origins[0];
	assert.match(origin, /^http:\/\/127\.0\.0\.1:\d+$/);
	assert.deepEqual(
		seen.opened.slice(0, 2),
		APPS.map((app) => [
			`${origin}/ui/${app}/index.html?lang=fr#prefetch=/demo/${app}_prefetch.json`,
			{ waitUntil: 'commit' }
		])
	);
	assert.deepEqual(seen.waits[0].slice(1), [null, { polling: 'raf', timeout: 20000 }]);
	assert.equal(seen.waits[1], 500);
	await assert.rejects(get(origin, '/demo/a.json'), 'the server is closed');
});

test('the options and the browser path are read', async (t) => {
	const { seen, logs } = await measure(t, {
		argv: ['--days=9', '--runs=2'],
		env: { CHROMIUM_EXECUTABLE: '/c' }
	});
	assert.equal(seen.generated[1][1], '--days=9');
	assert.equal(seen.opened.length, 6);
	assert.deepEqual(seen.launches, [{ executablePath: '/c' }]);
	assert.equal(logs.length, 6);
});

test('against another tree the runs alternate and a real slowdown fails', async (t) => {
	const other = fs.mkdtempSync(path.join(os.tmpdir(), 'metrics-other-'));
	t.after(() => fs.rmSync(other, { recursive: true, force: true }));
	// Trees in the order measured: the reference first.
	const table = {
		metrics_typing: [
			{ first: 100, longest: 400, elements: 10 },
			{ first: 125, longest: 441, elements: 99999 }
		],
		metrics_apps: [
			{ first: 100.4, longest: 400, elements: 10 },
			{ first: 126, longest: 440, elements: 10 }
		]
	};
	const { seen, proc, logs } = await measure(t, {
		argv: ['--runs=1', `--against=${other}`],
		figures: (tree, app) => table[app][tree]
	});
	assert.equal(seen.origins.length, 2);
	assert.deepEqual(
		seen.opened
			.slice(0, 4)
			.map(([url]) => [seen.origins.indexOf(new URL(url).origin), url.split('/')[4]]),
		[
			[0, 'metrics_typing'],
			[1, 'metrics_typing'],
			[0, 'metrics_apps'],
			[1, 'metrics_apps']
		]
	);
	// 25 ms or a tenth of the reference is noise; more is slower.
	assert.deepEqual(logs, [
		'metrics_typing first: 100 ms -> 125 ms',
		'metrics_typing longest: 400 ms -> 441 ms  SLOWER',
		'metrics_typing elements: 10 -> 99999',
		'metrics_apps first: 100 ms -> 126 ms  SLOWER',
		'metrics_apps longest: 400 ms -> 440 ms',
		'metrics_apps elements: 10 -> 10'
	]);
	assert.equal(proc.exitCode, 1);
});

test('the server gives the shared windows and the generated data, nothing else', async (t) => {
	const tree = fs.mkdtempSync(path.join(os.tmpdir(), 'metrics-tree-'));
	t.after(() => fs.rmSync(tree, { recursive: true, force: true }));
	const shared = path.join(tree, SHARED);
	fs.mkdirSync(path.join(shared, 'ui', 'sub dir'), { recursive: true });
	const files = {
		html: 'text/html',
		js: 'text/javascript',
		css: 'text/css',
		json: 'application/json',
		svg: 'image/svg+xml',
		woff2: 'font/woff2',
		bin: 'application/octet-stream'
	};
	for (const extension of Object.keys(files))
		fs.writeFileSync(path.join(shared, 'ui', `f.${extension}`), extension);
	fs.writeFileSync(path.join(shared, 'ui', 'sub dir', 'é.js'), 'spaced');
	fs.writeFileSync(path.join(tree, 'secret'), 'no');
	// « demo » further down a path is an ordinary folder.
	fs.mkdirSync(path.join(shared, 'ui', 'demo'));
	fs.writeFileSync(path.join(shared, 'ui', 'demo', 'd.js'), 'inner');
	const answers = {};
	const servers = [];
	const { errors } = await measure(t, {
		argv: ['--runs=0', `--against=${tree}`],
		servers,
		probe: async (origin) => {
			for (const extension of Object.keys(files))
				answers[extension] = await get(origin, `/ui/f.${extension}?x=1`);
			answers.spaced = await get(origin, '/ui/sub%20dir/%C3%A9.js');
			answers.inner = await get(origin, '/ui/demo/d.js');
			answers.demo = await get(origin, '/demo/a.json');
			answers.missing = await get(origin, '/ui/none.js');
			answers.folder = await get(origin, '/ui');
			answers.outside = await get(origin, `/${'..%2f'.repeat(SHARED.split('/').length)}secret`);
			answers.demoOutside = await get(origin, '/demo/..%2f..%2fetc%2fhostname');
		}
	});
	assert.deepEqual(errors, []);
	for (const [extension, type] of Object.entries(files))
		assert.deepEqual(answers[extension], { status: 200, type, body: extension }, extension);
	assert.equal(answers.spaced.body, 'spaced');
	assert.equal(answers.inner.body, 'inner');
	assert.deepEqual(
		servers.map(([, address]) => address),
		['127.0.0.1', '127.0.0.1']
	);
	assert.deepEqual(answers.demo, { status: 200, type: 'application/json', body: '{"demo":1}' });
	for (const name of ['missing', 'folder', 'outside', 'demoOutside'])
		assert.deepEqual(answers[name], { status: 404, type: undefined, body: '' }, name);
});

test('a page that raised fails the measure, after closing everything', async (t) => {
	const { seen, proc, errors, logs } = await measure(t, { pageError: true });
	assert.equal(errors[0].message, 'metrics_typing raised: one; two');
	assert.equal(proc.exitCode, 1);
	assert.equal(seen.closed, 1);
	assert.equal(fs.existsSync(seen.data), false);
	assert.deepEqual(logs, []);
});

/** A text node of the fake page. */
const node = (text, { visible = true, chrome = false } = {}) => ({
	data: text,
	parentElement: {
		getClientRects: () => (visible ? [1] : []),
		closest: (selector) => {
			assert.equal(
				selector,
				'form, nav, header:not(main header), button, select, label, script, style'
			);
			return chrome ? {} : null;
		}
	}
});

/** The page the probe runs in: its frames, text nodes and performance observer. */
function fakeDocument() {
	const page = { frames: [], nodes: [], content: null, walked: [] };
	const window = {};
	const context = vm.createContext({
		window,
		// The probes are evaluated from their source text: under mutation testing
		// that text calls the instrumentation's helpers, which this gives them.
		stryMutAct_9fa48: (...ids) => ids.includes(process.env.__STRYKER_ACTIVE_MUTANT__),
		stryCov_9fa48: () => true,
		NodeFilter: { SHOW_TEXT: 4 },
		performance: { now: () => 77 },
		PerformanceObserver: class {
			constructor(callback) {
				page.observer = callback;
			}
			observe(options) {
				page.observed = options;
			}
		},
		requestAnimationFrame: (callback) => page.frames.push(callback),
		document: {
			querySelector: (selector) => (assert.equal(selector, 'main'), page.content),
			get body() {
				return this.fallback;
			},
			fallback: null,
			createTreeWalker: (root, what) => {
				assert.equal(what, 4);
				page.walked.push(root);
				let at = -1;
				return {
					nextNode: () => ++at < page.nodes.length,
					get currentNode() {
						return page.nodes[at];
					}
				};
			},
			querySelectorAll: (selector) => (assert.equal(selector, '*'), [1, 2, 3])
		}
	});
	return { page, window, context };
}

test('the probe in the page times the first figure and the longest task', async (t) => {
	const { seen } = await measure(t, { argv: ['--runs=0'] });
	const [ready] = seen.waits[0];
	const { page, window, context } = fakeDocument();
	vm.runInContext(`(${seen.scripts[0]})()`, context);
	assert.deepEqual({ ...window.__speed }, { longest: 0, first: 0 });
	assert.deepEqual([...page.observed.entryTypes], ['longtask']);
	page.observer({ getEntries: () => [{ duration: 12 }, { duration: 80 }, { duration: 40 }] });
	assert.equal(window.__speed.longest, 80);
	const frame = () => page.frames.shift()();
	frame();
	assert.equal(window.__speed.first, 0, 'no content yet');
	assert.equal(page.frames.length, 1);
	context.document.fallback = {};
	page.nodes = [
		node('0 %'),
		node('abc'),
		node('12', { visible: false }),
		node('13', { chrome: true })
	];
	frame();
	assert.equal(window.__speed.first, 0);
	assert.equal(page.frames.length, 1);
	page.content = {};
	page.nodes = [...page.nodes, node('a 5')];
	frame();
	assert.equal(page.walked.at(-1), page.content, 'the main region is read before the body');
	assert.equal(window.__speed.first, 77);
	assert.equal(page.frames.length, 0, 'the search ends');
	const probe = (script) => vm.runInContext(`(${script})()`, context);
	assert.equal(probe(ready), true);
	assert.deepEqual({ ...probe(seen.evaluate) }, { longest: 80, first: 77, elements: 3 });
	window.__speed.first = 0;
	assert.equal(probe(ready), false);
	delete window.__speed;
	assert.equal(probe(ready), false);
});

test('a tree that cannot be served is reported, the first one still closed', async (t) => {
	const other = fs.mkdtempSync(path.join(os.tmpdir(), 'metrics-second-'));
	t.after(() => fs.rmSync(other, { recursive: true, force: true }));
	const servers = [];
	const { errors, seen } = await measure(t, { argv: [`--against=${other}`], servers, refuse: 2 });
	assert.equal(errors[0].message, 'no server');
	assert.equal(seen.closed, 1);
	assert.equal(servers[0][0].listening, false);
});

test('the medians hold the measured openings and nothing else', async (t) => {
	let opened = 0;
	// Two warm-up openings, then two runs of the two windows.
	const firsts = [999, 999, 10, 10, 30, 30];
	const { logs } = await measure(t, {
		argv: ['--runs=2'],
		figures: () => ({ first: firsts[opened++], longest: 5, elements: 3 })
	});
	assert.deepEqual(
		logs.filter((line) => line.includes('first')),
		['metrics_typing first: 10 ms', 'metrics_apps first: 10 ms']
	);
});
