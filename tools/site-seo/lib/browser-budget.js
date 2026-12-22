// tools/site-seo/lib/browser-budget.js

/**
 * ==============================================================================
 * MODULE: Browser Performance Budget
 * DESCRIPTION:
 * Loads each indexable page of a build in headless Chromium, served the way
 * GitHub Pages serves it (gzip for text, the same URL mapping), under a fixed
 * network and CPU profile, with every third-party request refused (offline
 * and deterministic). It measures what Lighthouse scores, FCP, LCP, CLS and
 * Total Blocking Time, plus requests and transferred bytes, and fails a page
 * that exceeds the gate limits of seo.config.json.
 *
 * FEATURES & RATIONALE:
 * 1. Metrics come from the browser's own PerformanceObserver entries (paint,
 *    largest-contentful-paint, layout-shift, longtask), the sources Lighthouse
 *    and the Web Vitals library read.
 * 2. TBT is the sum of every long task's time beyond 50 ms after FCP, measured
 *    until the page has been quiet for the settle window.
 * 3. The targets (`*_target`) are reported but never fail; the limits
 *    (`*_max`) do.
 * ==============================================================================
 */

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { gzipSync } from 'node:zlib';
import { fileForPath } from './site-pages.js';

const TYPES = {
	'.html': 'text/html; charset=utf-8',
	'.js': 'text/javascript; charset=utf-8',
	'.mjs': 'text/javascript; charset=utf-8',
	'.css': 'text/css; charset=utf-8',
	'.json': 'application/json',
	'.svg': 'image/svg+xml',
	'.png': 'image/png',
	'.jpg': 'image/jpeg',
	'.jpeg': 'image/jpeg',
	'.webp': 'image/webp',
	'.avif': 'image/avif',
	'.woff2': 'font/woff2',
	'.ico': 'image/x-icon',
	'.txt': 'text/plain; charset=utf-8',
	'.xml': 'application/xml',
	'.wasm': 'application/wasm'
};
const COMPRESSIBLE = /^(text\/|application\/(json|xml)|image\/svg)/;

/**
 * Serves a build output like GitHub Pages: gzip for text, `a` → `a.html`,
 * `a/` → `a/index.html`, the 404 page for anything else.
 * @param {string} root The output folder.
 * @param {Set<string>} files The output's relative file paths.
 * @param {string} base The build's base path.
 * @returns {Promise<{origin: string, close: () => Promise<void>}>} The server.
 */
export function serveBuild(root, files, base) {
	const server = http.createServer((request, response) => {
		let sitePath = decodeURIComponent(new URL(request.url, 'http://localhost').pathname);
		if (base && (sitePath === base || sitePath.startsWith(`${base}/`)))
			sitePath = sitePath.slice(base.length) || '/';
		const file = fileForPath(files, sitePath);
		const chosen = file ?? (files.has('404.html') ? '404.html' : null);
		if (chosen === null) {
			response.writeHead(404).end();
			return;
		}
		const type = TYPES[path.extname(chosen).toLowerCase()] ?? 'application/octet-stream';
		let body = fs.readFileSync(path.join(root, chosen));
		const headers = { 'content-type': type, 'cache-control': 'max-age=600' };
		if (COMPRESSIBLE.test(type) && /gzip/.test(request.headers['accept-encoding'] ?? '')) {
			body = gzipSync(body);
			headers['content-encoding'] = 'gzip';
		}
		headers['content-length'] = String(body.length);
		response.writeHead(file === null ? 404 : 200, headers).end(body);
	});
	return new Promise((resolve) => {
		server.listen(0, '127.0.0.1', () => {
			const { port } = server.address();
			resolve({
				origin: `http://127.0.0.1:${port}`,
				close: () => new Promise((done) => server.close(() => done()))
			});
		});
	});
}

// Runs in the page before any of its scripts: records every entry the metrics need.
function installObservers() {
	const store = { lcp: 0, cls: 0, shifts: [], longTasks: [] };
	window.__siteSeoBudget = store;
	new PerformanceObserver((list) => {
		for (const entry of list.getEntries()) store.lcp = entry.startTime;
	}).observe({ type: 'largest-contentful-paint', buffered: true });
	new PerformanceObserver((list) => {
		for (const entry of list.getEntries())
			if (!entry.hadRecentInput) {
				store.cls += entry.value;
				store.shifts.push(entry.value);
			}
	}).observe({ type: 'layout-shift', buffered: true });
	new PerformanceObserver((list) => {
		for (const entry of list.getEntries())
			store.longTasks.push({ start: entry.startTime, duration: entry.duration });
	}).observe({ type: 'longtask', buffered: true });
}

/**
 * Measures one page.
 * @param {import('playwright').Browser} browser A launched Chromium.
 * @param {string} url The page URL on the local server.
 * @param {Readonly<object>} profile The network and CPU profile.
 * @param {string} localOrigin The local server origin.
 * @returns {Promise<{fcp: number, lcp: number, cls: number, tbt: number, requests: number,
 *   bytes: number, blocked: string[]}>} The metrics, times in milliseconds.
 */
