// tools/test/test-site-preferences.cjs

/**
 * ==============================================================================
 * MODULE: Site Preferences Gate
 * DESCRIPTION:
 * The inline script of the new pages' head restores what the site keeps, under
 * the key a11y_prefs.js really uses, and leaves a page alone when storage is
 * empty, damaged or refused. The visit counter is one setting: while it is
 * empty no page has its script and the content policy names no counter.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

const load = (file) => import(pathToFileURL(file).href);
const siteModule = (file) => load(path.join(repoPaths.abs('site.lib'), 'js', file));
const seoModule = (file) => load(path.join(repoPaths.REPO_ROOT, 'tools/site-seo/lib', file));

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
	vm.runInNewContext(source, { document: { documentElement }, localStorage: { getItem } });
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
	const ready = { 'data-script': '' };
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

async function checkCounter() {
	const { validateConfig } = await seoModule('config.js');
	const { buildCsp } = await seoModule('csp.js');
	const { statisticsEndpoint, statisticsScript } = await seoModule('statistics.js');
	const source = JSON.parse(
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, 'tools/site-seo/seo.config.json'), 'utf8')
	);
	const withCode = (code) =>
		validateConfig(
			{ ...source, statistics: { goatcounter_code: code } },
			{ products: products.manifest, paths: repoPaths.manifest }
		);

	const off = withCode('');
	assert.equal(statisticsEndpoint(off), null);
	assert.equal(statisticsScript(off, '/js/statistics.js'), '', 'no code, no script');
	assert.doesNotMatch(buildCsp(off), /goatcounter/, 'no code, nothing allowed');

	const on = withCode('site');
	assert.equal(
		statisticsScript(on, '/js/statistics.js'),
		'<script type="module" src="/js/statistics.js" data-endpoint="https://site.goatcounter.com/count"></script>'
	);
	assert.match(buildCsp(on), /connect-src [^;]*https:\/\/site\.goatcounter\.com(?:;| )/);
	assert.doesNotMatch(buildCsp(on), /script-src [^;]*goatcounter/, 'its script stays our own');
	for (const code of ['a.b', 'a/b', '"', undefined])
		assert.throws(() => withCode(code), /goatcounter_code/, `refused: ${code}`);
}

async function main() {
	await checkEarlyScript();
	await checkCounter();
	console.log('test-site-preferences: OK');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
