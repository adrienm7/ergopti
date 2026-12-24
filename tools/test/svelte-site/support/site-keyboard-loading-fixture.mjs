// tools/test/svelte-site/support/site-keyboard-loading-fixture.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard Loading Fixture
 * DESCRIPTION:
 * The two manifests, the server and the layout file siteKeyboard.js is loaded
 * against. The manifests are written here, so a URL or a product name can only
 * come from them; the server is a map of URLs that records each request.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { parseKeylayout } from '@ergopti/keyviz';

import { load, mockImport } from './site-lib-loader.mjs';

const PATHS = {
	roots: { files: 'repo/files' },
	anchors: {
		'layouts.registry': '{files}/registry',
		'layouts.reference': '{files}/reference',
		'layouts.macos_archive': '{files}/archive',
		// A folder whose name starts like the last one: only the last is dropped.
		'lab.ui': '{files}/uikit/ui'
	},
	public: [{ url: 'pub', from: 'files' }]
};
export const PRODUCTS = {
	text_placeholders: {
		_comment: 'A sentence. Not a reference.',
		app: 'app.display',
		layout_plus2: 'layout.display_plus'
	},
	products: {
		app: { current: { display: 'Appli', size: 3 } },
		layout: { current: { display_plus: 'Dispo+' } },
		hollow: {}
	}
};

globalThis.__products = PRODUCTS;
mockImport(
	'keyboard/siteKeyboard.js',
	'$app/paths',
	'export const asset = (file) => `/site/${file}`;'
);
mockImport(
	'keyboard/siteKeyboard.js',
	'#manifest/paths.json',
	`export default ${JSON.stringify(PATHS)};`
);
mockImport(
	'keyboard/siteKeyboard.js',
	'#manifest/products.json',
	'export default globalThis.__products;'
);

export const REGISTRY = '/site/pub/registry';
export const SHARED = '/site/pub/uikit';
export const LOCALE = `${SHARED}/core/i18n/data/locales/fr.json`;
export const TAP_HOLD = `${SHARED}/tap_hold/data/defaults.toml`;
export const NAV = `${SHARED}/layouts/data/layers.recommended.toml`;

/** A copy of the module with empty caches. */
export const fresh = () => load('keyboard/siteKeyboard.js', { fresh: true });

/**
 * Serves `files` to fetch.
 * @param {Object<string, string|{status: number, body: string}>} files - Body by URL.
 * @returns {string[]} The URLs asked for, in order.
 */
export function serve(files) {
	const asked = [];
	globalThis.fetch = async (url) => {
		asked.push(url);
		assert.ok(Object.hasOwn(files, url), `an unexpected request: ${url}`);
		const file = files[url];
		const { status, body } = typeof file === 'string' ? { status: 200, body: file } : file;
		return {
			ok: status === 200,
			status,
			text: async () => body,
			json: async () => JSON.parse(body)
		};
	};
	return asked;
}

/**
 * A .keylayout whose key codes 9 and 7 open the hotstrings, and whose codes 10
 * and 50 sit on another key in each numbering convention.
 * @param {string} name - The keyboard's name, which tells the files apart.
 */
export const keylayout = (name) => `<?xml version="1.1" encoding="UTF-8"?>
<keyboard group="126" id="-1" name="${name}" maxout="1">
	<layouts><layout first="0" last="0" mapSet="m" modifiers="mods"/></layouts>
	<modifierMap id="mods" defaultIndex="0">
		<keyMapSelect mapIndex="0"><modifier keys=""/></keyMapSelect>
	</modifierMap>
	<keyMapSet id="m"><keyMap index="0">
		<key code="9" output=","/><key code="7" output="à"/><key code="0" output="a"/>
		<key code="10" output="1"/><key code="50" output="2"/>
	</keyMap></keyMapSet>
</keyboard>`;
export const iso = (name) => parseKeylayout(keylayout(name), { convention: 'iso' });
export const ansi = (name) => parseKeylayout(keylayout(name), { convention: 'ansi' });
