// tools/bench/metrics-windows.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Windows Speed Measure
 * DESCRIPTION:
 * Opens the two metrics windows (typing, screen time) in Chromium on one year of
 * synthetic data and reports, per window, the median time to its first figure
 * and to its largest one, the longest uninterrupted task and the elements drawn.
 * Compares two source trees when asked, which is the only sound comparison: the
 * same browser, machine and data, the runs of both trees alternating.
 *
 * FEATURES & RATIONALE:
 * 1. Opening is what a reader waits for, and a year is what a faithful user
 *    has: 90 days hide what grows with the history.
 * 2. No budget in milliseconds: a hosted runner varies more than a redesign.
 *    test-metrics-windows-weight.cjs holds what does not vary, the bytes each
 *    window loads; this holds the time, `--against=<checkout>` failing when the
 *    present tree is slower by more than the noise.
 *
 * USAGE:
 *     node {tools}/bench/metrics-windows.cjs [--days=365] [--runs=7]
 *     node {tools}/bench/metrics-windows.cjs --against=/path/to/other/checkout
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');

const { cliOption: option } = require('../lib/cli-option.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const GENERATOR = repoPaths.abs('tools', 'dev', 'gen-demo-metrics.cjs');
const VIEWPORT = { width: 1440, height: 900 };
const SETTLE_MS = 500;
const TIMEOUT_MS = 20000;
// A slowdown below this share, or this many milliseconds, is the machine's noise.
const NOISE_SHARE = 0.1;
const NOISE_MS = 25;
const TYPES = {
	'.html': 'text/html',
	'.js': 'text/javascript',
	'.css': 'text/css',
	'.json': 'application/json',
	'.svg': 'image/svg+xml',
	'.woff2': 'font/woff2'
};
const WINDOWS = ['metrics_typing', 'metrics_apps'];

const median = (values) =>
	values.slice().sort((a, b) => a - b)[Math.floor((values.length - 1) / 2)];

/**
 * Serves one checkout's shared windows, and the generated data under /demo/.
 * @param {string} checkout
 * @param {string} data
 * @returns {Promise<{origin: string, close: function(): void}>}
 */
function serve(checkout, data) {
	const shared = path.dirname(path.join(checkout, repoPaths.rel('lab.ui')));
	const server = http.createServer((request, response) => {
		const name = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
		const root = name.startsWith('/demo/') ? data : shared;
		const file = path.join(root, name.replace(/^\/demo\//, '/'));
		if (!file.startsWith(root) || !fs.existsSync(file) || !fs.statSync(file).isFile()) {
			response.writeHead(404);
			response.end();
			return;
		}
		response.setHeader('Content-Type', TYPES[path.extname(file)] || 'application/octet-stream');
		fs.createReadStream(file).pipe(response);
	});
	return new Promise((resolve) =>
		server.listen(0, '127.0.0.1', () =>
			resolve({
				origin: `http://127.0.0.1:${server.address().port}`,
				close: () => server.close()
			})
		)
	);
}

/**
 * Opens one window once.
 * @returns {Promise<{first: number, largest: number, longest: number, elements: number}>}
 */
async function open(browser, origin, app) {
	const context = await browser.newContext({ viewport: VIEWPORT, locale: 'fr-FR' });
	const page = await context.newPage();
	const errors = [];
	page.on('pageerror', (error) => errors.push(error.message));
	await page.addInitScript(() => {
		window.__speed = { longest: 0, largest: 0, first: 0 };
		new PerformanceObserver((list) => {
			for (const entry of list.getEntries())
				window.__speed.longest = Math.max(window.__speed.longest, entry.duration);
		}).observe({ entryTypes: ['longtask'] });
		new PerformanceObserver((list) => {
			for (const entry of list.getEntries()) window.__speed.largest = entry.startTime;
		}).observe({ type: 'largest-contentful-paint', buffered: true });
		// The first figure of the content: a number no filter or date field holds.
		const look = () => {
			const content = document.querySelector('main') || document.body;
			const walker = content && document.createTreeWalker(content, NodeFilter.SHOW_TEXT);
			while (walker && walker.nextNode()) {
				const text = walker.currentNode.data;
				const parent = walker.currentNode.parentElement;
				if (
					/[1-9]/.test(text) &&
					parent.getClientRects().length &&
					!parent.closest(
						'form, nav, header:not(main header), button, select, label, script, style'
					)
				) {
					window.__speed.first = performance.now();
					return;
				}
			}
			requestAnimationFrame(look);
		};
		requestAnimationFrame(look);
	});
	await page.goto(`${origin}/ui/${app}/index.html?lang=fr#prefetch=/demo/${app}_prefetch.json`, {
		waitUntil: 'commit'
	});
	await page.waitForFunction(() => window.__speed?.first > 0, null, {
		polling: 'raf',
		timeout: TIMEOUT_MS
	});
	await page.waitForTimeout(SETTLE_MS);
	const result = await page.evaluate(() => ({
		...window.__speed,
		elements: document.querySelectorAll('*').length
	}));
	await context.close();
	if (errors.length) throw new Error(`${app} raised: ${errors.join('; ')}`);
	return result;
}

/**
 * Prints the medians, and counts the times the present tree is slower.
 * @param {Object<string, Object<string, object[]>>} samples - App, tree, runs.
 * @param {boolean} compared - Whether a reference tree was measured too.
 * @returns {number} The slower measures.
 */
function report(samples, compared) {
	let slower = 0;
	for (const [app, trees] of Object.entries(samples))
		for (const field of ['first', 'largest', 'longest', 'elements']) {
			const of = (tree) => Math.round(median(trees[tree].map((each) => each[field])));
			const unit = field === 'elements' ? '' : ' ms';
			const present = of('present');
			const reference = compared ? of('reference') : present;
			const allowed = unit ? Math.max(NOISE_MS, reference * NOISE_SHARE) : Infinity;
			const worse = present - reference > allowed;
			if (worse) slower++;
			const before = compared ? `${reference}${unit} -> ` : '';
			console.log(`${app} ${field}: ${before}${present}${unit}${worse ? '  SLOWER' : ''}`);
		}
	return slower;
}

/** Measures the present tree, and the reference one when asked. */
async function main() {
	const runs = Number(option('runs', '7'));
	const against = option('against', '');
	const data = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-metrics-speed-'));
	// One data set for both trees, whatever generator the other one has.
	execFileSync(process.execPath, [GENERATOR, `--days=${option('days', '365')}`, `--out=${data}`], {
		stdio: 'pipe'
	});
	const { chromium } = require('playwright');
	const trees = [{ name: 'present', root: ROOT }];
	if (against) trees.unshift({ name: 'reference', root: path.resolve(against) });
	const executablePath = process.env.CHROMIUM_EXECUTABLE;
	const browser = await chromium.launch(executablePath ? { executablePath } : {});
	const samples = {};
	try {
		for (const tree of trees) tree.server = await serve(tree.root, data);
		// The first opening warms the browser, and is thrown away.
		for (let run = -1; run < runs; run++)
			for (const app of WINDOWS)
				for (const tree of trees) {
					const sample = await open(browser, tree.server.origin, app);
					if (run >= 0) ((samples[app] ||= {})[tree.name] ||= []).push(sample);
				}
	} finally {
		await browser.close();
		for (const tree of trees) tree.server?.close();
		fs.rmSync(data, { recursive: true, force: true });
	}
	if (report(samples, Boolean(against))) process.exitCode = 1;
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
