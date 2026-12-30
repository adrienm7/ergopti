// tools/test/mutation/tools/build/site-locale-packs.test.js

/**
 * ==============================================================================
 * MODULE: Lab Locale Packs Tests
 * DESCRIPTION:
 * The packs built from synthetic pages: which scripts are followed, which key
 * families each page keeps, the markup given the packs' folder and the refusal
 * of a page without its loader.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { load } = require('./lib/load-source.cjs');
const { fakeFs, fakePaths } = require('./lib/fake-tree.cjs');

const NAME = 'site/site-locale-packs.cjs';
const UI = '/repo/shared/ui';
const LOCALES = '/repo/shared/core/i18n/data/locales';
const PAGES = ['ergotype', 'layout_analysis', 'layout_editor', 'layout_optimizer', 'layout_try'];
const LOADER = '<script src="../i18n.js"></script>';

const CATALOGUE = Object.fromEntries(
	[
		'markup',
		'direct',
		'later',
		'double',
		'tick',
		'deep',
		'corpus',
		'quoted',
		'unnamed',
		'absent',
		'lookalike'
	].map((family) => [`${family}.title`, family.toUpperCase()])
);

/** The first page's markup and scripts, naming one family each. */
const ERGOTYPE = {
	[`${UI}/ergotype/index.html`]: [
		'<div data-k="markup.title"></div>',
		LOADER,
		'<script type="module" src="a.js"></script>',
		'<script defer src="gone.js"></script>',
		'<script src="data/corpus_fr_2.js"></script>',
		'<script src="corpus_a.json.js"></script>'
	].join('\n'),
	[`${UI}/i18n.js`]: '"unnamed" + "unnamed_x." + unnamed.title',
	[`${UI}/ergotype/a.js`]:
		'load(\'sub/b.js\'); t("direct.title"); t(\'quoted.title\'); load("sub/b.js"); load("nowhere.js")',
	// Named paths are resolved from the page's folder, and may loop back.
	[`${UI}/ergotype/sub/b.js`]: 't(`later.title`); x = [`c-1.js`, "data/corpus_fr_2.js", "a.js"]',
	[`${UI}/ergotype/c-1.js`]: 't("double.title"); load("../shared_x/d.js")',
	[`${UI}/shared_x/d.js`]: 't("tick.title"); load("mycorpus_a.js")',
	[`${UI}/ergotype/mycorpus_a.js`]: 't("deep.title")',
	[`${UI}/ergotype/data/corpus_fr_2.js`]: 't("corpus.title")',
	[`${UI}/ergotype/corpus_a.json.js`]: 't("lookalike.title")'
};

/**
 * Loads the module over synthetic pages.
 * @param {object} [files] Extra or replaced files.
 */
function packs(files = {}) {
	const others = Object.fromEntries(
		PAGES.slice(1).map((page) => [`${UI}/${page}/index.html`, `<head>\n\t\t${LOADER}`])
	);
	const fs = fakeFs({
		...others,
		[`${UI}/layout_try/index.html`]: `<script defer src="../i18n.js"></script>\n"direct."`,
		...ERGOTYPE,
		[`${LOCALES}/en.json`]: JSON.stringify(CATALOGUE),
		[`${LOCALES}/fr.json`]: JSON.stringify({ 'direct.title': 'D', 'only_fr.x': 'F' }),
		[`${LOCALES}/README.md`]: 'not json',
		[`${LOCALES}/en.json.bak`]: 'not json',
		...files
	});
	const loaded = load(NAME, {
		modules: {
			'node:fs': fs,
			'../../lib/paths.cjs': fakePaths,
			'../../lib/product/products.cjs': {
				fillCatalogue: (all) =>
					Object.fromEntries(Object.entries(all).map(([k, v]) => [k, `${v}!`]))
			}
		}
	});
	return { api: loaded.exports, fs };
}

const pack = (page, file) => `core/i18n/data/locales/pages/${page}/${file}`;

test('the framed pages are the five Lab pages', () => {
	const { api } = packs();
	assert.deepEqual([...api.LAB_PAGES], PAGES);
	assert.ok(Object.isFrozen(api.LAB_PAGES));
});

test('each page keeps the families its markup and scripts name', () => {
	const { api, fs } = packs();
	const out = api.localePacks();
	assert.deepEqual(
		[...out.keys()],
		PAGES.flatMap((page) => [pack(page, 'fr.json'), pack(page, 'en.json'), `ui/${page}/index.html`])
	);
	assert.deepEqual(JSON.parse(out.get(pack('ergotype', 'en.json'))), {
		'markup.title': 'MARKUP!',
		'direct.title': 'DIRECT!',
		'later.title': 'LATER!',
		'double.title': 'DOUBLE!',
		'tick.title': 'TICK!',
		'deep.title': 'DEEP!',
		'quoted.title': 'QUOTED!',
		'lookalike.title': 'LOOKALIKE!'
	});
	assert.equal(out.get(pack('ergotype', 'fr.json')), '{"direct.title":"D!"}');
	assert.equal(out.get(pack('layout_try', 'en.json')), '{"direct.title":"DIRECT!"}');
	assert.equal(out.get(pack('layout_editor', 'en.json')), '{}');
	assert.deepEqual(fs.ops, []);
});

test('the markup is given the pack folder just before its loader', () => {
	const out = packs().api.localePacks();
	const given = (page) =>
		`<script>window.__i18n_base = '../../core/i18n/data/locales/pages/${page}/';</script>\n\t\t`;
	assert.equal(
		out.get('ui/layout_editor/index.html'),
		`<head>\n\t\t${given('layout_editor')}${LOADER}`
	);
	assert.equal(
		out.get('ui/layout_try/index.html'),
		`${given('layout_try')}<script defer src="../i18n.js"></script>\n"direct."`
	);
});

test('a page that no longer loads i18n.js by that tag is refused', () => {
	const { api } = packs({
		[`${UI}/layout_editor/index.html`]: '<script src="i18n.js"></script>'
	});
	assert.throws(() => api.localePacks(), {
		message: 'site-locale-packs: layout_editor does not load i18n.js'
	});
});
