// tools/test/svelte-site/server/site-routes-downloads.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Downloads and Page Head
 * DESCRIPTION:
 * The address of every published file and the command that installs it, then
 * the head tags each page asks the SEO tool for.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const LATEST = 'https://github.com/adrienm7/ergopti/releases/latest';
const file = (name) => `${LATEST}/download/${name}`;

/** The downloads module over a two-release history and every kind of Linux method. */
function downloads(copy = false) {
	const method = (id, files, distributions = []) => ({ id, files, distributions });
	return loadSite('lib/server/downloads.server.js', {
		[`${up(2)}content/data/_history/site_history.json`]: {
			default: {
				releases: [
					{ version: '2.1', date: '2026-05-06T07:08:09Z' },
					{ version: '2.0', date: '2025-01-01T00:00:00Z' }
				]
			}
		},
		[`${up(2)}content/downloads/linux.json`]: {
			default: {
				methods: [
					method('deb', ['{app}.deb'], [{ id: 'ubuntu', name: 'Ubuntu' }, { id: 'mint' }]),
					method('rpm', ['{app}.rpm'], [{ id: 'fedora' }]),
					method('arch', ['PKGBUILD', '{archive}.install']),
					method('archive', ['{archive}.tar.gz']),
					method('appimage', ['{app}.AppImage']),
					method('nix', []),
					method('other-way', ['{app}.x'])
				]
			}
		},
		'./build.server.js': { IS_COPY: copy },
		'./data.server.js': {
			content: {
				products: { app: { asset_stem: 'MyApp' }, layout: { asset_stem: 'Lay' } },
				platforms: {
					windows: { status: null, gaps: [{ reason: 'hidden' }] },
					macos: { status: 'beta', gaps: [{ reason: 'r1' }, { reason: 'r2' }] },
					linux: { status: 'alpha', gaps: [] }
				}
			}
		},
		'./driver-files.server.js': {
			appText: (text, language) => `${language}:${text}`,
			repoPaths: { rel: (key) => `rel/${key}` }
		}
	});
}

test('each system has the address of its files in the latest release', async () => {
	const { DOWNLOADS, appDownloads, latestRelease, OS_COMMAND } = await downloads();
	assert.ok(Object.isFrozen(DOWNLOADS));
	assert.deepEqual(DOWNLOADS, {
		windows: {
			app: file('MyApp.exe'),
			appFiles: ['MyApp.exe'],
			layout: file('Lay_windows.exe')
		},
		macos: { app: LATEST, appFiles: ['.app.zip'], layout: file('Lay_macOS.zip') },
		linux: {
			app: file('MyApp-x86_64.AppImage'),
			appFiles: ['MyApp-x86_64.AppImage'],
			layout: file('Lay_xkb.zip')
		}
	});
	assert.deepEqual(latestRelease(), { version: '2.1', day: '2026-05-06' });
	assert.equal(OS_COMMAND, 'grep PRETTY_NAME /etc/os-release');
	assert.deepEqual(appDownloads('fr'), [
		{
			id: 'windows',
			app: DOWNLOADS.windows.app,
			files: ['MyApp.exe'],
			status: null,
			gaps: []
		},
		{ id: 'macos', app: LATEST, files: ['.app.zip'], status: 'beta', gaps: ['fr:r1', 'fr:r2'] },
		{
			id: 'linux',
			app: DOWNLOADS.linux.app,
			files: ['MyApp-x86_64.AppImage'],
			status: 'alpha',
			gaps: []
		}
	]);
});

test('the layout installer comes from main, and from dev on the development site', async () => {
	for (const [copy, branch] of [
		[false, 'main'],
		[true, 'dev']
	]) {
		const { INSTALL_COMMAND } = await downloads(copy);
		assert.equal(
			INSTALL_COMMAND,
			`curl -fsSL "https://raw.githubusercontent.com/adrienm7/ergopti/${branch}/rel/ergopti.linux.xkb_installation/install.sh" | env BRANCH="${branch}" bash`
		);
	}
});

