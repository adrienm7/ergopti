// tools/test/test-site-downloads.cjs

/**
 * ==============================================================================
 * MODULE: Site Downloads Gate
 * DESCRIPTION:
 * The download offered first is the one of the visitor's computer, and never a
 * wrong one: a table of real browsers gives the system each must be taken for.
 * The Linux page names files a release really publishes and lots that CI really
 * runs, and asks about each distribution once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');

const GITHUB = path.resolve(__dirname, '../..', '.github');
const GECKO = 'Gecko/20100101 Firefox/140.0';
const BLINK = 'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0';
const LINUX = `Mozilla/5.0 (X11; Linux x86_64) ${BLINK} Safari/537.36`;
const LINUX_FIREFOX = `Mozilla/5.0 (X11; Linux x86_64; rv:140.0) ${GECKO}`;
const WINDOWS = `Mozilla/5.0 (Windows NT 10.0; Win64; x64) ${BLINK} Safari/537.36`;
/** A screen made for fingers, and one that can be touched beside a touchpad. */
const FINGER = { maxTouchPoints: 5, pointer: 'coarse' };
const TOUCH_LAPTOP = { maxTouchPoints: 10, pointer: 'fine' };
const SAFARI = 'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0';
const MAC = `Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) ${SAFARI} Safari/605.1.15`;

