// tools/test/svelte-site/static/site-static-state.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Page State Test
 * DESCRIPTION:
 * Behaviour of i18n.svelte.js and state.svelte.js, with the $state rune as the
 * plain object it holds: no component reads these values here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';
import names from '../support/site-names.cjs';

const ROUTES = pathToFileURL(repoPaths.abs('site.routes', names.APP_ROUTE) + path.sep);
const LANG_KEY = `${names.FORMER_SLUG}.lang`;
const OS_KEY = `${names.FORMER_SLUG}.osStyle`;
globalThis.$state = (value) => value;

const store = new Map();
let refuse = false;
const reads = [];
globalThis.localStorage = {
	getItem: (key) => {
		reads.push(key);
		if (refuse) throw new Error('refused');
		return store.get(key) ?? null;
	},
	setItem: (key, value) => {
		if (refuse) throw new Error('refused');
		store.set(key, value);
	}
};
/** Give the page a browser, or none. */
const browser = (value) =>
	Object.defineProperty(globalThis, 'navigator', { value, configurable: true, writable: true });

// i18n

const { AVAILABLE_LANGS, i18n, t, localized, setLang, restoreLang } = await import(
	new URL('i18n.svelte.js', ROUTES).href
);
const english = (await import(new URL('locales/en.js', ROUTES).href)).default;
const [source, translation] = Object.entries(english).find(
	([fr, en]) => fr !== en && !fr.includes('{')
);

assert.deepEqual(AVAILABLE_LANGS, [
	{ code: 'fr', label: 'FR' },
	{ code: 'en', label: 'EN' }
]);
assert.equal(i18n.lang, 'fr');
assert.equal(t(source), source);
assert.equal(t('a {n} b {n} {m}', { n: 3, m: 'x' }), 'a 3 b 3 x');
assert.equal(localized('Oui', 'Yes'), 'Oui');

setLang('en');
assert.equal(i18n.lang, 'en');
assert.equal(store.get(LANG_KEY), 'en');
assert.equal(t(source), translation);
assert.equal(t('Jamais traduit {n}', { n: 1 }), 'Jamais traduit 1');
assert.equal(localized('Oui', 'Yes'), 'Yes');
assert.equal(localized('Oui'), 'Oui');
assert.equal(localized('Oui', ''), 'Oui');

// A language without a dictionary shows the French.
i18n.lang = 'de';
assert.equal(t(source), source);
assert.equal(localized('Oui', 'Yes'), 'Oui');

setLang('de');
assert.equal(i18n.lang, 'fr');
assert.equal(store.get(LANG_KEY), 'fr');
refuse = true;
setLang('en');
assert.equal(i18n.lang, 'en');
refuse = false;

/** The language restored for a kept choice and a browser. */
const restored = (kept, navigator) => {
	store.clear();
	if (kept !== undefined) store.set(LANG_KEY, kept);
	browser(navigator);
	i18n.lang = 'untouched';
	restoreLang();
	return i18n.lang;
};
assert.equal(restored('en', { language: 'fr-FR' }), 'en');
assert.equal(restored('fr', { language: 'en-US' }), 'fr');
assert.equal(restored('de', { language: 'EN-US' }), 'en');
assert.equal(restored(undefined, { language: 'en' }), 'en');
assert.equal(restored(undefined, { language: 'de-DE' }), 'fr');
assert.equal(restored(undefined, {}), 'fr');
assert.equal(restored(undefined, undefined), 'fr');
refuse = true;
assert.equal(restored('fr', { language: 'en-GB' }), 'en');
refuse = false;

// OS choice

const { ui, restoreOS } = await import(new URL('state.svelte.js', ROUTES).href);
assert.deepEqual(ui, { osStyle: 'windows', release: null, repo: null });

/** The chrome style restored for a kept choice and a user agent. */
const system = (kept, navigator) => {
	store.clear();
	if (kept !== undefined) store.set(OS_KEY, kept);
	browser(navigator);
	ui.osStyle = 'untouched';
	restoreOS();
	return ui.osStyle;
};
const mac = { userAgent: 'Mozilla/5.0 (Macintosh; Intel Mac OS X)' };
const linux = { userAgent: 'Mozilla/5.0 (X11; Linux x86_64)' };
const windows = { userAgent: 'Mozilla/5.0 (Windows NT 10.0)' };
for (const kept of ['macos', 'windows', 'linux']) {
	assert.equal(system(kept, kept === 'linux' ? mac : linux), kept);
}
assert.equal(system('beos', mac), 'macos');
assert.equal(system(undefined, linux), 'linux');
assert.equal(system(undefined, windows), 'windows');
assert.equal(system(undefined, { userAgent: 'MAC' }), 'macos');
assert.equal(system(undefined, { userAgent: 'LINUX' }), 'linux');
assert.equal(system(undefined, { userAgent: 'mac on WINDOWS' }), 'windows');
assert.equal(system(undefined, { userAgent: 'Linux; ANDROID 14' }), 'windows');
assert.equal(system(undefined, {}), 'windows');
assert.equal(system(undefined, undefined), 'windows');
refuse = true;
assert.equal(system('windows', mac), 'macos');
refuse = false;
assert.ok(reads.includes(OS_KEY));

console.log('[OK] passed');