test('every way to install on Linux has its files, link, command and distributions', async () => {
	const { linuxMethods, distributionStyle } = await downloads();
	const way = (id, names, href, command, answers, distributions = []) => ({
		id,
		names,
		href,
		command,
		answers,
		distributions
	});
	const methods = linuxMethods();
	assert.deepEqual(methods, [
		way(
			'deb',
			['MyApp.deb'],
			file('MyApp.deb'),
			'sudo apt install ./MyApp.deb',
			['ubuntu', 'mint'],
			[{ id: 'ubuntu', name: 'Ubuntu' }, { id: 'mint' }]
		),
		way(
			'rpm',
			['MyApp.rpm'],
			file('MyApp.rpm'),
			'sudo dnf install ./MyApp.rpm',
			['fedora'],
			[{ id: 'fedora' }]
		),
		way(
			'arch',
			['PKGBUILD', 'myapp.install'],
			null,
			`mkdir myapp && cd myapp && curl -fL --remote-name-all ${file('PKGBUILD')} ${file('myapp.install')} && makepkg -si`,
			['other']
		),
		way(
			'archive',
			['myapp.tar.gz'],
			null,
			`mkdir myapp && curl -fL ${file('myapp.tar.gz')} | tar -xz -C myapp && bash myapp/install.sh`,
			['other']
		),
		way(
			'appimage',
			['MyApp.AppImage'],
			file('MyApp.AppImage'),
			'chmod +x MyApp.AppImage && ./MyApp.AppImage',
			['other']
		),
		way('nix', [], 'https://github.com/adrienm7/ergopti/tree/main/rel/tools.build/nix', null, [
			'other'
		]),
		way('other-way', ['MyApp.x'], null, null, ['other'])
	]);
	const rule = (id) =>
		`[data-distribution="${id}"] .methods>article:not([data-distributions~="${id}"]){display:none}`;
	assert.equal(
		distributionStyle([{ answers: ['a', 'b'] }, { answers: ['c'] }]),
		`<style>${rule('a')}${rule('b')}${rule('c')}</style>`
	);
	assert.equal(distributionStyle([]), '<style></style>');
});

/** The page head with the SEO tool replaced by doubles that keep their arguments. */
function head(copy) {
	const node = (type) => (seo, extra) => ({ type, seo: seo.id, ...extra });
	return loadSite('lib/server/head.server.js', {
		'#manifest/paths.json': { default: 'paths' },
		'#manifest/products.json': { default: 'products' },
		'#site-seo/seo.config.json': { default: 'config' },
		'./build.server.js': { IS_COPY: copy },
		'#site-seo/lib/config.js': {
			validateConfig: (config, data) => ({ id: 'seo', config, data })
		},
		'#site-seo/lib/head.js': { headTags: (seo, page) => ({ seo: seo.id, page }) },
		'#site-seo/lib/jsonld.js': {
			webPage: node('page'),
			website: node('site'),
			organization: node('organization'),
			person: node('person')
		}
	});
}

test('the SEO configuration is validated with the manifest', async () => {
	const { seo } = await head(false);
	assert.deepEqual(seo, {
		id: 'seo',
		config: 'config',
		data: { products: 'products', paths: 'paths' }
	});
});

test('the home page also defines the site, its project and its author', async () => {
	const { pageHead } = await head(false);
	assert.deepEqual(pageHead({ path: '/', title: 't', description: 'd', image: 'i' }), {
		seo: 'seo',
		page: {
			translations: ['en', 'fr'],
			title: 't',
			description: 'd',
			image: 'i',
			path: '/',
			noindex: false,
			jsonld: [
				{
					type: 'page',
					seo: 'seo',
					path: '/',
					name: 't',
					description: 'd',
					inLanguage: 'en',
					dateModified: undefined
				},
				{ type: 'site', seo: 'seo', inLanguage: 'en' },
				{ type: 'organization', seo: 'seo' },
				{ type: 'person', seo: 'seo' }
			]
		}
	});
});

test('another page is one node, at the address of its language, with what it adds', async () => {
	const { pageHead } = await head(false);
	const { page } = pageHead({
		path: '/ergopti',
		title: 't',
		description: 'd',
		language: 'fr',
		modified: '2026-01-02',
		noindex: true,
		jsonld: ['extra']
	});
	assert.equal(page.path, '/fr/ergopti');
	assert.deepEqual(page.translations, ['en', 'fr']);
	assert.equal(page.noindex, true);
	assert.deepEqual(page.jsonld, [
		{
			type: 'page',
			seo: 'seo',
			path: '/fr/ergopti',
			name: 't',
			description: 'd',
			inLanguage: 'fr',
			dateModified: '2026-01-02'
		},
		'extra'
	]);
	const tool = pageHead({ path: '/lab', title: 't', description: 'd' }).page;
	assert.deepEqual(tool.translations, ['en']);
});

test('a copy of the site is never indexed', async () => {
	const { pageHead } = await head(true);
	for (const noindex of [undefined, false, true])
		assert.equal(
			pageHead({ path: '/x', title: 't', description: 'd', noindex }).page.noindex,
			true
		);
});
