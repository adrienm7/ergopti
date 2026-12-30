// tools/test/test-mutation-metrics-controls-state.cjs

/**
 * ==============================================================================
 * MODULE: Dashboard Opening State, Finger Names and Pause Buckets
 * DESCRIPTION:
 * Runs the typing dashboard's state script alone: what a page that has just
 * opened holds, the text of a missing translation, the names of the fingers and
 * hands, the pause bucket a threshold reads and the travel distance explanation.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const script = (...segments) => fs.readFileSync(shared('ui', ...segments), 'utf8');

/**
 * The state script over the generated keycode table.
 * @param {object} [window] - The page's window before the script runs.
 */
function load(window = {}) {
	const context = vm.createContext({ window });
	const run = (code) => vm.runInContext(code, context);
	run(script('metrics_typing', '_generated', 'keycode_data.js'));
	run(script('metrics_typing', 'state.js'));
	return { context, window, run, get: (name) => plain(run(name)) };
}

// ====================================
// ====================================
// ======= 1/ A page just opened ======
// ====================================
// ====================================

{
	const page = load();
	const state = page.run('app_state');
	const empty_tables = 'c bg tg qg pg hx hp w sc sc_bg w_bg kc kc_physical'.split(' ');
	assert.deepEqual(Object.keys(state.data), empty_tables);
	for (const name of empty_tables) assert.deepEqual(plain(state.data[name]), {}, name);
	const expected = {
		// Nothing read yet.
		historical_cache: null,
		historical_serial: null,
		historical_cache_incomplete: false,
		today_live_data: null,
		today_partial_types: [],
		today_live_date: '',
		range_data_landed: false,
		// Nothing computed yet.
		time_series: {},
		hourly_series: {},
		minute5_series: {},
		average_wpm: 0,
		sfb_share: null,
		on_render: null,
		rendered_list: [],
		// Nothing selected yet: the first load selects every application.
		available_apps: [],
		app_selection_mode: 'uninitialized',
		did_apply_initial_reset: false,
		manifest_dates_sorted: [],
		hour_window: null,
		// The first view: characters, the most frequent first, no search.
		function_row: false,
		current_tab: 'c',
		sort_col: 'count',
		sort_asc: false,
		search_query: '',
		// No request is under way.
		loading_data: false,
		range_request_sequence: 0,
		active_range_request_id: 0,
		range_request_watchdog: null,
		range_request_show_loader: false,
		range_request_previous_table_html: null,
		range_request_selection: null,
		cache_reset_sequence: 0,
		active_cache_reset_id: 0,
		cache_reset_watchdog: null,
		cache_reset_pending_range: null,
		render_timer: null,
		live_update_timer: null
	};
	for (const [field, value] of Object.entries(expected))
		assert.deepEqual(plain(state[field]), value, field);
	assert.equal(page.run('app_state.selected_apps instanceof Set'), true);
	assert.equal(state.selected_apps.size, 0);
	assert.deepEqual(
		Object.keys(state).sort(),
		[...Object.keys(expected), 'data', 'selected_apps'].sort()
	);
	for (const chart of [
		'delegation_chart_instance',
		'wpm_chart_instance',
		'precision_chart_instance',
		'hs_sparkline_instance',
		'llm_sparkline_instance'
	])
		assert.equal(page.run(chart), null, `${chart}: nothing drawn yet`);
	assert.equal(page.run('auto_refresh_bound'), false);
	assert.equal(page.run('RANGE_REQUEST_WATCHDOG_MS'), 120_000, 'two minutes for a cold read');
	assert.deepEqual(page.get('APP_SELECTION_MODE'), {
		UNINITIALIZED: 'uninitialized',
		ALL: 'all',
		NONE: 'none',
		SUBSET: 'subset'
	});
	assert.equal(page.run('Object.isFrozen(APP_SELECTION_MODE)'), true);
	assert.equal(page.window._lua_request, null, 'no request waits for the host');
	assert.deepEqual(plain(page.window.metrics_manifest), {});
	assert.deepEqual(plain(page.window.app_icons), {});
	assert.deepEqual(plain(page.window.keycode_layout), {});
}
{
	// The macOS host writes its data before the scripts run: nothing is replaced.
	const injected = {
		metrics_manifest: { '2026-01-02': {} },
		app_icons: { Editor: 'icon' },
		keycode_layout: { 0: 'q' },
		_lua_request: 'stale'
	};
	const { window } = load({ ...injected });
	assert.equal(window.metrics_manifest, injected.metrics_manifest);
	assert.equal(window.app_icons, injected.app_icons);
	assert.equal(window.keycode_layout, injected.keycode_layout);
	assert.equal(window._lua_request, null, 'a request of the previous page is dropped');
}

