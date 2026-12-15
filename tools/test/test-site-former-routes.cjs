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
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { execFileSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');

const REPO_ROOT = path.resolve(__dirname, '..', '..');
const ROUTES = path.join(REPO_ROOT, 'src', 'site', 'routes');
const SCRIPT_OPEN = '<scr' + 'ipt>';
const SCRIPT_CLOSE = '</scr' + 'ipt>';

// Every former address and where it lands: the v1.2.0 rename, then the
// older moves (2026-11-14 and 2026-11-21) a renamed target must not break.
// The app's former section: its overview and each sub-page under the old name.
const OLD_APP = '/ergopti-plus';
const APP_SUB_PAGES = [
	'presentation',
	'hotstrings',
	'ia',
	'fonctionnalites',
	'configuration',
	'installation',
	'faq'
];
const FORMER = Object.freeze({
	[OLD_APP]: '/ergoptia',
	...Object.fromEntries(APP_SUB_PAGES.map((sub) => [`${OLD_APP}/${sub}`, `/ergoptia/${sub}`])),
	[OLD_APP + '-old']: '/ergoptia',
	'/studio': '/lab',
	'/studio/comparer': '/lab/comparer',
	'/studio/optimiser': '/lab/optimiser',
	'/studio/essayer': '/lab/essayer',
	'/editeur': '/lab',
	'/benchmarks': '/ergopti/benchmarks',
	'/informations': '/ergopti/informations',
	'/utilisation': '/ergopti/installation',
	'/ergopti/utilisation': '/lab/essayer?layout=ergopti'
});

// A link to one of the renamed sections, in a string, an attribute or a URL.
const OLD_LINK = /(?:['"`(=]|ergopti\.fr)\/(?:ergopti-plus|studio)(?![-\w])/;

const read = (file) => fs.readFileSync(file, 'utf8');
const routeDir = (route) => path.join(ROUTES, ...route.split('/').filter(Boolean));

/** Whether a route (query dropped) is a real page of the site, not a redirect. */
function isRealPage(route) {
	const page = path.join(routeDir(route.split('?')[0]), '+page.svelte');
	return fs.existsSync(page) && !read(page).includes('<LegacyRedirect');
}

/** Runs LegacyRedirect's inline script on a visited address; returns where it goes. */
function forwarder(nav) {
	const component = read(
		path.join(REPO_ROOT, 'src', 'site', 'lib', 'components', 'LegacyRedirect.svelte')
	);
	const expression = component.match(/let forward = \$derived\(([\s\S]*?)\n\t\);/);
	assert.ok(expression, 'the inline redirect script of LegacyRedirect.svelte');
	return (from, href) => {
		const tag = vm.runInNewContext(expression[1], { JSON, from, legacy: nav.LEGACY_PAGES[from] });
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

async function main() {
	const nav = await import(
		pathToFileURL(path.join(REPO_ROOT, 'src', 'site', 'lib', 'js', 'siteNavigation.js')).href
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
		forward('/studio/essayer', 'https://x/dev/studio/essayer?layout=ergopti#input-text'),
		'/dev/lab/essayer?layout=ergopti#input-text',
		'a former Lab address keeps its query and anchor'
	);
	assert.equal(
		forward(OLD_APP + '/installation', `https://x${OLD_APP}/installation#ep-telecharger`),
		'/ergoptia/installation#ep-telecharger'
	);
	for (const [anchor, sub] of [
		['ep-ia', 'ia'],
		['ep-telecharger', 'installation'],
		['ep-faq', 'faq'],
		['ep-pourqui', 'presentation']
	])
		assert.equal(
			forward(OLD_APP, `https://x${OLD_APP}#${anchor}`),
			`/ergoptia/${sub}#${anchor}`,
			`the one-page anchor #${anchor}`
		);
	assert.equal(forward(OLD_APP, `https://x${OLD_APP}#ep-demo`), '/ergoptia#ep-demo');

	// 2. Nothing links to a former address but the redirects themselves.
	const legacyDirs = Object.keys(FORMER).map((route) => path.relative(REPO_ROOT, routeDir(route)));
	const files = execFileSync(
		'git',
		['ls-files', '-z', '--cached', '--others', '--exclude-standard', 'src'],
		{
			cwd: REPO_ROOT,
			encoding: 'utf8'
		}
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
		if (file === 'src/site/lib/js/siteNavigation.js')
			source = source.replace(/export const LEGACY_PAGES = [\s\S]*?\n\}\);\n/, '');
		source.split('\n').forEach((line, index) => {
			if (OLD_LINK.test(line)) offenders.push(`${file}:${index + 1}: ${line.trim()}`);
		});
	}
	assert.deepEqual(offenders, [], 'links to a former app or Lab address');
	for (const entry of [
		...nav.PRODUCTS,
		...nav.LAYOUT_PAGES,
		...nav.ERGOPTIA_PAGES,
		...nav.LAB_PAGES
	])
		assert.ok(isRealPage(entry.route), `navigation entry ${entry.route} is a real page`);

	console.log(
		`test-site-former-routes: OK (${Object.keys(FORMER).length} former addresses forward, ${files.length} site files link to none)`
	);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
