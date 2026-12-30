// tools/test/test-site-preferences.cjs

/**
 * ==============================================================================
 * MODULE: Site Preferences Gate
 * DESCRIPTION:
 * The inline script of the new pages' head restores what the site keeps, under
 * the key a11y_prefs.js really uses, and leaves a page alone when storage is
 * empty, damaged or refused. The visit counter is one setting: while it is
 * empty no page has its script and the content policy names no counter. The
 * privacy page lists every key the site keeps in the browser, and no other.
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

const load = (file) => import(pathToFileURL(file).href);
const siteModule = (file) => load(path.join(repoPaths.abs('site.lib'), 'js', file));
const seoModule = (file) => import(`#site-seo/lib/${file}`);

/** The root element's attributes after the head's script ran over a storage. */
function restored(script, getItem) {
	const attributes = {};
	const documentElement = {
		dataset: new Proxy(
			{},
			{
				set(_target, name, value) {
					attributes[`data-${name}`] = value;
					return true;
				}
			}
		),
		setAttribute: (name, value) => (attributes[name] = value)
	};
	const source = script.replace(/^<script>|<\/script>$/g, '');
	vm.runInNewContext(source, {
		document: { documentElement },
		localStorage: { getItem },
		navigator: { userAgent: '' },
		window: { matchMedia: () => ({ matches: false }) }
	});
	return attributes;
}

/** Where a11y_prefs.js keeps the settings, read from the running script. */
function ownerKey() {
	const window = { addEventListener() {}, localStorage: { getItem: () => null } };
	const documentElement = { removeAttribute() {}, setAttribute() {} };
	vm.runInNewContext(fs.readFileSync(repoPaths.abs('lab.ui', 'a11y_prefs.js'), 'utf8'), {
		window,
		document: { currentScript: null, documentElement }
	});
	return window.ErgoptiA11yPrefs.STORAGE_KEY;
}

async function checkEarlyScript() {
	const early = await siteModule('earlyPreferences.js');
	const { THEME_STORAGE_KEY } = await siteModule('frameTheme.js');
	assert.equal(early.READING_STORAGE_KEY, ownerKey(), 'one key for the reading settings');
	const script = early.earlyPreferencesScript();
	const kept = (theme, reading) =>
		restored(script, (key) => ({ [THEME_STORAGE_KEY]: theme, [ownerKey()]: reading })[key] ?? null);
	// A reader that names no system: test-site-downloads.cjs has the others.
	const ready = { 'data-script': '', 'data-system': '', 'data-distribution': '' };
	assert.deepEqual(kept('dark', '{"text":"150","align":"start"}'), {
		...ready,
		'data-theme': 'dark',
		'data-a11y-text': '150',
		'data-a11y-align': 'start'
	});
	assert.deepEqual(kept('system', null), ready, 'the system theme sets nothing');
	assert.deepEqual(kept('neon', '{'), ready, 'damaged values set nothing');
	const refuse = () => {
		throw new Error('storage refused');
	};
	assert.deepEqual(restored(script, refuse), ready, 'refused storage leaves the page as it is');
}

/** Every key the new pages keep has its line on the privacy page, in both languages, and no other has. */
function checkPrivacyList() {
	const listed = require(repoPaths.abs('site', 'content', 'legal', 'storage.json'));
	const folders = [
		repoPaths.abs('site', 'static', 'js'),
		repoPaths.abs('site.lib', 'js'),
		repoPaths.abs('site.lib', 'components', 'site'),
		repoPaths.abs('site.routes', '(site)')
	];
	const kept = new Set();
	for (const folder of folders)
		for (const name of fs.readdirSync(folder, { recursive: true })) {
			if (!/\.(?:js|svelte)$/.test(name)) continue;
			const source = fs.readFileSync(path.join(folder, name), 'utf8');
			for (const [, key] of source.matchAll(/\b\w*KEY = '([^']+)'/g))
				if (/Storage|STORAGE/.test(source)) kept.add(key);
			for (const [, argument] of source.matchAll(/(?:local|session)Storage\.setItem\(\s*([^,]+),/g))
				assert.match(argument, /KEY$/, `${name} keeps « ${argument} » under a named key`);
		}
	assert.deepEqual(
		listed.map(({ key }) => key).sort(),
		[...kept].sort(),
		'content/legal/storage.json lists what the site keeps in the browser'
	);
	for (const { key, en, fr } of listed) assert.ok(en && fr, `${key} has its line in each language`);
}

async function checkCounter() {
	const { validateConfig } = await seoModule('config.js');
	const { buildCsp } = await seoModule('csp.js');
	const { pageCounter } = await seoModule('statistics.js');
	const source = require('#site-seo/seo.config.json');
	const withCode = (code) =>
		validateConfig(
			{ ...source, statistics: { goatcounter_code: code } },
			{ products: products.manifest, paths: repoPaths.manifest }
		);

	const off = withCode('');
	assert.equal(pageCounter(off, ''), null, 'no code, no counter');
	assert.doesNotMatch(buildCsp(off), /goatcounter/, 'no code, nothing allowed');

	const on = withCode('site');
	assert.deepEqual(pageCounter(on, ''), {
		endpoint: 'https://site.goatcounter.com/count',
		origin: source.origin
	});
	assert.equal(pageCounter(on, '/dev'), null, 'the development site counts nothing');
	assert.match(buildCsp(on), /connect-src [^;]*https:\/\/site\.goatcounter\.com(?:;| )/);
	assert.doesNotMatch(buildCsp(on), /script-src [^;]*goatcounter/, 'its script stays our own');
	for (const code of ['a.b', 'a/b', '"', undefined])
		assert.throws(() => withCode(code), /goatcounter_code/, `refused: ${code}`);
}

async function main() {
	await checkEarlyScript();
	checkPrivacyList();
	await checkCounter();
	console.log('test-site-preferences: OK');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