/** Each browser, the system it is on, its distribution when it names one, then its screen and its other words. */
const BROWSERS = [
	[
		'Chrome on Windows',
		`Mozilla/5.0 (Windows NT 10.0; Win64; x64) ${BLINK} Safari/537.36`,
		'windows'
	],
	[
		'Edge on Windows',
		`Mozilla/5.0 (Windows NT 10.0; Win64; x64) ${BLINK} Safari/537.36 Edg/145.0.0.0`,
		'windows'
	],
	['Firefox on Windows', `Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) ${GECKO}`, 'windows'],
	['Safari on a Mac', MAC, 'macos', '', { maxTouchPoints: 0 }],
	[
		'Chrome on a Mac',
		`Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) ${BLINK} Safari/537.36`,
		'macos'
	],
	['Firefox on a Mac', `Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:140.0) ${GECKO}`, 'macos'],
	['Safari on an iPad, which says it is a Mac', MAC, 'ios', '', FINGER],
	['Safari on an iPad with a trackpad', MAC, 'ios', '', { maxTouchPoints: 5, pointer: 'fine' }],
	[
		'Safari on an iPad, asking for the mobile site',
		`Mozilla/5.0 (iPad; CPU OS 18_0 like Mac OS X) ${SAFARI} Mobile/15E148 Safari/604.1`,
		'ios',
		'',
		FINGER
	],
	[
		'Chrome on an iPhone',
		'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/145.0.0.0 Mobile/15E148 Safari/604.1',
		'ios',
		'',
		FINGER
	],
	[
		'Safari on an iPhone',
		`Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) ${SAFARI} Mobile/15E148 Safari/604.1`,
		'ios'
	],
	[
		'Chrome on Android',
		`Mozilla/5.0 (Linux; Android 10; K) ${BLINK} Mobile Safari/537.36`,
		'android'
	],
	[
		'Chrome on an Android tablet',
		`Mozilla/5.0 (Linux; Android 10; K) ${BLINK} Safari/537.36`,
		'android'
	],
	[
		'Firefox on Android',
		'Mozilla/5.0 (Android 15; Mobile; rv:140.0) Gecko/140.0 Firefox/140.0',
		'android'
	],
	[
		'Samsung Internet on an Android tablet',
		'Mozilla/5.0 (Linux; Android 14; SAMSUNG SM-X710) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/28.0 Chrome/130.0.0.0 Safari/537.36',
		'android',
		'',
		FINGER
	],
	[
		'Chrome on an Android tablet, asking for the desktop site',
		LINUX,
		'android',
		'',
		{
			...FINGER,
			platform: 'Linux armv81',
			userAgentData: { mobile: false, platform: 'Linux' }
		}
	],
	[
		'The same with a mouse, whose pointer comes first',
		LINUX,
		'android',
		'',
		{ maxTouchPoints: 5, pointer: 'fine', platform: 'Linux armv81' }
	],
	[
		'Firefox on an Android tablet, asking for the desktop site',
		LINUX_FIREFOX,
		'android',
		'',
		{ ...FINGER, platform: 'Linux aarch64' }
	],
	[
		'Firefox on an Android tablet with a keyboard, whose pointer comes first',
		LINUX_FIREFOX,
		'android',
		'',
		{ maxTouchPoints: 5, pointer: 'fine', platform: 'Linux aarch64' }
	],
	[
		'Firefox on a Linux laptop with a touch screen',
		LINUX_FIREFOX,
		'linux',
		'',
		{ ...TOUCH_LAPTOP, platform: 'Linux x86_64' }
	],
	[
		'Firefox on an ARM Linux laptop with a touch screen',
		LINUX_FIREFOX.replace('x86_64', 'aarch64'),
		'arm',
		'',
		{ ...TOUCH_LAPTOP, platform: 'Linux aarch64' }
	],
	[
		'Samsung Internet on an Android tablet, asking for the desktop site',
		'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) SamsungBrowser/28.0 Chrome/130.0.0.0 Safari/537.36',
		'android',
		'',
		{ ...FINGER, platform: 'Linux armv8l' }
	],
	['Chrome on Linux', LINUX, 'linux'],
	['Firefox on Linux', LINUX_FIREFOX, 'linux'],
	[
		'Chrome on a Linux laptop with a touch screen',
		LINUX,
		'linux',
		'',
		{ ...TOUCH_LAPTOP, platform: 'Linux x86_64' }
	],
	[
		'Firefox on a Linux laptop with a touch screen',
		LINUX_FIREFOX,
		'linux',
		'',
		{ ...TOUCH_LAPTOP, platform: 'Linux x86_64' }
	],
	[
		'Edge on a Windows laptop with a touch screen',
		`${WINDOWS} Edg/145.0.0.0`,
		'windows',
		'',
		TOUCH_LAPTOP
	],
	['Chrome on a Windows tablet', WINDOWS, 'windows', '', { ...FINGER, maxTouchPoints: 10 }],
	[
		'Firefox on a phone without the app',
		'Mozilla/5.0 (Mobile; Nokia_8110_4G; rv:48.0) Gecko/48.0 Firefox/48.0 KAIOS/2.5',
		'phone'
	],
	[
		'Firefox on Ubuntu',
		`Mozilla/5.0 (X11; Ubuntu; Linux x86_64; rv:140.0) ${GECKO}`,
		'linux',
		'ubuntu'
	],
	[
		'Firefox on Fedora',
		`Mozilla/5.0 (X11; Fedora; Linux x86_64; rv:140.0) ${GECKO}`,
		'linux',
		'fedora'
	],
	[
		'Firefox on Linux with an ARM processor',
		`Mozilla/5.0 (X11; Linux aarch64; rv:140.0) ${GECKO}`,
		'arm'
	],
	[
		'Chromium on a Raspberry Pi',
		`Mozilla/5.0 (X11; Linux x86_64) ${BLINK} Safari/537.36`,
		'arm',
		'',
		{ platform: 'Linux armv8l' }
	],
	['Chrome on a Chromebook', `Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) ${BLINK} Safari/537.36`, ''],
	[
		'Chrome on a Chromebook used as a tablet',
		`Mozilla/5.0 (X11; CrOS x86_64 14541.0.0) ${BLINK} Safari/537.36`,
		'',
		'',
		FINGER
	],
	['Firefox on FreeBSD', `Mozilla/5.0 (X11; FreeBSD amd64; rv:140.0) ${GECKO}`, ''],
	['A television', `Mozilla/5.0 (SMART-TV; Linux; Tizen 7.0) ${BLINK} Safari/537.36`, ''],
	['A reader that says nothing', '', '']
];

