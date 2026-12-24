// tools/test/svelte-site/lib/site-keyboard-loading-layouts.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Loading Layouts
 * DESCRIPTION:
 * What siteKeyboard.js fetches to draw a layout: the layout registry, the
 * archived and reference layouts, the tap-hold defaults, the hotstring files and
 * the navigation layer. An error answer carries a valid body, so only the status
 * can refuse it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';
import {
	REGISTRY,
	LOCALE,
	TAP_HOLD,
	NAV,
	fresh,
	serve,
	keylayout,
	iso,
	ansi
} from '../support/site-keyboard-loading-fixture.mjs';
import products from '../../../lib/products.cjs';

// =====================================
// ======= 3/ Layout models ============
// =====================================

test('a reference layout is read in the ISO numbering, once per file', async () => {
	const site = await fresh();
	const url = '/site/pub/reference/azerty.keylayout';
	const other = '/site/pub/reference/bepo.keylayout';
	const asked = serve({ [url]: keylayout('AZERTY'), [other]: keylayout('BEPO') });
	const first = await site.loadReferenceModel('azerty');
	assert.deepEqual(first, iso('AZERTY'));
	assert.equal(await site.loadReferenceModel('azerty'), first);
	assert.deepEqual(await site.loadReferenceModel('bepo'), iso('BEPO'));
	assert.deepEqual(asked, [url, other]);
});

test('a layout that did not load is refused with its path and status', async () => {
	const site = await fresh();
	serve({ '/site/pub/reference/x.keylayout': { status: 404, body: keylayout('X') } });
	await assert.rejects(site.loadReferenceModel('x'), {
		message: 'pub/reference/x.keylayout: HTTP 404'
	});
});

/** The id of the layout's plus variant. */
const PLUS_ID = `${products.name('layout', 'slug')}_plus`;

/** The registry's entries: Ergopti with its plus variant, and another layout. */
const ENTRIES = [
	{
		id: 'ergopti',
		name: 'Ergopti',
		version: '2.2.4',
		file: 'packs/ergopti/ergopti.keylayout',
		geometry: 'iso',
		keycode_convention: 'ansi',
		variants: ['not_listed', 'ergopti_ansi', PLUS_ID]
	},
	{ id: 'ergopti_ansi', file: 'packs/ansi/ansi.keylayout', geometry: 'ansi' },
	{
		id: PLUS_ID,
		file: 'packs/plus/plus.keylayout',
		geometry: 'iso',
		keycode_convention: 'iso'
	},
	{ id: 'bepo', name: 'Bépo', file: 'packs/bepo.keylayout', keycode_convention: 'ansi' }
];
const INDEX = `${REGISTRY}/index.json`;
const EXTENSION = `${REGISTRY}/packs/ergopti`;
const FILES = {
	[INDEX]: JSON.stringify({ layouts: ENTRIES }),
	[`${EXTENSION}/ergopti.keylayout`]: keylayout('Standard'),
	[`${REGISTRY}/packs/plus/plus.keylayout`]: keylayout('Plus'),
	[`${REGISTRY}/packs/bepo.keylayout`]: keylayout('Bepo'),
	[TAP_HOLD]: [
		'[hs_tap_hold]',
		'tab = { tap = "cut", hold = "alt" }',
		'[tap_hold.keys]',
		'alt_gr = { tap_action = "tab" }'
	].join('\n'),
	[`${EXTENSION}/manifest.toml`]: '[extension.hotstring_bindings]\nrolls = true\nsuffixes = true',
	[`${EXTENSION}/hotstrings/rolls.toml`]: '[[a]]\n",a" = { output = "ka" }',
	[`${EXTENSION}/hotstrings/suffixes.toml`]: '[[a]]\n"àa" = { output = "aise" }'
};
const nothingPlus = { plus: null, tapHold: null, hotstrings: null };

test('the current Ergopti comes with its plus variant, tap-hold keys and hotstrings', async () => {
	const site = await fresh();
	const asked = serve(FILES);
	const models = await site.loadLayoutModels('2.2', 'ergopti');
	assert.deepEqual(models, {
		name: 'Ergopti v2.2',
		standard: ansi('Standard'),
		plus: iso('Plus'),
		tapHold: {
			apple_iso: { Tab: { hold: 'option', tap: 'cut' } },
			ergodox: { R_T4: { tap: 'tab' } }
		},
		hotstrings: {
			comma: { KeyA: { symbol: 'ka', name: 'ka' } },
			suffixes_a: { KeyA: { symbol: 'aise', name: 'aise' } }
		}
	});
	const expected = Object.keys(FILES).filter((url) => !url.includes('bepo'));
	assert.deepEqual([...asked].sort(), expected.sort());
	// Asked again, nothing is fetched twice.
	const again = await site.loadLayoutModels('2.2', 'ergopti');
	for (const part of ['standard', 'plus', 'tapHold', 'hotstrings'])
		assert.equal(again[part], models[part], part);
	assert.equal(asked.length, expected.length);
});

