// tools/test/tools-codegen/helpers/feature-inventory-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Feature Inventory Projection Behaviour
 * DESCRIPTION:
 * Drives codegen-feature-inventory.cjs with fixture catalogues in a sandbox: the
 * inventory it publishes, the declarations it refuses and its freshness check.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/product/products.cjs');
const test = require('node:test');
const { sandbox } = require('./script-tree-icons.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/settings/codegen-feature-inventory.cjs`;

const mod = require(
	require('#paths').abs('tools.codegen', 'settings/codegen-feature-inventory.cjs')
);

const DOCS = repoPath('{ergoptia.docs}');

const HIDDEN = `${repoPath('{ergoptia.shared}')}/menu/data/hidden_row_reasons.json`;

// ===============================
// ===============================
// ======= 1/ Fixtures ===========
// ===============================
// ===============================

const locales = () => ({
	en: {
		'why.win': 'Windows only reason',
		'why.hidden': 'Hidden reason',
		'f.first': 'First feature',
		'sg_actions.a0': 'Action zero',
		'key_name.tab': 'Tab key',
		'menu.one': 'Menu one'
	},
	fr: {
		'why.win': 'Raison Windows',
		'why.hidden': 'Raison cachée',
		'f.first': 'Première',
		'sg_actions.a0': 'Action zéro',
		'key_name.tab': 'Touche Tab',
		'menu.one': 'Menu un'
	}
});

const ALL = ['ahk', 'hs', 'linux'];

function features() {
	const list = Array.from({ length: 300 }, (_, i) => ({
		path: `s.f${i}`,
		section: 's',
		family: 'toggle',
		platforms: ALL,
		description_key: `f.none${i}`
	}));
	list[0].description_key = 'f.first';
	list[1] = { ...list[1], platforms: ['ahk'], reason_key: 'why.win' };
	return list;
}

function actions() {
	const sg = {};
	for (let i = 0; i < 200; i++) sg[`a${i}`] = { platform: 'all' };
	sg.a1 = { platform: 'ahk,hs', reason_linux: 'why.win', equivalent_linux: ['a2', 'a3'] };
	return { sg_actions: sg, ax_actions: { z: { platform: 'all' } } };
}

const menu = () => ({
	version: 1,
	top: [
		{
			id: 'one',
			type: 'command',
			i18n: 'menu.one',
			platforms: ['ahk'],
			reason_key: 'why.win',
			unavailable: 'grey'
		},
		{ path: 'p.two', type: 'toggle', platforms: ['hs', 'linux'] },
		{ id: 'label', type: 'separator', platforms: ['ahk'] },
		{ id: 'everywhere', type: 'command', platforms: ALL },
		{ id: 'unrestricted', type: 'command' }
	]
});

const hidden = () => ({ 'top.p.two': 'why.hidden' });

const tapHolds = () => ({
	tap_hold: { catalog: { keys: [{ id: 'tab', ahk: 'SC00F', linux: 'KEY_TAB' }, { id: 'caps' }] } }
});

const layers = () => ({
	actions: { a0: { all: 'x' }, win: { windows: 'x', reason_key: 'why.win' } },
	modifiers: { m: { platforms: ['macos', 'linux'], reason_key: 'why.win' } }
});

const behaviors = () => [
	{
		path: 'undo.thing',
		labels: { en: 'Undo thing', fr: 'Annuler' },
		platforms: { windows: true, macos: false, linux: true },
		notes: { windows: { en: 'note w' }, macos: { en: 'note m' }, linux: { en: 'note l' } },
		evidence: {
			windows: [{ file: `${repoPath('{ergoptia.windows}')}/a.ahk`, symbol: 'Undo', sha256: 'aa' }],
			macos: [
				{ file: `${repoPath('{ergoptia.macos}')}/b.lua`, symbol: 'b1', sha256: 'bb' },
				{ file: `${repoPath('{ergoptia.macos}')}/c.lua`, symbol: 'c1', sha256: 'cc' }
			],
			linux: [{ file: `${repoPath('{ergoptia.linux}')}/d.lua`, symbol: 'd1', sha256: 'dd' }]
		}
	}
];

/** The arguments of render(), each rebuilt so a case can damage its own copy. */
const input = () => ({
	features: features(),
	locales: locales(),
	actions: actions(),
	menu: menu(),
	layers: layers(),
	tapHolds: tapHolds(),
	behaviors: behaviors(),
	hidden: hidden()
});

/** Makes a sandbox whose feature model and behavior catalogue are fixtures. */
function inventorySandbox(onEnd) {
	const box = sandbox(onEnd, [
		SCRIPT,
		`${repoPath('{tools.lib}')}/host/derived-cache.cjs`,
		'.prettierrc'
	]);
	box.write(
		`${repoPath('{tools.build}')}/generators/build-features-manifest.js`,
		"module.exports = { loadFeatureModel: () => require('../../../model.json') };\n"
	);
	box.write(
		`${repoPath('{tools.lib}')}/features/behavior-capabilities.cjs`,
		"module.exports = { loadBehaviors: () => require('../../../behaviors.json') };\n"
	);
	return box;
}

const shared = inventorySandbox((cleanup) => test.after(cleanup));

const sourcesOf = (i) => [
	i.features,
	i.locales,
	i.actions,
	i.menu,
	i.layers,
	i.tapHolds,
	i.behaviors,
	i.hidden
];

const renderOf = (i) => mod.render(...sourcesOf(i));

let cached;

const rendered = () => (cached ||= renderOf(input()));

/** The rows of every catalogue, as the site's content reads them. */
const projected = () => mod.project(...sourcesOf(input()));

// ======================================
// ======================================
// ======= 2/ Refused declarations ======
// ======================================
// ======================================

const REFUSALS = [
	['fewer than 300 features', (i) => i.features.pop(), /unexpectedly small/],
	['a duplicate path', (i) => (i.features[5].path = 's.f4'), /Duplicate path: s\.f4/],
	['no platform', (i) => (i.features[5].platforms = []), /Invalid platforms: s\.f5/],
	['an unknown platform', (i) => (i.features[5].platforms = ['bsd']), /Invalid platforms: s\.f5/],
	['a restriction without reason', (i) => delete i.features[1].reason_key, /reason: s\.f1/],
	[
		// A key of its own: the actions, checked first, share `why.win`.
		'a reason missing in English',
		(i) => {
			i.locales.fr['why.french_only'] = 'Raison';
			i.features[1].reason_key = 'why.french_only';
		},
		/reason: s\.f1/
	],
	['a reason missing in French', (i) => delete i.locales.fr['why.win'], /reason: s\.f1/],
	[
		'an unknown action platform',
		(i) => (i.actions.sg_actions.a2.platform = 'ahk,bsd'),
		/Invalid action platforms: a2/
	],
	[
		'a restricted action without reason',
		(i) => delete i.actions.sg_actions.a1.reason_linux,
		/Missing action reason: a1 linux/
	],
	[
		'an untranslated action reason',
		(i) => (i.actions.sg_actions.a1.reason_linux = 'why.none'),
		/Missing action reason: a1 linux/
	],
	[
		'a layer entry on no system',
		(i) => (i.layers.modifiers.m.platforms = []),
		/Invalid layer platforms: modifiers\.m/
	],
	[
		'a layer entry on an unknown system',
		(i) => (i.layers.modifiers.m.platforms = ['bsd']),
		/Invalid layer platforms: modifiers\.m/
	],
	[
		'a restricted layer entry without reason',
		(i) => delete i.layers.actions.win.reason_key,
		/Missing layer reason: actions\.win/
	],
	[
		'an untranslated layer reason',
		(i) => (i.layers.actions.win.reason_key = 'why.none'),
		/Missing layer reason: actions\.win/
	],
	[
		'too few actions',
		(i) => {
			delete i.actions.sg_actions.a199;
			delete i.actions.ax_actions.z;
			i.layers = {};
		},
		/Action inventory unexpectedly small/
	],
	[
		'an unknown menu platform',
		(i) => (i.menu.top[0].platforms = ['bsd']),
		/Invalid menu platforms: top/
	],
	[
		'a menu restriction without reason',
		(i) => delete i.menu.top[0].reason_key,
		/no translated reason: top\.one/
	],
	[
		'a menu reason missing in French',
		(i) => delete i.locales.fr['why.hidden'],
		/no translated reason: top\.p\.two/
	],
	[
		'a restricted menu entry without identity',
		(i) => {
			delete i.menu.top[0].id;
		},
		/no identity: top/
	],
	[
		'a stale hidden-row reason',
		(i) => (i.hidden['top.gone'] = 'why.hidden'),
		/Stale hidden-row reason: top\.gone/
	],
	[
		'a menu without restriction',
		(i) => {
			i.menu = { top: [] };
			i.hidden = {};
		},
		/menu inventory unexpectedly empty/
	]
];

module.exports = {
	shared,
	SCRIPT,
	DOCS,
	HIDDEN,
	ALL,
	behaviors,
	input,
	inventorySandbox,
	renderOf,
	rendered,
	projected,
	REFUSALS
};
