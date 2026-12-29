// tools/test/svelte-site/server/site-server-downloads.test.mjs

/**
 * ==============================================================================
 * MODULE: Downloads Behavior
 * DESCRIPTION:
 * Runs lib/server/downloads.server.js over a release, a table of Linux files and
 * product names written here: every address and command a visitor copies.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const RELEASES = 'https://git.test/releases';
const RELEASE = `${RELEASES}/latest`;
const METHODS = [
	{ id: 'deb', files: ['{app}.deb'], distributions: [{ id: 'debian', name: 'Debian' }] },
	{ id: 'rpm', files: ['{app}.rpm'], distributions: [{ id: 'fedora', name: 'Fedora' }] },
	{ id: 'arch', files: ['PKGBUILD', '{archive}.install'], distributions: [] },
	{ id: 'archive', files: ['{archive}.tar.gz'], distributions: [] },
	{ id: 'appimage', files: ['{app}.AppImage'], distributions: [] },
	{
		id: 'nix',
		files: [],
		distributions: [
			{ id: 'nixos', name: 'NixOS' },
			{ id: 'other-nix', name: 'N' }
		]
	}
];

const STATUSES = {
	en: { alpha: 'alpha', beta: 'beta' },
	fr: { alpha: 'alpha', beta: 'bêta' }
};

const load = (copy = false, platforms = {}) =>
	loadServerModule('downloads.server.js', {
		[`${up(2)}content/data/_history/site_history.json`]: {
			default: {
				releases: [
					{ version: '3.1', date: '2026-04-05T12:00:00Z' },
					{ version: '3.0', date: '2025-01-01T00:00:00Z' }
				]
			}
		},
		[`${up(2)}content/downloads/linux.json`]: { default: { methods: METHODS } },
		[`${up(2)}content/learn/statuses.json`]: { default: STATUSES },
		'../i18n/languages.js': { DEFAULT_LANGUAGE: 'en' },
		'../navigation.js': {
			LATEST_RELEASE: RELEASE,
			RELEASES,
			REPOSITORY: 'https://git.test'
		},
		'./build.server.js': { IS_COPY: copy },
		'./data.server.js': {
			content: {
				products: { app: { asset_stem: 'App' }, layout: { asset_stem: 'Lay' } },
				platforms
			}
		},
		'./driver-files.server.js': {
			appText: (reason, language) => `${language}:${reason}`,
			repoPaths: { rel: (key) => `path/${key}` }
		}
	});

const file = (name) => `${RELEASE}/download/${name}`;

test('the latest release is the first of the history, its day alone', async () => {
	const { latestRelease } = await load();
	assert.deepEqual(latestRelease(), { version: '3.1', day: '2026-04-05' });
});

test('the installer comes from the released branch, a copy of the site from dev', async () => {
	const released = await load();
	assert.equal(
		released.INSTALL_COMMAND,
		'curl -fsSL "https://raw.githubusercontent.com/adrienm7/ergopti/main/path/ergopti.linux.xkb_installation/install.sh" | env BRANCH="main" bash'
	);
	assert.equal(released.UNINSTALL_COMMAND, `${released.INSTALL_COMMAND} -s -- --uninstall --yes`);
	const copy = await load(true);
	assert.match(copy.INSTALL_COMMAND, /ergopti\/dev\/.*BRANCH="dev" bash$/);
	assert.deepEqual(
		{ ...released.PRINTABLES },
		{
			letters: 'documents/printable_layout_v2.2.pdf',
			full: 'documents/printable_layout_v2.2_full.pdf'
		}
	);
	assert.equal(released.OS_COMMAND, 'grep PRETTY_NAME /etc/os-release');
});

test('the files of each system', async () => {
	const { DOWNLOADS, BREW_COMMAND } = await load();
	assert.deepEqual(
		{ ...DOWNLOADS },
		{
			windows: { app: file('App.exe'), appFiles: ['App.exe'], layout: file('Lay_windows.exe') },
			macos: { app: RELEASE, appFiles: ['.app.zip'], layout: file('Lay_macOS.zip') },
			linux: {
				app: file('App-x86_64.AppImage'),
				appFiles: ['App-x86_64.AppImage'],
				layout: file('Lay_xkb.zip')
			},
			android: { app: RELEASES, appFiles: ['App-android.apk'], optional: true, layout: null },
			ios: {
				app: RELEASES,
				appFiles: ['App-ios.ipa', '-offline.ipa'],
				optional: true,
				layout: null
			}
		}
	);
	assert.equal(BREW_COMMAND, 'brew tap adrienm7/ergopti && brew install --cask app');
});

test('a system’s gaps are listed only when it has a status', async () => {
	const platforms = {
		windows: { status: null, gaps: [{ reason: 'ignored' }] },
		macos: { status: 'beta', gaps: [{ reason: 'a' }, { reason: 'b' }] },
		linux: { status: null },
		android: { status: 'alpha', gaps: [] }
	};
	const { appDownloads } = await load(false, platforms);
	const [windows, macos, linux, android, ios] = appDownloads('fr');
	assert.deepEqual(windows, {
		id: 'windows',
		app: file('App.exe'),
		files: ['App.exe'],
		optional: false,
		status: null,
		gaps: []
	});
	assert.deepEqual(macos.gaps, ['fr:a', 'fr:b']);
	assert.equal(macos.status, 'bêta');
	assert.deepEqual(linux.gaps, []);
	assert.equal(android.optional, true);
	assert.equal(android.status, 'alpha');
	// No release carries the app for iOS yet: it has a page, and no stage.
	assert.deepEqual([ios.id, ios.optional, ios.status, ios.gaps], ['ios', true, null, []]);
});

test('a release stage is said in the page’s language, and nothing once stable', async () => {
	const { stageWord, mainDownload } = await load(false, {
		macos: { status: 'beta' },
		android: { status: 'beta' }
	});
	assert.equal(stageWord('macos', 'fr'), 'bêta');
	assert.equal(stageWord('macos'), 'beta');
	assert.deepEqual(mainDownload('fr'), { windows: file('App.exe'), stage: ' (bêta)' });
	const stable = await load(false, { android: { status: null } });
	assert.equal(stable.stageWord('android', 'fr'), null);
	assert.deepEqual(stable.mainDownload(), { windows: file('App.exe'), stage: '' });
});

test('each way to install on Linux, with its file and command', async () => {
	const { linuxMethods, distributionStyle } = await load();
	const methods = linuxMethods();
	const summary = methods.map(({ id, names, href, command, answers }) => ({
		id,
		names,
		href,
		command,
		answers
	}));
	const way = (id, names, href, command, answers = ['other']) => ({
		id,
		names,
		href,
		command,
		answers
	});
	assert.deepEqual(summary, [
		way('deb', ['App.deb'], file('App.deb'), 'sudo apt install ./App.deb', ['debian']),
		way('rpm', ['App.rpm'], file('App.rpm'), 'sudo dnf install ./App.rpm', ['fedora']),
		way(
			'arch',
			['PKGBUILD', 'app.install'],
			null,
			`mkdir app && cd app && curl -fL --remote-name-all ${file('PKGBUILD')} ${file('app.install')} && makepkg -si`
		),
		way(
			'archive',
			['app.tar.gz'],
			null,
			`mkdir app && curl -fL ${file('app.tar.gz')} | tar -xz -C app && bash app/install.sh`
		),
		way(
			'appimage',
			['App.AppImage'],
			file('App.AppImage'),
			'chmod +x App.AppImage && ./App.AppImage'
		),
		way('nix', [], 'https://git.test/tree/main/path/tools.build/nix', null, ['nixos', 'other-nix'])
	]);
	assert.equal(methods[0].distributions, METHODS[0].distributions);
	const rule = (id) =>
		`[data-distribution="${id}"] .methods>article:not([data-distributions~="${id}"]){display:none}`;
	assert.equal(
		distributionStyle([{ answers: ['a', 'b'] }, { answers: ['c'] }]),
		`<style>${rule('a')}${rule('b')}${rule('c')}</style>`
	);
});