test('a layout without a plus variant of its geometry is drawn alone', async () => {
	const site = await fresh();
	const [ergopti, ...others] = ENTRIES;
	const layouts = [{ ...ergopti, variants: ['ergopti_ansi'] }, ...others];
	const asked = serve({ ...FILES, [INDEX]: JSON.stringify({ layouts }) });
	assert.deepEqual(await site.loadLayoutModels('2.2', 'ergopti'), {
		name: 'Ergopti v2.2',
		standard: ansi('Standard'),
		...nothingPlus
	});
	assert.deepEqual(asked, [INDEX, `${EXTENSION}/ergopti.keylayout`]);
});

test('another layout is the registry one, whatever the Ergopti version', async () => {
	for (const version of ['2.2', '2.1']) {
		const site = await fresh();
		const asked = serve(FILES);
		assert.deepEqual(await site.loadLayoutModels(version, 'bepo'), {
			name: 'Bépo',
			standard: ansi('Bepo'),
			...nothingPlus
		});
		assert.deepEqual(asked, [INDEX, `${REGISTRY}/packs/bepo.keylayout`]);
	}
});

test('an archived version is its frozen file, in the ISO numbering', async () => {
	const archived = {
		2.1: 'Ergopti_v2.1.3.keylayout',
		'2.0': 'Ergopti_v2.0.2.keylayout',
		1.1: 'Ergopti_v1.1.3.keylayout'
	};
	for (const [version, file] of Object.entries(archived)) {
		const site = await fresh();
		const url = `/site/pub/archive/${file}`;
		const asked = serve({ ...FILES, [url]: keylayout(`Old ${version}`) });
		assert.deepEqual(await site.loadLayoutModels(version, 'ergopti'), {
			name: `Ergopti v${version}`,
			standard: iso(`Old ${version}`),
			...nothingPlus
		});
		assert.deepEqual(asked, [INDEX, url]);
	}
});

test('an unknown layout or version is refused', async () => {
	const site = await fresh();
	serve(FILES);
	await assert.rejects(site.loadLayoutModels('2.2', 'qwerty'), {
		message: 'No registry layout qwerty'
	});
	// 2.2.4 is a 2.2, not a 2.2.4.x nor the end of another version.
	for (const version of ['3.0', '2.', '2.4'])
		await assert.rejects(site.loadLayoutModels(version, 'ergopti'), {
			message: `Ergopti ${version} is neither archived nor the registry's 2.2.4`
		});
});

test('a registry, tap-hold or extension file that did not load is refused', async () => {
	const failures = [
		[INDEX, 'The layout registry: HTTP 500'],
		[TAP_HOLD, 'The tap-hold defaults: HTTP 500'],
		[`${EXTENSION}/manifest.toml`, "The layout extension's manifest.toml: HTTP 500"],
		[
			`${EXTENSION}/hotstrings/suffixes.toml`,
			"The layout extension's hotstrings/suffixes.toml: HTTP 500"
		]
	];
	for (const [url, message] of failures) {
		const site = await fresh();
		serve({ ...FILES, [url]: { status: 500, body: FILES[url] } });
		await assert.rejects(site.loadLayoutModels('2.2', 'ergopti'), { message });
	}
});

// =========================================
// ======= 4/ Navigation layer =============
// =========================================

test('the navigation tables merge the platform over the shared one', async () => {
	const { readNavLayer } = await fresh();
	const toml = [
		'"KeyZ" = "before_any_table"',
		'[_meta]',
		'"KeyY" = "not_a_layer"',
		'# [layers.nav.all]',
		'[layers.nav.all]',
		'',
		'  "KeyA" = "left"  ',
		'"KeyB"="right"',
		'"KeyC"   =   ""',
		'"Digit1" = "one two"',
		// Lines that only hold a table name or a pair are no table and no pair.
		'x [layers.nav.linux]',
		'x "KeyD" = "up"',
		'"KeyE" = "up" x',
		'"Key-F" = "up"',
		'plain = "up"',
		'"KeyG" = "up"',
		'[layers.nav.macos]',
		'"KeyA" = "home"',
		'"F13" = "up"',
		'[layers.nav.windows]x',
		'"KeyH" = "up"',
		'[layers.nav.linux]',
		'"KeyI" = "end"',
		'[other]#',
		'"KeyJ" = "up"',
		'[layers.nav.linux2.sub]',
		'"KeyK" = "up"'
	].join('\n');
	const all = { KeyA: 'left', KeyB: 'right', KeyC: '', Digit1: 'one two', KeyG: 'up' };
	assert.deepEqual(readNavLayer(toml, 'macos'), { ...all, KeyA: 'home', F13: 'up' });
	assert.deepEqual(readNavLayer(toml, 'linux'), { ...all, KeyI: 'end' });
	assert.deepEqual(readNavLayer(toml, 'windows'), all);
	assert.throws(() => readNavLayer('[layers.nav.macos]\n"KeyA" = "home"', 'macos'), {
		message: 'The navigation preset has no [layers.nav.all] table'
	});
});

