// tools/test/browser/site-artifact-smoke.playwright.cjs

/** Exercise received Svelte output in real browsers without rebuilding or replacing local resources. */
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const http = require('node:http');
const artifact = require('../../ci/site-artifact.cjs');
const { SITE_ROUTES } = artifact;

// Site structure (apps/site/src/web/lib/js/siteNavigation.js): the Disposition Ergopti pages
// carry the reference keyboard; their « Essayer » link opens Ergopti Studio's
// « Essayer » tab on Ergopti, whose frame carries the emulator (maintainer,
// 2026-11-21); each product's installation page carries its downloads.
// The section's overview is a new page, with neither: its former sub-pages keep both.
const LAYOUT_SECTION = '/ergopti';
const NAVIGATION_FROM = '/ergopti/presentation';
const EMULATION_ROUTE = '/lab/essayer';
const EMULATION_TARGET = EMULATION_ROUTE + '?layout=ergopti';
const EMULATION_FRAME = 'main iframe.studio-frame';
const NAVIGATION_LINK = 'nav.subnav a[href$="lab/essayer?layout=ergopti"]';
const LAYOUT_DOWNLOADS_ROUTE = '/ergopti/installation';
const PLUS_DOWNLOADS_ROUTE = '/ergoptia/installation';

/** Whether a site route is a former page of the Disposition Ergopti section. */
function isLayoutRoute(route) {
	return route.startsWith(LAYOUT_SECTION + '/');
}

const FIXTURE_TAG = 'v0.0.0-smoke-fixture';
const FIXTURE_ASSETS = Object.freeze([
	'Ergopti_windows.exe',
	'Ergopti_macOS.zip',
	'Ergoptia.exe',
	'Ergoptia.app.zip',
	'Ergoptia-x86_64.AppImage'
]);
function fixtureDownload(name) {
	assert.ok(FIXTURE_ASSETS.includes(name), 'Unknown fixture download');
	return 'https://github.com/adrienm7/ergopti/releases/download/' + FIXTURE_TAG + '/' + name;
}

const MIME = Object.freeze({
	'.html': 'text/html; charset=utf-8',
	'.js': 'text/javascript; charset=utf-8',
	'.css': 'text/css; charset=utf-8',
	'.json': 'application/json; charset=utf-8',
	// The layout registry's macOS files, which the Studio editor reads (GitHub
	// Pages has no type for them either).
	'.keylayout': 'application/octet-stream',
	'.toml': 'text/plain; charset=utf-8',
	'.txt': 'text/plain; charset=utf-8',
	'.svg': 'image/svg+xml',
	'.png': 'image/png',
	'.jpg': 'image/jpeg',
	'.jpeg': 'image/jpeg',
	'.gif': 'image/gif',
	'.webp': 'image/webp',
	'.avif': 'image/avif',
	'.ico': 'image/x-icon',
	'.woff': 'font/woff',
	'.woff2': 'font/woff2',
	'.ttf': 'font/ttf',
	'.otf': 'font/otf',
	'.wasm': 'application/wasm',
	'.pdf': 'application/pdf',
	'.mp4': 'video/mp4',
	// The film's captions; GitHub Pages serves them as text/vtt too.
	'.vtt': 'text/vtt; charset=utf-8',
	// The search index; GitHub Pages has no type for its files either.
	'.pagefind': 'application/octet-stream',
	'.pf_meta': 'application/octet-stream',
	'.pf_index': 'application/octet-stream',
	'.pf_fragment': 'application/octet-stream'
});

