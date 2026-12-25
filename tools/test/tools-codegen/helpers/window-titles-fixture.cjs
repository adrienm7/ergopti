// tools/test/tools-codegen/helpers/window-titles-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Window Titles Generator Behaviour
 * DESCRIPTION:
 * The generated title composers must behave identically on every host, keep
 * policy data as data (escaping), and refuse any declaration or translation
 * that would ship a broken caption. The Lua twin is executed with LuaJIT.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/product/products.cjs');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const generator = require('../../../codegen/menu/codegen-window-titles.cjs');
const { makeTree, runLua } = require('./script-tree-theme.cjs');

const POLICY = {
	prefix: 'Ergo',
	separator: ' - ',
	product_names: [PRODUCTS.products.lab.former[0].display, productName('lab', 'display')]
};

// =================================
// =================================
// ======= 1/ Presentations ========
// =================================
// =================================

const PAIR = { title_key: 'a.title', label_key: 'a.label', platforms: ['ahk', 'hs', 'linux'] };

const CONTEXT = { kind: 'contextual_title', title_key: 'a.context', platforms: ['hs'] };

const WINDOW = { kind: 'window_title', title_key: 'a.window', platforms: ['linux', 'ahk'] };

const sparse = () => {
	const list = ['ahk', 'hs'];
	delete list[0];
	return list;
};

/** Platform lists no presentation kind may accept. */
const badPlatforms = () => [
	'ahk',
	[],
	['ahk', 'ahk'],
	['ios'],
	sparse(),
	Object.assign(['ahk'], { extra: 1 }),
	['ahk', 'ios'],
	// A trailing hole leaves every index key in place; only the length differs.
	Object.assign(['hs'], { length: 2 }),
	// As many keys as the length, but one of them is not an index.
	Object.assign(sparse(), { extra: 1 })
];

/** A value carrying the right fields that is still not a plain object. */
const callable = (fields) => Object.assign(() => {}, fields);

// =================================
// =================================
// ======= 2/ Whole run ============
// =================================
// =================================

const I18N = `${repoPath('{i18n}')}/data`;

const CAPTIONS = {
	'a.title': 'T',
	'a.label': 'L',
	'a.context': 'C',
	'a.window': 'W',
	'n.title': 'N'
};

/** A temp root holding a manifest and two locales. */
function project(t, manifest, locales = { en: CAPTIONS, fr: CAPTIONS }, order) {
	const files = { [generator.SOURCE]: manifest };
	files[`${I18N}/locale_order.json`] = { order: order ?? Object.keys(locales) };
	for (const [code, strings] of Object.entries(locales))
		files[`${I18N}/locales/${code}.json`] = strings;
	return makeTree(t, { files });
}

const manifest = (extra = {}) => ({
	window_title: POLICY,
	apps: {
		app: {
			title_key: 'apps.app.title',
			presentations: { pair: PAIR, context: CONTEXT, window: WINDOW }
		}
	},
	native_presentations: {
		note: { kind: 'dialog', title_key: 'n.title', platforms: ['ahk'] }
	},
	...extra
});

module.exports = {
	POLICY,
	PAIR,
	CONTEXT,
	WINDOW,
	badPlatforms,
	callable,
	CAPTIONS,
	project,
	manifest
};