export async function measurePage(browser, url, profile, localOrigin) {
	const context = await browser.newContext({ viewport: { width: 1350, height: 940 } });
	const page = await context.newPage();
	const blocked = [];
	await page.route('**/*', (route) => {
		const target = route.request().url();
		if (target.startsWith(localOrigin) || target.startsWith('data:') || target.startsWith('blob:'))
			return route.continue();
		blocked.push(target);
		return route.abort('blockedbyclient');
	});
	const cdp = await context.newCDPSession(page);
	await cdp.send('Network.enable');
	await cdp.send('Network.emulateNetworkConditions', {
		offline: false,
		latency: profile.latency_ms,
		downloadThroughput: (profile.download_kbps * 1024) / 8,
		uploadThroughput: (profile.upload_kbps * 1024) / 8
	});
	await cdp.send('Emulation.setCPUThrottlingRate', { rate: profile.cpu_slowdown });
	let requests = 0;
	let bytes = 0;
	cdp.on('Network.loadingFinished', (event) => {
		requests += 1;
		bytes += event.encodedDataLength;
	});
	await page.addInitScript(installObservers);
	await page.goto(url, { waitUntil: 'load' });
	// Settle: wait until no long task has started for the window, at most 5 s.
	const deadline = Date.now() + 5000;
	for (;;) {
		const quietSince = await page.evaluate(() => {
			const tasks = window.__siteSeoBudget.longTasks;
			const last = tasks.length ? tasks[tasks.length - 1] : null;
			return performance.now() - (last ? last.start + last.duration : 0);
		});
		if (quietSince >= profile.settle_ms || Date.now() > deadline) break;
		await page.waitForTimeout(100);
	}
	const metrics = await page.evaluate(() => {
		const paint = performance.getEntriesByName('first-contentful-paint')[0];
		const fcp = paint ? paint.startTime : 0;
		const store = window.__siteSeoBudget;
		const tbt = store.longTasks
			.filter((task) => task.start + task.duration > fcp)
			.reduce((sum, task) => sum + Math.max(0, task.duration - 50), 0);
		return { fcp, lcp: store.lcp, cls: store.cls, tbt };
	});
	await context.close();
	return { ...metrics, requests, bytes, blocked };
}

/**
 * Measures every indexable page and compares it with the budget.
 * @param {Readonly<object>} config The validated configuration.
 * @param {{files: Set<string>, pages: Array<object>}} site The output read by readSite.
 * @param {string} root The output folder.
 * @param {{base?: string, chromium?: object, log?: (message: string) => void}} [options]
 *   The base path, the Playwright chromium launcher, a logger.
 * @returns {Promise<{findings: Array<{page: string, rule: string, message: string}>,
 *   notes: Array<{page: string, rule: string, message: string}>, results: Array<object>}>}
 *   Findings fail; notes are missed targets.
 */
export async function runBrowserBudget(
	config,
	site,
	root,
	{ base = '', chromium, log = () => {} } = {}
) {
	const budget = config.gate.browser;
	const launcher = chromium ?? (await import('playwright')).chromium;
	const server = await serveBuild(root, site.files, base);
	// CHROMIUM_EXECUTABLE is the repository's override for a host whose
	// browser is not the one the pinned Playwright downloads.
	const browser = await launcher.launch(
		process.env.CHROMIUM_EXECUTABLE ? { executablePath: process.env.CHROMIUM_EXECUTABLE } : {}
	);
	const findings = [];
	const notes = [];
	const results = [];
	try {
		for (const page of site.pages.filter((entry) => entry.indexable)) {
			const result = await measurePage(
				browser,
				`${server.origin}${base}${page.path}`,
				budget.profile,
				server.origin
			);
			results.push({ page: page.path, ...result });
			log(
				`  ${page.path}: FCP ${result.fcp.toFixed(0)} ms, LCP ${result.lcp.toFixed(0)} ms, CLS ${result.cls.toFixed(3)}, TBT ${result.tbt.toFixed(0)} ms, ${result.requests} requests, ${result.bytes} bytes`
			);
			const check = (rule, value, max, target, unit, digits = 0) => {
				const shown = `${value.toFixed(digits)}${unit}`;
				// Compared at the precision reported (Lighthouse shows CLS to 3
				// decimals), so a 0.0001 shift reads and counts as CLS 0.
				const rounded = Number(value.toFixed(digits));
				if (rounded > max)
					findings.push({ page: page.path, rule, message: `${shown}, limit ${max}${unit}` });
				else if (target !== undefined && rounded > target)
					notes.push({ page: page.path, rule, message: `${shown}, target ${target}${unit}` });
			};
			check('fcp', result.fcp, budget.fcp_max_ms, budget.fcp_target_ms, ' ms');
			check('lcp', result.lcp, budget.lcp_max_ms, budget.lcp_target_ms, ' ms');
			check('cls', result.cls, budget.cls_max, undefined, '', 3);
			check('tbt', result.tbt, budget.tbt_max_ms, undefined, ' ms');
			check('requests', result.requests, config.gate.budget.max_requests, undefined, '');
			check('weight', result.bytes, config.gate.budget.max_weight_bytes, undefined, ' bytes');
			if (result.blocked.length > config.gate.budget.max_third_party_requests)
				findings.push({
					page: page.path,
					rule: 'third-party',
					message: `${result.blocked.length} third-party requests (${[...new Set(result.blocked)].join(', ')}), budget ${config.gate.budget.max_third_party_requests}`
				});
		}
	} finally {
		await browser.close();
		await server.close();
	}
	return { findings, notes, results };
}
