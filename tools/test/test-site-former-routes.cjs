// tools/test/test-site-former-routes.cjs

/**
 * ==============================================================================
 * MODULE: Site Former Routes Gate
 * DESCRIPTION:
 * The v1.2.0 rename moved the app pages from /ergopti-plus to /ergoptia
 * (the app became Ergoptia) and the editor from /studio to /lab (it became
 * Ergopti Lab). GitHub Pages has no server redirects, so every
 * former address must stay as a prerendered LegacyRedirect page fed by
 * siteNavigation.js. This gate holds that contract:
 * 1. Every former address, older ones included, is in LEGACY_PAGES, has its
 *    route files (LegacyRedirect, no client app) and forwards to a real page,
 *    its query and anchor kept, with or without a trailing slash, an anchor of the former one-page app
 *    site sent to the sub-page that holds it.
 * 2. No page, component or navigation entry links to a former app or Lab
 *    address: only the redirect map and the redirect pages spell them.
 * 3. The former blog keeps every address it had, in every language: each leads to the
 *    same text among the articles, from one route file, and nothing links there.
 * 4. The page for an unknown address, served at any depth, names its files
 *    from the site's root.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('node:vm');
const { execFileSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');

const REPO_ROOT = path.resolve(__dirname, '..', '..');
const ROUTES = path.join(repoPaths.abs('site'), 'routes');
const SCRIPT_OPEN = '<scr' + 'ipt>';
const SCRIPT_CLOSE = '</scr' + 'ipt>';

// Every former address and where it lands: the v1.2.0 rename, then the
// older moves (2026-11-14 and 2026-11-21) a renamed target must not break.
// The app's former section: its overview and each sub-page under the old name.
const APP = `/${products.name('app', 'route')}`;
const OLD_APP = '/ergopti-plus';
// Each French sub-page of the app, under both names of the section, and the page that says it now.
const APP_SUB_PAGES = Object.freeze({
	presentation: APP,
	hotstrings: `${APP}/text-expansion`,
	ia: `${APP}/ai`,
	fonctionnalites: `${APP}/keys`,
	configuration: `${APP}/settings`,
	installation: '/download',
	faq: `${APP}/help`
});
const FORMER = Object.freeze({
	[OLD_APP]: APP,
	...Object.fromEntries(
		Object.entries(APP_SUB_PAGES).flatMap(([former, page]) =>
			[APP, OLD_APP].map((section) => [`${section}/${former}`, page])
		)
	),
	[OLD_APP + '-old']: APP,
	'/studio': '/fr/lab',
	'/studio/comparer': '/fr/lab/comparer',
	'/studio/optimiser': '/fr/lab/optimiser',
	'/studio/essayer': '/fr/lab/essayer',
	'/editeur': '/fr/lab',
	'/benchmarks': '/fr/compare',
	'/ergopti/benchmarks': '/fr/compare',
	'/informations': '/fr/learn/layouts/ergopti',
	'/ergopti/informations': '/fr/learn/layouts/ergopti',
	'/utilisation': '/fr/download#layout',
	'/ergopti/installation': '/fr/download#layout',
	'/ergopti/utilisation': '/fr/lab/essayer?layout=ergopti',
	'/ergopti/presentation': '/fr/ergopti',
	'/accessibilite': '/fr/accessibility'
});

// A link to one of the renamed sections, in a string, an attribute or a URL.
const OLD_LINK = /(?:['"`(=]|ergopti\.fr)\/(?:ergopti-plus|studio|(?:fr\/)?learn\/blog)(?![-\w])/;

/** The texts the blog had on the day it joined the articles (maintainer, 2026-12-29). */
const FORMER_POSTS = 34;

const read = (file) => fs.readFileSync(file, 'utf8');
const routeDir = (route) => path.join(ROUTES, ...route.split('/').filter(Boolean));

