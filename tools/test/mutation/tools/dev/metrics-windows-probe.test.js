// tools/test/mutation/tools/dev/metrics-windows-probe.test.js

/**
 * ==============================================================================
 * MODULE: Metrics Windows Page Probe Tests
 * DESCRIPTION:
 * The functions bench/metrics-windows.cjs hands to the browser, called as the
 * page would call them: which text counts as the first figure, the longest task
 * kept and the elements counted.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load, fakeProcess, until } = loader;
const CHROME = 'form, nav, header:not(main header), button, select, label, script, style';

/** A page holding some text nodes, and the globals its probe reads. */
function fakePage() {
	const page = { frames: [], nodes: [], content: null, fallback: null, walked: [] };
	page.globals = {
		window: {},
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
			querySelector: (selector) => (selector === 'main' ? page.content : null),
			get body() {
				return page.fallback;
			},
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
			querySelectorAll: (selector) => (selector === '*' ? [1, 2, 3] : [])
		}
	};
	return page;
}

/** A text node, inside the content unless told otherwise. */
const node = (text, { visible = true, chrome = false } = {}) => ({
	data: text,
	parentElement: {
		getClientRects: () => (visible ? [1] : []),
		closest: (selector) => (chrome && selector === CHROME ? {} : null)
	}
});

/** Runs one measure whose fake browser records the functions it is given. */
async function measure(t, page) {
	const seen = { closed: 0, errors: [] };
	const browserPage = {
		on: () => {},
		addInitScript: async (script) => (seen.probe = script),
		goto: async () => {},
		waitForFunction: async (ready) => (seen.ready = ready),
		waitForTimeout: async () => {},
		evaluate: async (script) => {
			seen.read = script;
			return { first: 10, longest: 5, elements: 3 };
		}
	};
	const context = { newPage: async () => browserPage, close: async () => {} };
	const browser = { newContext: async () => context, close: async () => seen.closed++ };
	const stubs = {
		'node:child_process': { execFileSync: () => {} },
		playwright: { chromium: { launch: async () => browser } }
	};
	const originalArgv = process.argv;
	// cli-option reads the real command line.
	process.argv = ['node', 'measure', '--runs=0'];
	t.after(() => (process.argv = originalArgv));
	load('bench/metrics-windows.cjs', {
		stubs,
		process: fakeProcess({ argv: process.argv, env: {} }),
		globals: {
			...page.globals,
			console: { log: () => {}, error: (error) => seen.errors.push(error) }
		}
	});
	await until(() => seen.errors.length > 0 || seen.closed === 1);
	await new Promise((resolve) => setImmediate(resolve));
	return seen;
}

test('the longest task of the page is the one kept', async (t) => {
	const page = fakePage();
	const seen = await measure(t, page);
	seen.probe();
	const { window } = page.globals;
	assert.deepEqual(window.__speed, { longest: 0, first: 0 });
	assert.deepEqual(page.observed, { entryTypes: ['longtask'] });
	page.observer({ getEntries: () => [{ duration: 12 }, { duration: 80 }, { duration: 40 }] });
	assert.equal(window.__speed.longest, 80);
});

test('the first figure is a visible number of the content, outside its controls', async (t) => {
	const page = fakePage();
	const seen = await measure(t, page);
	seen.probe();
	const { window } = page.globals;
	const look = () => page.frames.shift()();
	// Before the document has a body there is nothing to read, and it looks again.
	look();
	assert.equal(window.__speed.first, 0);
	assert.equal(page.frames.length, 1);
	page.fallback = {};
	page.nodes = [
		node('0 %'),
		node('abc'),
		node('12', { visible: false }),
		node('13', { chrome: true })
	];
	look();
	assert.equal(window.__speed.first, 0, 'none of these is a figure the reader sees');
	assert.equal(page.frames.length, 1);
	page.content = {};
	page.nodes = [...page.nodes, node('a 5')];
	look();
	assert.equal(page.walked.at(-1), page.content, 'the main region is read before the body');
	assert.equal(window.__speed.first, 77);
	assert.equal(page.frames.length, 0, 'the search ends at the first figure');
});

test('the page is ready once a figure showed, and its elements are counted', async (t) => {
	const page = fakePage();
	const seen = await measure(t, page);
	const { window } = page.globals;
	assert.equal(seen.ready(), false, 'no probe yet');
	seen.probe();
	assert.equal(seen.ready(), false, 'no figure yet');
	window.__speed.first = 0.5;
	assert.equal(seen.ready(), true);
	assert.deepEqual(seen.read(), { longest: 0, first: 0.5, elements: 3 });
});
