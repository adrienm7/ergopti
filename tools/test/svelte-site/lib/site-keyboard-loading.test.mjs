// tools/test/svelte-site/lib/site-keyboard-loading.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Loading
 * DESCRIPTION:
 * What siteKeyboard.js fetches for its words and what it makes of it: the
 * locale and its labels, and the Unicode names. Each case reads a fresh copy of
 * the module, whose caches start empty.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';
import {
	PRODUCTS,
	SHARED,
	LOCALE,
	fresh,
	serve,
	iso,
	ansi
} from '../support/site-keyboard-loading-fixture.mjs';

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

await run('site keyboard loading');
