// tools/mutation/modules/svelte-site/browser.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Chromium
 * DESCRIPTION:
 * Opens the pages of site.mount() and site.open(). No request leaves the
 * machine: the test answers each address, and any other one is a 404.
 *
 * PAGE OPTIONS (all optional):
 * - html: the markup of the body, before the root of the component.
 * - modules: page scripts or modules of the site to run, as paths of the site.
 *   Their exports are `__site.modules['<path>']` inside view.page.evaluate().
 * - target: the selector the component is mounted in (its own root by default).
 * - context: `{ name: value }`, the Svelte context of the component.
 * - url: the address of the page (that of the site's `page` by default).
 * - routes: `{ '/a.json': answer }` by pathname or whole address. An answer is a
 *   body, or `{ status, contentType, body, json }`, or a function of the
 *   Playwright request that returns one (or 'abort').
 * - init: a function or source run before the page's scripts (globals to fake).
 * - clock: a date the page's clock starts at, driven by view.page.clock.
 * - browser: options of Playwright's newContext (viewport, reducedMotion,
 *   userAgent, locale, colorScheme, hasTouch…). timeout: of its waits, in ms.
 * - allowErrors: true when the test expects uncaught errors in view.errors.
 *
 * THE VIEW: page (Playwright's), html(selector), calls(name), update(props),
 * props() (with what `bind:` wrote back), unmount(), setPage(page),
 * navigate(navigation, moment), errors (uncaught), requests (`{ method, url }`
 * the page made), close(). run() closes every view, and an uncaught error fails
 * the test unless it is allowed.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import sandbox from '../../../test/support/mutant-sandbox.cjs';
import { InfrastructureError } from './infrastructure.mjs';
import { bundle } from './bundle.mjs';
import { toSource } from './values.mjs';
import { cleanHtml } from './markup.mjs';

const ORIGIN = 'https://site.test';
const BUNDLE = '/@bundle/';
/** Long enough for a loaded machine: only a failing wait lasts so long. */
const TIMEOUT_MS = 5000;
const TYPES = {
	'.js': 'text/javascript',
	'.css': 'text/css',
	'.json': 'application/json',
	'.svg': 'image/svg+xml'
};

/** Chrome asks for the icon of a page that names none; its headless shell does not. */
const NO_ICON = '<link rel="icon" href="data:,">';

/** The answer of an address nobody serves. Chrome fails a request whose 404 has no body. */
const NOTHING_HERE = { status: 404, body: 'Not found' };

/** Where a Linux machine keeps its own browser: the hosted runners have the first one. */
const OWN_BROWSERS = ['/usr/bin/google-chrome', '/usr/bin/chromium'];

/** The browser to start: the one named, the one Playwright installed, or the machine's own. */
function executable(chromium) {
	const { CHROMIUM_EXECUTABLE, PLAYWRIGHT_BROWSERS_PATH } = process.env;
	if (CHROMIUM_EXECUTABLE) return CHROMIUM_EXECUTABLE;
	if (fs.existsSync(chromium.executablePath())) return undefined;
	const shared =
		PLAYWRIGHT_BROWSERS_PATH && path.join(PLAYWRIGHT_BROWSERS_PATH, 'chromium_headless_shell');
	if (shared && fs.existsSync(shared)) return shared;
	const own = OWN_BROWSERS.find((file) => fs.existsSync(file));
	if (own) return own;
	throw new InfrastructureError(
		'No Chromium: run `npx playwright install chromium` or set CHROMIUM_EXECUTABLE'
	);
}

/** The one browser of the test file. */
let started;
async function browser() {
	started ??= (async () => {
		const { chromium } = await import('playwright');
		const executablePath = executable(chromium);
		try {
			return await chromium.launch({ executablePath });
		} catch (error) {
			throw new InfrastructureError('Chromium did not start', { cause: error });
		}
	})();
	const running = await started;
	globalThis.__siteBrowser ??= running;
	return running;
}

/** Turns a test's answer into Playwright's. */
async function answer(route, given) {
	const value = typeof given === 'function' ? await given(route.request()) : given;
	if (value === 'abort' && typeof given === 'function') return route.abort();
	return route.fulfill(typeof value === 'string' ? { body: value } : value);
}

/** Serves the page, its bundle and the test's routes. */
function serve(context, { address, document, files, routes, requests }) {
	return context.route(
		() => true,
		async (route) => {
			const request = route.request();
			const url = new URL(request.url());
			if (url.origin === ORIGIN && url.pathname.startsWith(BUNDLE)) {
				const file = files[decodeURIComponent(url.pathname.slice(BUNDLE.length))];
				if (!file) return route.fulfill(NOTHING_HERE);
				const contentType = TYPES[path.extname(url.pathname)];
				return route.fulfill({
					...(contentType && { contentType }),
					body: Buffer.from(file.content, file.encoding)
				});
			}
			const given = routes[request.url()] ?? routes[url.pathname];
			if (given === undefined && request.isNavigationRequest() && url.pathname === address.pathname)
				return route.fulfill({ body: document });
			requests.push({ method: request.method(), url: request.url() });
			return given === undefined ? route.fulfill(NOTHING_HERE) : answer(route, given);
		}
	);
}

/**
 * Opens a page on a component or on some modules.
 * @param {{stubs: Map<string, unknown>, base: string, env: object, page: object}} site
 *   What openSite() was given.
 * @param {object} options See the header; `component` and `props` come from mount().
 * @returns {Promise<object>} The view.
 */
export async function openPage(site, options) {
	const { component, props = {}, context: svelteContext, html = '', modules = [] } = options;
	const { target = '#site-root', routes = {}, init, clock, timeout = TIMEOUT_MS } = options;
	const files = await bundle({ component, modules, stubs: site.stubs, env: site.env });
	const address = new URL(options.url ?? site.page.url, ORIGIN);
	// Every style of the page is in one file.
	const style = Object.keys(files).find((name) => name.endsWith('.css'));
	const document =
		`<!doctype html><html lang="en"><head><meta charset="utf-8"><title>test</title>${NO_ICON}${style ? `<link rel="stylesheet" href="${BUNDLE}${style}">` : ''}` +
		`</head><body>${html}${component ? '<div id="site-root"></div>' : ''}` +
		`<script type="module" src="${BUNDLE}entry.js"></script></body></html>`;

	const chromium = await browser();
	const context = await chromium.newContext({
		locale: 'en-US',
		timezoneId: 'UTC',
		...options.browser
	});
	context.setDefaultTimeout(timeout);
	const errors = [];
	const requests = [];
	await serve(context, { address, document, files, routes, requests });
	if (clock !== undefined) await context.clock.install({ time: clock });
	// A page has no `process`: this is what tells instrumented code its mutant.
	const { __stryker__ } = sandbox.withMutant({});
	const host = { base: site.base, calls: [], client: true, env: site.env, page: site.page };
	await context.addInitScript(
		`window.__stryker__ = ${JSON.stringify(__stryker__)};` +
			`window.__siteHosts = { 0: ${toSource(host)} };`
	);
	if (init) await context.addInitScript(init);
	const page = await context.newPage();
	page.on('pageerror', (error) => errors.push(error));

	/** Runs an expression in the page, props included as source. */
	const inPage = (expression) => page.evaluate(`(async () => ${expression})()`);
	let closed = false;
	const view = {
		page,
		errors,
		requests,
		html: async (selector = component ? target : 'body') => {
			return cleanHtml(await page.locator(selector).innerHTML());
		},
		calls: async (name) => {
			const calls = await inPage('window.__siteHosts[0].calls');
			return name === undefined
				? calls
				: calls.filter((call) => call.name === name).map((call) => call.args);
		},
		update: (changes) => inPage(`__site.update(${toSource(changes)})`),
		props: () => inPage('__site.props()'),
		unmount: () => inPage('__site.unmount()'),
		setPage: (next) =>
			inPage(
				`__site.setPage(${toSource({ ...site.page, ...next, url: new URL(next.url ?? site.page.url, ORIGIN) })})`
			),
		navigate: (navigation, moment = 'afterNavigate') =>
			inPage(`__site.navigate(${toSource(navigation)}, ${JSON.stringify(moment)})`),
		async close() {
			if (closed) return;
			closed = true;
			await context.close();
			if (errors.length && !options.allowErrors)
				throw new Error(`The page threw ${errors.length} uncaught error(s)`, { cause: errors[0] });
		}
	};
	await page.goto(address.href, { waitUntil: 'load' });
	if (!(await page.evaluate('Boolean(window.__site?.modules)'))) {
		if (options.allowErrors) return view;
		throw new Error('The scripts of the page did not run to their end', { cause: errors[0] });
	}
	if (component) {
		const given = [target, props, svelteContext].map(toSource);
		await inPage(`__site.mount(${given.join()})`);
	}
	return view;
}