/** The two answers of the head's script, run as a page runs it. */
function told(script, { pointer = 'fine', ...navigator }) {
	const documentElement = { dataset: {}, setAttribute() {} };
	vm.runInNewContext(script.replace(/^<script>|<\/script>$/g, ''), {
		document: { documentElement },
		localStorage: { getItem: () => null },
		navigator,
		window: { matchMedia: (query) => ({ matches: query === `(pointer: ${pointer})` }) }
	});
	return documentElement.dataset;
}

async function checkBrowsers(table) {
	const module = (file) =>
		import(pathToFileURL(path.join(repoPaths.abs('site.lib'), 'js', file)).href);
	const { earlyPreferencesScript } = await module('earlyPreferences.js');
	const { VISITOR_SYSTEMS } = await module('visitorSystem.js');
	const script = earlyPreferencesScript();
	const asked = new Set(table.flatMap(({ distributions }) => distributions.map(({ id }) => id)));
	const met = new Set();
	for (const [who, userAgent, system, distribution = '', more = {}] of BROWSERS) {
		const answer = told(script, { userAgent, ...more });
		assert.deepEqual([answer.system, answer.distribution], [system, distribution], who);
		if (distribution) assert.ok(asked.has(distribution), `${distribution} is in the list`);
		if (system) met.add(system);
	}
	assert.deepEqual([...met].sort(), [...VISITOR_SYSTEMS].sort(), 'Every answer has its browser');
	const hinted = (platform) =>
		told(script, { userAgent: '', userAgentData: { mobile: true, platform } }).system;
	assert.equal(hinted('Android'), 'android', 'A browser that only gives hints');
	assert.equal(hinted('iOS'), 'ios', 'The same on iOS');
	assert.equal(hinted('Other'), 'phone', 'Another phone');
}

/** Every file of the table is attached to a release, every lot is one CI runs. */
function checkTable(table) {
	const release = fs.readFileSync(
		path.join(GITHUB, 'actions', 'publish-release', 'action.yml'),
		'utf8'
	);
	const { release_assets: assets } = require(
		repoPaths.abs('ergoptia.shared', 'updater/data/defaults.json')
	);
	const published = (name) => release.includes(name) || Object.values(assets).includes(name);
	const lots = require(path.join(GITHUB, 'linux-install-matrix.json'));
	const app = products.name('app', 'asset_stem');
	for (const { id, files, proof } of table) {
		for (const pattern of files) {
			const name = pattern.replace('{app}', app).replace('{archive}', app.toLowerCase());
			assert.ok(published(name), `${id}: a release publishes ${name}`);
		}
		for (const lot of proof) assert.ok(Object.hasOwn(lots, lot), `${id}: CI runs « ${lot} »`);
		assert.ok(files.length === 0 || proof.length > 0, `${id}: what is offered is tried`);
	}
	// The distributions named besides those of the lots are the images of their own check.
	const script = fs.readFileSync(
		repoPaths.abs('ergoptia.linux', 'tests/distro/run_deb_in_docker.sh'),
		'utf8'
	);
	const [, images] = /^IMAGES=\((.+)\)$/m.exec(script);
	assert.deepEqual(
		table.flatMap(({ images: named = [] }) => named),
		images.split(' '),
		'The page names the images CI installs the .deb on'
	);
	const ids = table.flatMap(({ distributions }) => distributions.map(({ id }) => id));
	assert.equal(new Set(ids).size, ids.length, 'A distribution has one way to install the app');
	assert.equal(
		table.filter(({ distributions }) => distributions.length === 0).length,
		1,
		'One way is for every other distribution'
	);
}

async function main() {
	const { methods } = require(repoPaths.abs('site', 'content/downloads/linux.json'));
	checkTable(methods);
	await checkBrowsers(methods);
	console.log(`site downloads: ${BROWSERS.length} browsers and ${methods.length} ways on Linux OK`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