// ===============================================
// ===============================================
// ======= 2/ Texts, fingers and hands ===========
// ===============================================
// ===============================================

{
	const page = load();
	const call = (code, value) => {
		page.context.value = value;
		return page.run(code);
	};
	const text = (key) => call('_t(value)', key);
	const finger = (id) => [
		call('finger_hand(value)', id),
		call('finger_hand_letter(value)', id),
		call('finger_bare_name(value)', id)
	];
	// Before the language arrives, the key itself is what can be read.
	assert.equal(text('ui_typing.title'), 'ui_typing.title');
	assert.deepEqual(finger('r_idx'), ['left', 'hand_l', 'r_idx']);
	page.window._i18n_strings = JSON.parse(
		fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'fr.json'), 'utf8')
	);
	assert.equal(text('key_name.space'), page.window._i18n_strings['key_name.space']);
	assert.equal(text('no.such.key'), 'no.such.key');
	assert.equal(call('_finger_label(value)', 'nobody'), 'nobody');
	// The ids are mirrored: l_* types the physical right columns.
	assert.deepEqual(finger('r_idx'), ['left', 'G', 'Index']);
	assert.deepEqual(finger('l_pinky'), ['right', 'D', 'Auriculaire']);
	assert.deepEqual(finger('r_thumb'), ['left', 'G', 'Pouce']);
	page.window._i18n_strings = {
		'ui_typing.finger.hand_l': 'L',
		'ui_typing.finger.hand_r': 'R',
		'ui_typing.finger.r_mid': 'Middle L',
		'ui_typing.finger.l_mid': 'Right middle'
	};
	assert.deepEqual(finger('r_mid'), ['left', 'L', 'Middle']);
	assert.deepEqual(finger('l_mid'), ['right', 'R', 'Right middle'], 'a name that ends otherwise');
}

// ====================================
// ====================================
// ======= 3/ Pause buckets ===========
// ====================================
// ====================================

{
	const page = load();
	const bucket = (ms) => {
		page.context.value = ms;
		return page.run('pause_thresh_to_bucket_key(value)');
	};
	// The thresholds the keystats add up in advance.
	for (const ms of [1000, 2000, 3000, 5000, 10000, 20000, 30000, 60000])
		assert.equal(bucket(ms), String(ms));
	assert.deepEqual(page.get('UI_PAUSE_BUCKETS_MS').length, 8);
	for (const [ms, expected] of [
		[1500, '1000'],
		[4999, '3000'],
		[45000, '30000'],
		[99999999, '60000'],
		// Below the first bucket nothing matches: the widest one answers.
		[500, '60000']
	])
		assert.equal(bucket(ms), expected, `${ms} ms`);
}

// ==============================================
// ==============================================
// ======= 4/ Travel distance explanation =======
// ==============================================
// ==============================================

{
	const page = load();
	page.run(script('dom_utils.js'));
	page.run(script('metrics_typing', 'format.js'));
	const catalogue = (locale) =>
		JSON.parse(
			fs.readFileSync(shared('core', 'i18n', 'data', 'locales', `${locale}.json`), 'utf8')
		);
	let strings = catalogue('fr');
	page.context._t = (key) => strings[key];
	const read = () => page.run('finger_distance_tooltip_html()').replaceAll('&#039;', "'");
	const html = read();
	const NBSP = '\u00A0';
	// What the user reads: the measure, its two special titles and its limits.
	for (const sentence of [
		`<strong>Calcul de la distance${NBSP}:</strong>`,
		`distance euclidienne (en unités de touche, 1${NBSP}u${NBSP}=${NBSP}19,05${NBSP}mm)`,
		`cmd droite pour le pouce droit.`,
		`On compte un aller-retour (×${NBSP}2)`,
		`<strong>Cas particuliers${NBSP}:</strong>`,
		'la touche de repos elle-même',
		"d'un clavier ISO n'est pas pris en compte",
		'Frapper deux fois la même touche',
		`<strong>Effet des toggles${NBSP}:</strong> diminue significativement`
	])
		assert.ok(html.includes(sentence), sentence);
	// One sentence a line, each a title or indented under it: nothing in between.
	for (const line of html.split('<br>')) assert.match(line, /^(?:$|<strong>|&nbsp;&nbsp;)/, line);

	// The same explanation in the language of the page.
	strings = catalogue('en');
	const english = read();
	assert.ok(english.includes('<strong>How the distance is computed:</strong>'));
	assert.ok(english.includes('<strong>Special cases:</strong>'));
	assert.ok(english.includes('<strong>Effect of the toggles:</strong> the distance drops'));
	assert.doesNotMatch(english, /distance euclidienne|touche|pouce|clavier/);
}

console.log('test-mutation-metrics-controls-state: all checks passed.');