/** Decode the raw request path before URL normalization can hide traversal. */
function requestPath(raw, basePath) {
	assert.ok(basePath === '' || basePath === '/dev', 'Unknown artifact mount');
	assert.equal(typeof raw, 'string');
	const encoded = raw.split('?')[0];
	assert.ok(encoded.startsWith('/') && !encoded.startsWith('//'), 'Invalid local request');
	assert.ok(!/[\\#\x00-\x20\x7f]/.test(encoded), 'Invalid request characters');
	assert.ok(!/%(?:2f|5c)/i.test(encoded), 'Encoded path separator refused');
	const decoded = decodeURIComponent(encoded);
	assert.ok(!/[\\\x00-\x1f\x7f]/.test(decoded), 'Invalid decoded path');
	assert.ok(!decoded.split('/').some((part) => part === '.' || part === '..'), 'Traversal refused');
	assert.ok(!decoded.includes('//'), 'Ambiguous path refused');
	assert.ok(
		basePath === '' || decoded === basePath || decoded.startsWith(basePath + '/'),
		'Request outside artifact mount'
	);
	return decoded.slice(basePath.length) || '/';
}

/** Select one real regular file; directory/file aliases and symlinks cannot supply a fallback. */
function resolveRequest(site, basePath, raw, files = fs) {
	const root = path.resolve(site);
	const rootStat = files.lstatSync(root);
	assert.ok(rootStat.isDirectory() && !rootStat.isSymbolicLink(), 'Artifact root must be ordinary');
	const relative = requestPath(raw, basePath).slice(1);
	const candidates =
		relative === ''
			? ['index.html']
			: relative.endsWith('/')
				? [relative + 'index.html']
				: path.posix.extname(relative)
					? [relative]
					: [relative + '.html', relative + '/index.html', relative];
	const found = [];
	for (const candidate of candidates) {
		let current = root;
		const segments = candidate.split('/');
		let stat;
		for (let index = 0; index < segments.length; index += 1) {
			current = path.join(current, segments[index]);
			try {
				stat = files.lstatSync(current);
			} catch (error) {
				if (error.code !== 'ENOENT' && error.code !== 'ENOTDIR') throw error;
				stat = null;
				break;
			}
			assert.ok(!stat.isSymbolicLink(), 'Artifact symlink refused');
			if (index < segments.length - 1)
				assert.ok(stat.isDirectory(), 'Artifact path parent must be a directory');
		}
		if (stat?.isFile()) found.push(current);
	}
	assert.equal(found.length, 1, 'Missing or ambiguous artifact resource');
	const mime = MIME[path.extname(found[0]).toLowerCase()];
	assert.ok(mime, 'Undeclared static MIME type');
	return { file: found[0], mime };
}

/** These exact external API responses are inert smoke fixtures, never live release qualification. */
function githubFixture(url) {
	const repo = 'https://api.github.com/repos/adrienm7/ergopti';
	const release = {
		tag_name: FIXTURE_TAG,
		prerelease: true,
		draft: false,
		published_at: '2026-10-01T00:00:00Z',
		assets: FIXTURE_ASSETS.map((name) => ({ name, browser_download_url: fixtureDownload(name) }))
	};
	if (url === repo) return { stargazers_count: 123 };
	if (url === repo + '/releases/latest') return { ...release, prerelease: false };
	if (url === repo + '/releases?per_page=100&page=1') return [release];
	if (url === repo + '/releases?per_page=20')
		return [{ ...release, tag_name: 'v0.0.0-smoke-stable', prerelease: false }, release];
	return null;
}

/** Exact app.html resources are inert fixtures; fonts and analytics remain unqualified. */
function authoredExternalFixture(url) {
	if (
		url === 'https://fonts.googleapis.com/css2?family=Noto+Sans:wght@100..900&display=swap' ||
		url === 'https://fonts.googleapis.com/css2?family=Noto+Sans+Symbols:wght@100..900&display=swap'
	)
		return {
			contentType: 'text/css',
			body: '/* Inert smoke fixture; live fonts are unqualified. */'
		};
	if (url === 'https://www.googletagmanager.com/gtag/js?id=G-KG5MR2RZSH')
		return {
			contentType: 'text/javascript',
			body: '/* Inert smoke fixture; live analytics are unqualified. */'
		};
	return null;
}

/** Genuine client navigation must preserve the document and use this artifact's target prefix. */
async function exerciseNavigation(page, origin, basePath) {
	const target = origin + basePath + EMULATION_TARGET;
	const link = page.locator(NAVIGATION_LINK).first();
	await link.waitFor({ state: 'visible' });
	assert.equal(new URL(await link.getAttribute('href'), page.url()).href, target);
	// A marker on the window proves the document survived: Chromium derives
	// performance.timeOrigin from the wall clock on each read, so a clock
	// adjustment moved it by 1 ms on a hosted runner without any reload.
	const documentMarker = await page.evaluate(() => {
		window.__ergoptiSmokeDocument = crypto.randomUUID();
		return window.__ergoptiSmokeDocument;
	});
	await Promise.all([page.waitForURL(target), link.click()]);
	assert.equal(page.url(), target, 'Client navigation stays in its declared target');
	assert.equal(
		await page.evaluate(() => window.__ergoptiSmokeDocument),
		documentMarker,
		'Navigation must retain the hydrated document'
	);
	await exerciseEmulationReadiness(page);
}

/** Observe the framed emulator's declared completion before retiring its document. */
async function exerciseEmulationReadiness(page) {
	const frame = page.frameLocator(EMULATION_FRAME);
	const input = frame.locator('#input-text');
	await input.waitFor({ state: 'visible' });
	await frame
		.locator('#input-text[data-emulation-state="ready"]:not(:disabled)[aria-busy="false"]')
		.waitFor({ state: 'visible' });
	assert.equal(await input.getAttribute('data-emulation-state'), 'ready');
	assert.equal(await input.getAttribute('aria-busy'), 'false');
	assert.equal(await input.isEnabled(), true, 'Emulation remains disabled until its data is ready');
}

/** Inspect live rendered release URLs; only local authored downloads receive real HTTP HEAD. */
async function exerciseDownloads(page, origin, basePath, route) {
	const names =
		route === LAYOUT_DOWNLOADS_ROUTE
			? FIXTURE_ASSETS.slice(0, 2)
			: route === PLUS_DOWNLOADS_ROUTE
				? FIXTURE_ASSETS.slice(2)
				: [];
	for (const name of names) {
		const expected = fixtureDownload(name);
		const link = page.locator('a[download][href="' + expected + '"]').first();
		await link.waitFor({ state: 'attached' });
		assert.equal(await link.getAttribute('href'), expected, 'Rendered fixture asset URL');
	}
	if (route === LAYOUT_DOWNLOADS_ROUTE) {
		for (const name of ['printable_layout_v2.2.pdf', 'printable_layout_v2.2_full.pdf']) {
			// The page renders the asset path relative to its own depth.
			const link = page.locator('a[download][href$="/documents/' + name + '"]').first();
			await link.waitFor({ state: 'attached' });
			const url = new URL(await link.getAttribute('href'), page.url()).href;
			assert.equal(url, origin + basePath + '/documents/' + name, 'Local download target prefix');
			const response = await page.request.head(url);
			try {
				assert.ok(response.ok(), 'Authored local download is absent: ' + name);
			} finally {
				await response.dispose();
			}
		}
	}
}

/**
 * Let every embedded window a page has started loading finish before the next
 * route replaces the page: a driver frame cut off mid-load reports an aborted
 * request, which is the test leaving, not a missing resource. Frames that never
 * started (lazy, off screen) are already settled.
 */
async function settleFrames(page) {
	const main = page.mainFrame();
	for (const frame of page.frames()) {
		// A lazy frame that never started has no address and never loads.
		if (frame === main || frame.url() === '' || frame.url() === 'about:blank') continue;
		await frame.waitForLoadState('load');
	}
}

/**
 * Wait until no local request has been in flight for a short quiet period, so
 * the scripts a frame loads after its load event finish before the page is left.
 * A request of a page already closed is dropped: Playwright reports neither
 * requestfinished nor requestfailed for a request that page.close() cut off, so
 * an image a closing page had just asked for (the header menu's logo once the
 * menu opens) would otherwise hold a context-wide set until the deadline.
 * @param {Set<Object>} inflight Local requests started and not yet settled.
 */
async function settleNetwork(inflight, { quietMs = 300, timeoutMs = 15000 } = {}) {
	const deadline = Date.now() + timeoutMs;
	let quietSince = Date.now();
	for (;;) {
		for (const request of inflight) if (request.frame().page().isClosed()) inflight.delete(request);
		if (inflight.size) quietSince = Date.now();
		else if (Date.now() - quietSince >= quietMs) return;
		if (Date.now() > deadline)
			throw new Error(
				'Local requests never settled: ' + [...inflight].map((request) => request.url()).join(', ')
			);
		await new Promise((resolve) => setTimeout(resolve, 50));
	}
}

/** Assert actual hydrated event handling through the shared layout on the declared smoke routes. */
async function exercisePage(page, origin, basePath, errors, settle = settleFrames) {
	for (const route of SITE_ROUTES) {
		const response = await page.goto(origin + basePath + route, { waitUntil: 'networkidle' });
		assert.ok(response?.ok(), 'Authored artifact route refused: ' + route);
		await page.locator('main').first().waitFor({ state: 'visible' });
		if (route === EMULATION_ROUTE) await exerciseEmulationReadiness(page);
		if (isLayoutRoute(route)) {
			const toggle = page.locator('#afficher-clavier-reference');
			const keyboard = page.locator('#clavier-ref');
			await toggle.waitFor({ state: 'visible' });
			assert.equal(await keyboard.isVisible(), false, 'Reference starts hidden');
			await toggle.click();
			await keyboard.waitFor({ state: 'visible' });
			await toggle.click();
			await keyboard.waitFor({ state: 'hidden' });
		}
		await exerciseDownloads(page, origin, basePath, route);
		if (route === NAVIGATION_FROM) await exerciseNavigation(page, origin, basePath);
		await settle(page);
		assert.equal(errors.local.length, 0, 'Local resource failures: ' + errors.local.join('; '));
		assert.equal(errors.page.length, 0, 'Browser failures: ' + errors.page.join('; '));
	}
}

/** Launch ownership is retired even when an assertion fails. */
async function withBrowser(engine, visit) {
	const browser = await engine.launch({ headless: true });
	try {
		return await visit(browser);
	} finally {
		await browser.close();
	}
}

/** Serve the selected artifact bytes; the portable owner records this exact HTTP handler. */
function serveRequest(site, basePath, request, response, errors) {
	try {
		assert.ok(request.method === 'GET' || request.method === 'HEAD', 'Unexpected method');
		const selected = resolveRequest(site, basePath, request.url);
		const bytes = artifact.fileHash(selected.file, { capture: true }).content;
		response.writeHead(200, { 'Content-Type': selected.mime, 'Cache-Control': 'no-store' });
		response.end(request.method === 'HEAD' ? undefined : bytes);
	} catch (error) {
		errors.push(error.message);
		response.writeHead(404, { 'Content-Type': 'text/plain; charset=utf-8' });
		response.end('Artifact resource refused');
	}
}

/**
 * Exercise existing static output with real caller-supplied Playwright engines.
 * This domain function returns observations only; main owns CI context, exact
 * artifact verification before/after and exclusive publication of the proof.
 * @param {string} site Received static output directory.
 * @param {''|'/dev'} basePath Declared target prefix.
 * @param {Object} engines Real Chromium and WebKit browser types.
 * @returns {Promise<Array<Object>>} Completed browser observations after retirement.
 */
async function runBrowsers(site, basePath, engines) {
	const serverErrors = [];
	const server = http.createServer((request, response) =>
		serveRequest(site, basePath, request, response, serverErrors)
	);
	const results = [];
	try {
		await new Promise((resolve, reject) => {
			server.once('error', reject);
			server.listen(0, '127.0.0.1', resolve);
		});
		const origin = 'http://127.0.0.1:' + server.address().port;
		for (const name of ['chromium', 'webkit']) {
			const errors = { local: [], page: [] };
			await withBrowser(engines[name], async (browser) => {
				const context = await browser.newContext({
					serviceWorkers: 'block',
					viewport: { width: 1440, height: 900 }
				});
				try {
					const page = await context.newPage();
					page.setDefaultTimeout(15000);
					page.on('pageerror', (error) => errors.page.push(error.message));
					page.on('console', (message) => {
						if (message.type() === 'error') errors.page.push(message.text());
					});
					page.on('response', (response) => {
						if (new URL(response.url()).origin === origin && response.status() >= 400)
							errors.local.push(response.url() + ' HTTP ' + response.status());
					});
					// Local requests in flight, so a page is only left once they settle.
					const inflight = new Set();
					page.on('request', (request) => {
						if (new URL(request.url()).origin === origin) inflight.add(request);
					});
					page.on('requestfinished', (request) => inflight.delete(request));
					page.on('requestfailed', (request) => {
						inflight.delete(request);
						if (new URL(request.url()).origin === origin)
							errors.local.push(
								request.url() + ' transport: ' + (request.failure()?.errorText || 'unknown failure')
							);
					});
					await page.route('**/*', async (route) => {
						const url = route.request().url();
						if (new URL(url).origin === origin) return route.continue();
						const fixture = githubFixture(url);
						if (fixture !== null)
							return route.fulfill({
								status: 200,
								contentType: 'application/json',
								headers: { 'Access-Control-Allow-Origin': '*' },
								body: JSON.stringify(fixture)
							});
						const external = authoredExternalFixture(url);
						if (external !== null) return route.fulfill({ status: 200, ...external });
						errors.page.push('Unexpected remote request: ' + url);
						return route.abort();
					});
					await exercisePage(page, origin, basePath, errors, async () => {
						await settleFrames(page);
						await settleNetwork(inflight);
					});
				} finally {
					await context.close();
				}
			});
			assert.equal(errors.local.length, 0, 'Local resource failures before browser retirement');
			assert.equal(errors.page.length, 0, 'Browser failures before retirement');
			assert.equal(serverErrors.length, 0, 'Static artifact server refused a resource');
			results.push({
				name,
				routes: SITE_ROUTES.slice(),
				local_http_errors: 0,
				page_errors: 0,
				hydration: true,
				interaction: true
			});
		}
	} finally {
		if (server.listening)
			await new Promise((resolve, reject) =>
				server.close((error) => (error ? reject(error) : resolve()))
			);
	}
	return results;
}

/** Receive one sealed build, test its exact files and publish exclusively after owned browsers close. */
async function main(args = process.argv.slice(2)) {
	assert.equal(args.length, 3, 'Expected site-directory build-receipt output-testbuild-receipt');
	const [site, buildFile, output] = args.map((value) => path.resolve(value));
	const relativeOutput = path.relative(site, output);
	assert.ok(
		relativeOutput === '..' ||
			relativeOutput.startsWith('..' + path.sep) ||
			path.isAbsolute(relativeOutput),
		'Receipt must be outside site'
	);
	const physicalOutput = path.join(fs.realpathSync(path.dirname(output)), path.basename(output));
	const physicalRelative = path.relative(fs.realpathSync(site), physicalOutput);
	assert.ok(
		physicalRelative.startsWith('..' + path.sep) || path.isAbsolute(physicalRelative),
		'Receipt parent resolves inside site'
	);
	const context = artifact.ciContext(process.env, process.cwd());
	const build = artifact.readReceipt(buildFile);
	const cname = artifact.fileHash(path.resolve('apps/site/src/web/static/CNAME'), {
		maximumBytes: 4096,
		capture: true
	}).content;
	artifact.verify(site, build, context, cname);
	const browsers = await runBrowsers(site, context.base_path, require('playwright'));
	artifact.verify(site, build, context, cname);
	fs.writeFileSync(output, artifact.canonical(artifact.recordTestbuild(build, context, browsers)), {
		flag: 'wx'
	});
	console.log(
		'Received site artifact: Chromium and WebKit routes/hydration/interaction PASS; GitHub API, authored fonts and analytics use inert fixtures; live external services remain unqualified.'
	);
}

module.exports = {
	SITE_ROUTES,
	NAVIGATION_FROM,
	NAVIGATION_LINK,
	EMULATION_ROUTE,
	EMULATION_TARGET,
	EMULATION_FRAME,
	LAYOUT_DOWNLOADS_ROUTE,
	PLUS_DOWNLOADS_ROUTE,
	isLayoutRoute,
	requestPath,
	resolveRequest,
	serveRequest,
	githubFixture,
	authoredExternalFixture,
	fixtureDownload,
	exerciseNavigation,
	exerciseEmulationReadiness,
	exerciseDownloads,
	exercisePage,
	settleFrames,
	settleNetwork,
	withBrowser,
	runBrowsers,
	main
};
if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
