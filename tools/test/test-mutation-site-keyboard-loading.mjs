// tools/test/test-mutation-site-keyboard-loading.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Loading
 * DESCRIPTION:
 * What siteKeyboard.js fetches and what it makes of it: the locale and its
 * labels, the Unicode names, the layout registry, the archived and reference
 * layouts, the tap-hold defaults, the hotstring files and the navigation layer.
 *
 * FEATURES & RATIONALE:
 * 1. The two manifests are written here, so a URL or a product name can only
 *    come from them; the server is a map of URLs that records each request.
 * 2. Each case reads a fresh copy of the module, whose caches start empty.
 * 3. An error answer carries a valid body, so only the status can refuse it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { parseKeylayout } from '@ergopti/keyviz';

import { load, mockImport, run, test } from './support/site-lib-loader.mjs';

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
const PRODUCTS = {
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

const REGISTRY = '/site/pub/registry';
const SHARED = '/site/pub/uikit';
const LOCALE = `${SHARED}/core/i18n/data/locales/fr.json`;
const TAP_HOLD = `${SHARED}/tap_hold/data/defaults.toml`;
const NAV = `${SHARED}/layouts/data/layers.recommended.toml`;

/** A copy of the module with empty caches. */
const fresh = () => load('keyboard/siteKeyboard.js', { fresh: true });

/**
 * Serves `files` to fetch.
 * @param {Object<string, string|{status: number, body: string}>} files - Body by URL.
 * @returns {string[]} The URLs asked for, in order.
 */
function serve(files) {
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
const keylayout = (name) => `<?xml version="1.1" encoding="UTF-8"?>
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
const iso = (name) => parseKeylayout(keylayout(name), { convention: 'iso' });
const ansi = (name) => parseKeylayout(keylayout(name), { convention: 'ansi' });

test('the fixture layout reads differently in each numbering', () => {
	assert.notDeepEqual(iso('x').keys, ansi('x').keys);
});

// ===============================
// ======= 1/ Locale =============
// ===============================

test('the locale is fetched once and its product names are filled', async () => {
	const site = await fresh();
	const asked = serve({
		[LOCALE]: JSON.stringify({
			both: '{@app}, {@app} et {@layout_plus2}',
			other: '{@App} {@2x} {app} {@}',
			number: 4,
			list: ['{@app}']
		})
	});
	const [first, second] = await Promise.all([site.loadKeyboardLocale(), site.loadKeyboardLocale()]);
	assert.deepEqual(first, {
		both: 'Appli, Appli et Dispo+',
		other: '{@App} {@2x} {app} {@}',
		number: 4,
		list: ['{@app}']
	});
	assert.equal(second, first);
	assert.deepEqual(asked, [LOCALE]);
});

test('a locale that did not load is refused with its status', async () => {
	const site = await fresh();
	serve({ [LOCALE]: { status: 503, body: '{}' } });
	await assert.rejects(site.loadKeyboardLocale(), { message: 'The keyboard locale: HTTP 503' });
});

test('an unknown product placeholder is refused', async () => {
	const site = await fresh();
	serve({ [LOCALE]: '{"a":"Un {@ghost_1}"}' });
	await assert.rejects(site.loadKeyboardLocale(), {
		message: 'Unknown product placeholder {@ghost_1}'
	});
});

test('a placeholder that names no product text is refused', async () => {
	const kept = PRODUCTS.text_placeholders;
	try {
		for (const ref of ['ghost.display', 'hollow.display', 'app.missing', 'app.size']) {
			PRODUCTS.text_placeholders = { app: ref };
			const site = await fresh();
			serve({ [LOCALE]: '{}' });
			await assert.rejects(site.loadKeyboardLocale(), {
				message: `products.json: ${ref} is not a name`
			});
		}
	} finally {
		PRODUCTS.text_placeholders = kept;
	}
});

/** The label of each single word, by the end of its locale key. */
const WORDS = {
	finger: 'finger_label',
	deadKey: 'dead_key',
	deadKeyOpen: 'dead_key_open',
	deadKeyClosed: 'dead_key_closed',
	empty: 'empty',
	key: 'key',
	tap: 'tap',
	hold: 'hold',
	keyboard: 'keyboard',
	instructions: 'instructions',
	tableView: 'table_view',
	tableCaption: 'table_caption',
	tableDeadCaption: 'table_dead_caption',
	terminator: 'terminator',
	allLayers: 'all_layers',
	deadKeyChoice: 'dead_key_choice',
	layerSelector: 'layer_selector',
	geometrySelector: 'geometry_selector',
	exportSvg: 'export_svg',
	exportPng: 'export_png',
	legendTitle: 'legend_title',
	legendToggle: 'legend_toggle',
	legendSlots: 'legend_slots',
	legendDead: 'legend_dead',
	legendEmpty: 'legend_empty',
	legendSpace: 'legend_space',
	fingersTitle: 'fingers_title',
	deadPanel: 'dead_panel',
	deadPanelClose: 'dead_panel_close',
	layerShown: 'layer_shown',
	frequencyTitle: 'frequency_title',
	frequencyLow: 'frequency_low',
	frequencyHigh: 'frequency_high'
};

test('the labels come from the keyviz entries of the locale', async () => {
	const site = await fresh();
	const locale = {
		...Object.fromEntries(Object.values(WORDS).map((key) => [`keyviz.${key}`, `mot ${key}`])),
		'keyviz.layer.base': 'Normale',
		'keyviz.layer.shift': 'Maj',
		'keyviz.legend.tab': 'Tabulation',
		'keyviz.hand.left': 'Gauche',
		'keyviz.finger.index': 'Index',
		'other.keyviz.layer.': 'Ailleurs'
	};
	assert.deepEqual(site.keyboardLabels(locale), {
		...Object.fromEntries(Object.entries(WORDS).map(([label, key]) => [label, `mot ${key}`])),
		layers: { base: 'Normale', shift: 'Maj' },
		legends: { tab: 'Tabulation' },
		hands: { left: 'Gauche' },
		fingers: { index: 'Index' }
	});
	const { 'keyviz.tap': tap, ...others } = locale;
	assert.equal(tap, 'mot tap');
	assert.throws(() => site.keyboardLabels(others), { message: 'The locale has no keyviz.tap' });
});

// ======================================
// ======= 2/ Character names ===========
// ======================================

/** Installs a page whose head records what is added to it. */
function installPage() {
	const added = [];
	globalThis.window = {};
	globalThis.document = {
		createElement: (tag) => ({ tag }),
		head: { append: (...nodes) => added.push(...nodes) }
	};
	return added;
}

test('a character is named by the names table, loaded once and only when ready', async () => {
	const site = await fresh();
	const added = installPage();
	const first = site.characterName('é');
	const second = site.characterName('\u{1F600}!');
	assert.equal(added.length, 1);
	assert.equal(added[0].tag, 'script');
	assert.equal(added[0].src, `${SHARED}/ui/layout_editor/unicode_names.js`);
	let ready = false;
	window.UnicodeNames = {
		ensure: async () => {
			await null;
			ready = true;
		},
		nameOf: (code) => `${ready ? 'nom' : 'trop tôt'} ${code.toString(16)}`
	};
	added[0].onload();
	assert.deepEqual(await Promise.all([first, second]), ['nom e9', 'nom 1f600']);
	assert.equal(await site.characterName('a'), 'nom 61');
	assert.equal(added.length, 1);
});

test('names that did not load are refused', async () => {
	const site = await fresh();
	const added = installPage();
	const name = site.characterName('a');
	added[0].onerror();
	await assert.rejects(name, { message: 'The Unicode names did not load' });
});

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

/** The registry's entries: Ergopti with its plus variant, and another layout. */
const ENTRIES = [
	{
		id: 'ergopti',
		name: 'Ergopti',
		version: '2.2.4',
		file: 'packs/ergopti/ergopti.keylayout',
		geometry: 'iso',
		keycode_convention: 'ansi',
		variants: ['not_listed', 'ergopti_ansi', 'ergopti_plus']
	},
	{ id: 'ergopti_ansi', file: 'packs/ansi/ansi.keylayout', geometry: 'ansi' },
	{
		id: 'ergopti_plus',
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

await run('site keyboard loading');