/** The written pages of Learn, by the start of their address, and the folder of their files. */
const WRITTEN = {
	'/learn/layouts/': 'layouts',
	'/learn/glossary/': 'glossary',
	'/learn/': 'articles'
};

/** Whether a route (query dropped) is a real page of the site, not a redirect. */
function isRealPage(address) {
	const [route] = address.split(/[?#]/);
	// A French page has the file of the English one, and its own words when it is written.
	const [, language = 'en', page = '/'] = /^(?:\/(fr)(?=\/|$))?(\/.*)?$/.exec(route);
	const start = Object.keys(WRITTEN).find((prefix) => page.startsWith(prefix));
	if (start) {
		const file = `${page.slice(start.length)}.md`;
		return fs.existsSync(repoPaths.abs('site', 'content/learn', language, WRITTEN[start], file));
	}
	// One file serves the page of each system.
	const parts = page
		.replace(/^\/download\/(?:windows|macos|linux)$/, '/download/[system]')
		.split('/')
		.filter(Boolean);
	// A page of the new shell sits in the (site) route group, which no URL shows, most of them
	// in the folder of the pages that exist in every language.
	const group = path.join(ROUTES, '(site)');
	return [ROUTES, group, path.join(group, '[[lang=language]]')].some((root) => {
		const file = path.join(root, ...parts, '+page.svelte');
		return fs.existsSync(file) && !read(file).includes('<LegacyRedirect');
	});
}

/** Runs a former page's inline forwarding script on a visited address; returns where it goes. */
function forwarder(nav) {
	return (from, href) => {
		const tag = nav.legacyForwardScript(from);
		assert.ok(tag.startsWith(SCRIPT_OPEN) && tag.endsWith(SCRIPT_CLOSE), 'one inline script');
		const url = new URL(href);
		let replaced = null;
		const location = {
			pathname: url.pathname,
			hash: url.hash,
			search: url.search,
			replace: (to) => (replaced = to)
		};
		vm.runInNewContext(tag.slice(SCRIPT_OPEN.length, -SCRIPT_CLOSE.length), {
			location,
			window: {},
			decodeURIComponent
		});
		return replaced;
	};
}

/**
 * The prerender hook writes each former page's forward right after the
 * template's charset, ahead of every script and stylesheet of the template,
 * and leaves the other pages alone.
 * @param {object} nav siteNavigation.js module.
 */
async function checkForwardLeadsHead(nav) {
	const hooks = await import(
		pathToFileURL(require('../lib/repo-paths.cjs').abs('site', 'hooks.server.js')).href
	);
	const template = read(require('../lib/repo-paths.cjs').abs('site.app_html'));
	const render = async (id, html, address = id) =>
		hooks.handle({
			event: { route: { id }, url: new URL(address, 'https://site.invalid') },
			resolve: (_event, options) =>
				options && options.transformPageChunk
					? options.transformPageChunk({ html, done: true })
					: html
		});
	for (const from of Object.keys(nav.LEGACY_PAGES)) {
		const page = await render(from, template);
		const forward = page.indexOf(nav.legacyForwardScript(from));
		assert.ok(forward > 0, `${from} carries its forward`);
		// -1: the template has none, so nothing can stand before the forward.
		const firstBlocking = page.search(
			/<script\b(?!>\(function\(\)\{var p=)|<link\b[^>]*stylesheet/
		);
		assert.ok(
			firstBlocking === -1 || firstBlocking > forward,
			`${from} forwards before any script or stylesheet of the template`
		);
	}
	assert.equal(await render('/lab', template), template, 'a live page is left alone');
	const lost = `<a href="./learn"><img src="./img/a.svg">url(./b.woff2) import('./c.js') "./" "#d"`;
	for (const base of ['', '/dev'])
		assert.equal(
			await render('/(site)/404', lost, `${base}/404`),
			`<a href="${base}/learn"><img src="${base}/img/a.svg">url(${base}/b.woff2) import('${base}/c.js') "${base}/" "#d"`,
			`the page for an unknown address names its files from ${base || 'the root'}`
		);
	await assert.rejects(
		render('/studio', '<head></head>'),
		/no <meta charset/,
		'no charset, no page'
	);
}

/** Every address of the former blog, whose texts are articles now. */
function checkFormerBlog(nav, forward) {
	const { FORMER_BLOG_ROUTE, FORMER_POSTS: slugs, blogAddress, formerPage } = nav;
	assert.equal(new Set(slugs).size, FORMER_POSTS, 'no text of the blog loses its address');
	const dir = routeDir(FORMER_BLOG_ROUTE);
	assert.ok(read(path.join(dir, '+page.svelte')).includes('<LegacyRedirect from={blogAddress('));
	const config = read(path.join(dir, '+page.js'));
	assert.match(config, /^export const csr = false;$/m, 'the blog boots no client app');
	assert.match(config, /^export const trailingSlash = 'always';$/m);
	for (const lang of [undefined, 'fr'])
		for (const slug of [undefined, ...slugs]) {
			const from = blogAddress({ lang, slug });
			const target = `${lang ? `/${lang}` : ''}/learn${slug ? `/${slug}` : ''}`;
			assert.equal(formerPage(from).target, target);
			assert.ok(isRealPage(target), `${from} lands on a real page (${target})`);
			for (const base of ['', '/dev'])
				assert.equal(forward(from, `https://x${base}${from}/?a=1#b`), `${base}${target}?a=1#b`);
		}
	assert.equal(formerPage('/learn/blog/what-are-home-row-mods'), undefined, 'never a post');
}

async function main() {
	const nav = await import(
		pathToFileURL(path.join(repoPaths.abs('site'), 'lib', 'js', 'siteNavigation.js')).href
	);

	// 1. Every former address resolves.
	assert.deepEqual(
		Object.keys(nav.LEGACY_PAGES).sort(),
		Object.keys(FORMER).sort(),
		'LEGACY_PAGES holds exactly the former addresses'
	);
	const forward = forwarder(nav);
	for (const [from, target] of Object.entries(FORMER)) {
		assert.equal(nav.LEGACY_PAGES[from].target, target, `${from} lands on ${target}`);
		assert.ok(isRealPage(target), `${from} lands on a real page (${target})`);
		for (const anchorTarget of Object.values(nav.LEGACY_PAGES[from].anchors))
			assert.ok(isRealPage(anchorTarget), `${from} sends an anchor to a real page`);
		const dir = routeDir(from);
		assert.ok(
			read(path.join(dir, '+page.svelte')).includes(`<LegacyRedirect from="${from}" />`),
			`${from} renders the redirect`
		);
		const config = read(path.join(dir, '+page.js'));
		assert.match(config, /^export const csr = false;$/m, `${from} boots no client app`);
		// Written as a folder, so a static host also serves the address with its trailing slash.
		assert.match(
			config,
			/^export const trailingSlash = 'always';$/m,
			`${from} answers with a slash too`
		);
		for (const base of ['', '/dev'])
			assert.equal(forward(from, `https://x${base}${from}/`), base + target, `${base}${from}`);
	}
	assert.equal(
		forward('/informations', 'https://x/dev/informations#changelog'),
		'/dev/fr/learn/what-changed-in-each-ergopti-version#changelog',
		'the versions of the layout have their own page'
	);
	for (const from of ['/benchmarks', '/ergopti/benchmarks'])
		assert.equal(
			forward(from, `https://x/dev${from}?layouts=bepo,ergopti&corpus=en_news_1m#la-table`),
			'/dev/fr/lab/comparer?layouts=bepo,ergopti&corpus=en_news_1m&corpus=fr_nemolivier&keyboard=iso#la-table',
			`a comparison shared from ${from} opens in the Comparer, its own settings first`
		);
	assert.equal(
		forward('/ergopti/benchmarks', 'https://x/ergopti/benchmarks?source=forum'),
		'/fr/compare?source=forum',
		'a query that sets nothing follows the bare address'
	);
	assert.ok(isRealPage(nav.LEGACY_PAGES['/benchmarks'].shared.target));
	for (const [visited, landed] of [
		['', '/fr/download#layout'],
		['?a=1', '/fr/download?a=1#layout'],
		['#linux', '/fr/download#linux'],
		['#linux-solutions', '/fr/download/linux#problems']
	]) {
		assert.equal(
			forward('/ergopti/installation', `https://x/ergopti/installation${visited}`),
			landed
		);
	}
	assert.equal(
		forward('/studio/essayer', 'https://x/dev/studio/essayer?layout=ergopti#input-text'),
		'/dev/fr/lab/essayer?layout=ergopti#input-text',
		'a former Lab address keeps its query and anchor'
	);
	assert.equal(
		forward(OLD_APP + '/installation', `https://x${OLD_APP}/installation#ep-telecharger`),
		'/download#ep-telecharger'
	);
	for (const [anchor, page] of [
		['ep-ia', `${APP}/ai#ep-ia`],
		['ep-telecharger', '/download#ep-telecharger'],
		['ep-faq', `${APP}/help#ep-faq`],
		['ep-pourqui', `${APP}#ep-pourqui`],
		// An anchor of the new page takes the place of the visited one.
		['ep-tapholds', `${APP}/keys#tap-holds`]
	])
		assert.equal(
			forward(OLD_APP, `https://x${OLD_APP}#${anchor}`),
			page,
			`the one-page anchor #${anchor}`
		);
	assert.equal(forward(OLD_APP, `https://x${OLD_APP}#ep-demo`), '/ergoptia#ep-demo');

	checkFormerBlog(nav, forward);

	// The forward leads the head: after it in svelte:head, it waited for the
	// template's parser-blocking script, and a slow download kept the visitor
	// on the former address (the CI site test stayed on /studio/, 2026-12-16).
	await checkForwardLeadsHead(nav);

	// 2. Nothing links to a former address but the redirects themselves.
	const legacyDirs = [...Object.keys(FORMER), nav.FORMER_BLOG_ROUTE].map((route) =>
		path.relative(REPO_ROOT, routeDir(route))
	);
	const files = execFileSync(
		'git',
		['ls-files', '-z', '--cached', '--others', '--exclude-standard', repoPaths.rel('site')],
		{ maxBuffer: 64 * 1024 * 1024, cwd: REPO_ROOT, encoding: 'utf8' }
	)
		.split('\0')
		.filter((file) => /\.(svelte|js|json|html|css)$/.test(file))
		.filter((file) => fs.existsSync(path.join(REPO_ROOT, file)));
	assert.ok(files.length > 50, 'the site sources were listed');
	const offenders = [];
	for (const file of files) {
		const native = path.normalize(file);
		if (legacyDirs.some((dir) => path.dirname(native) === dir)) continue;
		let source = read(path.join(REPO_ROOT, file));
		// The redirect map is the one place that names the former addresses.
		if (file === 'apps/site/src/web/lib/js/siteNavigation.js')
			source = source
				.replace(/export const LEGACY_PAGES = [\s\S]*?\n\}\);\n/, '')
				.replace(/^export const FORMER_BLOG_ROUTE = .*$|^\tlearnAddress\('\/learn\/blog'.*$/gm, '')
				.replace(/^export const blogAddress = .*$/m, '');
		source.split('\n').forEach((line, index) => {
			if (OLD_LINK.test(line)) offenders.push(`${file}:${index + 1}: ${line.trim()}`);
		});
	}
	assert.deepEqual(offenders, [], 'links to a former app or Lab address');

	console.log(
		`test-site-former-routes: OK (${Object.keys(FORMER).length + 2 * (FORMER_POSTS + 1)} former addresses forward, ${files.length} site files link to none)`
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