/** The locale entries the navigation labels read. */
const NAV_LOCALE = {
	'keyviz.layer.layer': 'Navigation',
	'keyviz.legend.command': 'Commande',
	'layer_actions.line_start': '⇤ Début de ligne',
	'sg_actions.line_start': 'Jamais lu',
	'sg_actions.copy': '⌘ C Copier tout',
	'layer_actions.only_symbols': '⇧ ⇤',
	'layer_actions.only_words': 'Annuler'
};
const NAV_TOML = [
	'[layers.nav.all]',
	'"KeyA" = "line_start"',
	'"KeyB" = "copy"',
	'"KeyC" = "only_symbols"',
	'"KeyD" = "only_words"',
	'"KeyE" = "keystroke:F2"',
	'"KeyF" = "keystroke:meta+KeyQ"',
	'"KeyG" = "keystroke:meta+meta+KeyW"',
	'"KeyH" = "keystroke:KeyR"',
	'[layers.nav.macos]',
	'"Digit1" = "repeat_count:4"',
	'[layers.nav.windows]',
	'"Digit1" = "repeat_count:5"'
].join('\n');
const NAV_MODEL = {
	keys: {
		KeyQ: { command: { kind: 'text', text: 'c' } },
		KeyW: { base: { kind: 'text', text: 'é' } },
		KeyR: { command: { kind: 'dead', state: 'circ' } }
	}
};
const same = (value) => ({ symbol: value, name: value });
const NAV_KEYS = {
	KeyA: { symbol: '⇤', name: '⇤ Début de ligne' },
	KeyB: { symbol: '⌘ C', name: '⌘ C Copier tout' },
	KeyC: same('⇧ ⇤'),
	KeyD: same('Annuler'),
	KeyE: same('F2'),
	KeyF: { symbol: '⌘ c', name: 'Commande + c' },
	KeyG: { symbol: '⌘ ⌘ KeyW', name: 'Commande + Commande + KeyW' },
	KeyH: same('KeyR')
};

test('the navigation layer is labelled once per board, with that board’s own keys', async () => {
	const site = await fresh();
	const asked = serve({ [NAV]: NAV_TOML, [LOCALE]: JSON.stringify(NAV_LOCALE) });
	const apple = await site.loadNavOverlay('apple_iso', NAV_MODEL);
	assert.deepEqual(apple, {
		name: 'Navigation',
		keys: { ...NAV_KEYS, Digit1: { symbol: '×4', name: 'Répéter 4 fois' } }
	});
	assert.deepEqual([...asked].sort(), [LOCALE, NAV].sort());
	assert.equal(await site.loadNavOverlay('apple_iso', NAV_MODEL), apple);
	assert.equal(asked.length, 2);
	assert.deepEqual(await site.loadNavOverlay('ergodox', NAV_MODEL), {
		name: 'Navigation',
		keys: { ...NAV_KEYS, Digit1: { symbol: '×5', name: 'Répéter 5 fois' } }
	});
});

test('a board, a modifier, an action or a layer name without words is refused', async () => {
	const site = await fresh();
	assert.throws(() => site.loadNavOverlay('corne', NAV_MODEL), {
		message: 'Unknown keyboard type corne'
	});
	const { 'keyviz.layer.layer': layerName, ...unnamed } = NAV_LOCALE;
	assert.equal(layerName, 'Navigation');
	const cases = [
		[
			'keystroke:ctrl+KeyQ',
			NAV_LOCALE,
			'The site cannot name the modifier ctrl of the keystroke ctrl+KeyQ'
		],
		['leap', NAV_LOCALE, 'No French label for the layer action leap'],
		['copy', unnamed, 'The locale has no keyviz.layer.layer']
	];
	for (const [action, locale, message] of cases) {
		const copy = await fresh();
		serve({
			[NAV]: `[layers.nav.all]\n"KeyA" = "${action}"`,
			[LOCALE]: JSON.stringify(locale)
		});
		await assert.rejects(copy.loadNavOverlay('ergodox', NAV_MODEL), { message });
	}
});

await run('site keyboard layout loading');
