// tools/test/browser/app-windows-fixtures/metrics.cjs

/**
 * ==============================================================================
 * MODULE: App Windows Fixtures, Metrics and Onboarding
 * DESCRIPTION:
 * Fake hosts of the large windows: the typing metrics, the per-app metrics,
 * the onboarding and the layout manager. See app-windows-fixtures.cjs.
 * ==============================================================================
 */

/* global hostCatalogue -- declared in every host function by bindHostGlobals */
'use strict';

const assert = require('node:assert/strict');
// The application's folder names (manifest/products.json via app_dirs).

/**
 * Presses one tab button and checks that it alone reads as pressed: the shown
 * tab was told by its colour only (WCAG 1.4.1, 4.1.2).
 * @param {string} group - Selector of every tab button of the row.
 * @param {string} which - Attribute selector of the button to press.
 */
async function showsPressed(page, group, which) {
	await page.click(group + which);
	const pressed = await page.$$eval(group, (buttons) =>
		buttons
			.filter((button) => button.getAttribute('aria-pressed') === 'true')
			.map((b) => b.outerHTML)
	);
	assert.equal(pressed.length, 1, 'one tab reads as pressed');
	assert.ok(
		await page
			.locator(group + which)
			.evaluate((button) => button.getAttribute('aria-pressed') === 'true'),
		'the pressed tab is the one shown'
	);
}

/**
 * Reaches one tab of a tab list from the keyboard: the selected tab takes the
 * focus, then the arrow keys move to the asked one, which alone reads as
 * selected and labels the panel it shows.
 * @param {string} group - Selector of every tab of the list.
 * @param {string} which - Attribute selector of the tab to reach.
 */
async function showsSelected(page, group, which) {
	await page.locator(group + '[aria-selected="true"]').focus();
	for (let step = 0; step < 30; step++) {
		if (await page.locator(group + which).evaluate((tab) => tab === document.activeElement)) break;
		await page.keyboard.press('ArrowRight');
	}
	const selected = await page.$$eval(group, (tabs) =>
		tabs.filter((tab) => tab.getAttribute('aria-selected') === 'true').map((tab) => tab.id)
	);
	assert.equal(selected.length, 1, 'one tab reads as selected');
	const target = page.locator(group + which);
	assert.ok(
		await target.evaluate(
			(tab) =>
				tab === document.activeElement &&
				tab.tabIndex === 0 &&
				document
					.getElementById(tab.getAttribute('aria-controls'))
					.getAttribute('aria-labelledby') === tab.id
		),
		'the arrow keys reach the tab, which is the stop of its list and labels its panel'
	);
}

// The typing dashboard's views, under the tab that leads to each: the first of a
// tab opens with it. The filled state shows the first of all.
const TYPING_VIEWS = {
	summary: ['overview', 'records'],
	typing: ['speed', 'errors', 'rhythm', 'sessions'],
	fingers: ['keyboard', 'load', 'sequences', 'health'],
	shortcuts: ['gains', 'hotstrings', 'ai'],
	data: ['tables', 'words', 'store']
};

// The screen-time dashboard's views, in the same shape.
const SCREEN_VIEWS = {
	days: ['days', 'hours', 'focus', 'records'],
	apps: ['apps', 'typing', 'windows'],
	switches: ['switches'],
	computer: ['computer']
};

/**
 * Reaches a view of a dashboard from the keyboard: its tab, then its own button
 * where the tab has several. It alone is on screen, its buttons read as current, and its
 * answer block says something.
 * @param {Object<string, string[]>} views - TYPING_VIEWS or SCREEN_VIEWS.
 * @param {string} view - One of them.
 */
async function showsView(page, views, view) {
	const [tab, steps] = Object.entries(views).find(([, names]) => names.includes(view));
	await page.focus(`.page-tabs [data-tab-of="${tab}"]`);
	await page.keyboard.press('Enter');
	if (steps.length > 1) {
		await page.focus(`.page-steps [data-view="${view}"]`);
		await page.keyboard.press('Enter');
	}
	const state = await page.evaluate(() => ({
		shown: [...document.querySelectorAll('[id^="view_"]')]
			.filter((v) => !v.hidden)
			.map((v) => v.id),
		current: [...document.querySelectorAll('[aria-current="page"]')].map(
			(button) => button.dataset.tabOf || button.dataset.view
		),
		answer: document.getElementById('answer_title').textContent.trim() !== ''
	}));
	assert.deepEqual(
		state,
		{ shown: ['view_' + view], current: steps.length > 1 ? [tab, view] : [tab], answer: true },
		'the view is alone on screen, under its answer'
	);
}

const showsTypingView = (page, view) => showsView(page, TYPING_VIEWS, view);
const showsScreenView = (page, view) => showsView(page, SCREEN_VIEWS, view);

/**
 * Fourteen recorded days of six applications, in the shape the keystats
 * stores write per day (app_time_ms, typing time, characters, hourly slots,
 * switches, sessions, the _system pseudo-app). Run in the page.
 * @returns {Object} The manifest, keyed by YYYY-MM-DD.
 */
function appsManifest() {
	const apps = [
		['Code', 'Travail', 3.1],
		['Firefox', 'Navigation', 2.2],
		['Slack', 'Communication', 1.4],
		['Word', 'Travail', 1.1],
		['Terminal', 'Travail', 0.8],
		['Spotify', 'Divertissement', 0.3]
	];
	const manifest = {};
	for (let day = 0; day < 14; day++) {
		const date = new Date(Date.UTC(2026, 10, 4 + day)).toISOString().slice(0, 10);
		const entry = {
			_system: {
				locked_ms: 3600000 + day * 60000,
				sleep_ms: 7200000,
				passive_count: 3,
				awake_ms: 600000,
				wifi_changes: day % 3,
				space_switches: 12 + day,
				audio_muted_ms: 900000,
				night_wake_count: day % 2,
				battery_sum: 1640,
				battery_count: 20,
				battery_min: 41,
				battery_max: 100
			}
		};
		apps.forEach(([name, category, hours], index) => {
			const scale = 1 + ((day * 7 + index * 3) % 5) / 10;
			const appMs = Math.round(hours * scale * 3600000);
			const chars = Math.round(appMs / 400);
			const hourly = {};
			for (let hour = 8 + index; hour < 18; hour += 2)
				hourly[String(hour).padStart(2, '0')] = {
					c: Math.round(chars / 5),
					time_ms: Math.round(appMs / 5)
				};
			const next = apps[(index + 1) % apps.length][0];
			entry[name] = {
				category,
				app_time_ms: appMs,
				time: Math.round(appMs * 0.45),
				think_time: Math.round(appMs * 0.15),
				chars,
				hs_chars: Math.round(chars / 12),
				llm_chars: Math.round(chars / 30),
				hs_triggers: Math.round(chars / 90),
				bs_total: Math.round(chars / 18),
				session_count_total: 4 + index,
				session_total_active_ms: Math.round(appMs * 0.6),
				session_longest_ms: Math.round(appMs / 3),
				session_longest_chars: Math.round(chars / 3),
				session_durations: [600000, 1500000, 2400000],
				burst_max_cpm: 380 + index * 25,
				focus_to_first_key_sum_ms: 9000 + index * 1000,
				focus_to_first_key_count: 6,
				recovery_time_sum_ms: 4200,
				recovery_time_count: 7,
				cascade_count_total: 2,
				auto_repeat_count: 5,
				same_finger_streak_max: 4,
				char_letter: Math.round(chars * 0.8),
				char_digit: Math.round(chars * 0.05),
				switches_to: { [next]: 6 + index },
				win_titles: { [name + ' — projet Ergopti']: { c: chars, ms: appMs } },
				hourly
			};
		});
		manifest[date] = entry;
	}
	return manifest;
}

/**
 * The n-gram index of the selected range, as the hosts' range reply carries
 * it: per table, each key with its count, its errors and its hotstring share.
 * Run in the page.
 * @returns {{historical: Object, today: Object}}
 */
function typingRange() {
	const text =
		'les claviers ergonomiques rendent la frappe plus rapide et plus confortable chaque jour';
	const words = text.split(' ');
	const table = (keys) => {
		const out = {};
		keys.forEach((key, index) => {
			out[key] = { c: 40 + ((index * 37) % 400), e: index % 4, hs: index % 3 === 0 ? 5 : 0 };
		});
		return out;
	};
	const grams = (size) => {
		const keys = new Set();
		for (let i = 0; i + size <= text.length; i++) keys.add(text.slice(i, i + size));
		return [...keys];
	};
	const historical = {
		c: table(grams(1)),
		bg: table(grams(2)),
		tg: table(grams(3)),
		qg: table(grams(4)),
		pg: table(grams(5)),
		w: table(words),
		w_bg: table(words.slice(1).map((word, index) => words[index] + ' ' + word)),
		sc: table(['Ctrl+C', 'Ctrl+V', 'Ctrl+S', 'Alt+Tab', 'Ctrl+Z']),
		// The physical capture's presses, by macOS virtual keycode: the
		// physical heatmap of this macOS host draws only these.
		kc_physical: table(Array.from({ length: 51 }, (_, code) => String(code))),
		sc_bg: table(['Ctrl+C Ctrl+V', 'Ctrl+S Alt+Tab'])
	};
	return { historical, today: {} };
}

// Host functions run in the page from their source: bind the constants they use.
module.exports = require('../../lib/app-window-host.cjs').bindHostGlobals({}, [
	{
		id: 'metrics_typing',
		bridge: 'metrics_typing_bridge',
		// The macOS host's publication: the manifest, the range's n-grams as
		// the initial data, and the presentation assets.
		fill: (page) =>
			page.evaluate(
				([manifest, range]) =>
					window.publishTypingMetricsData(
						{
							manifest: (0, eval)('(' + manifest + ')')(),
							initial_data: (0, eval)('(' + range + ')')(),
							app_icons: {},
							kc_layout: {}
						},
						{ manifest_revision: 1, assets_revision: 1 }
					),
				[appsManifest.toString(), typingRange.toString()]
			),
		ready: '.page-leads button',
		states: [
			...Object.values(TYPING_VIEWS)
				.flat()
				.slice(1)
				.map((view) => ({
					name: 'view-' + view,
					enter: (page) => showsTypingView(page, view)
				})),
			...['kc', 'bg', 'w', 'sc'].map((tab) => ({
				name: 'tab-' + tab,
				enter: async (page) => {
					await showsTypingView(page, 'tables');
					await showsSelected(page, '.tabs .tab-btn', '[data-tab="' + tab + '"]');
				}
			})),
			{
				// A heatmap key's popup opens on keyboard focus too: the drawing is
				// one Tab stop, the arrow keys move between its keys and Escape
				// hides the open popup (WCAG 2.1.1, 1.4.13).
				name: 'heatmap-key',
				enter: async (page) => {
					await showsTypingView(page, 'keyboard');
					const keys = page.locator('#kc_heatmap_container svg.keyviz .keyviz-button');
					assert.ok((await keys.count()) > 40, 'keyviz draws the key heatmap');
					// The popup of the focused key: hm_kc_<code> for its key kc<code>.
					const focusedTip = () =>
						page.evaluate(() => {
							const key = document.activeElement.closest('[data-key-id]');
							return key ? 'hm_kc_' + key.dataset.keyId.slice(2) : null;
						});
					const shown = (id) =>
						page.evaluate((tipId) => {
							const tip = tipId && document.getElementById(tipId);
							return Boolean(tip && tip.checkVisibility());
						}, id);
					await page.focus('#kc_heatmap_container .keyviz-button[tabindex="0"]');
					const first = await focusedTip();
					assert.ok(await shown(first), 'the focused key shows its popup');
					await page.keyboard.press('ArrowRight');
					const second = await focusedTip();
					assert.notEqual(second, first, 'ArrowRight moves to the next key');
					assert.ok(await shown(second), 'the next key shows its own popup');
					await page.keyboard.press('Escape');
					assert.ok(!(await shown(second)), 'Escape hides the popup');
				}
			},
			{
				// A rebuild in progress and a failed refresh, both banners shown.
				name: 'banners',
				enter: (page) =>
					page.evaluate(() => {
						window.metrics_rebuild.show_progress({ state: 'running', percent: 42, eta_s: 95 });
						window.setTypingMetricsFreshness({ state: 'failed', generated_at: 1794900000000 }, 2);
					})
			},
			{
				// Opened from the keyboard: the focus goes into the dialog and the
				// page behind it is inert, Escape closes it and gives the focus back.
				name: 'app-filter',
				enter: async (page, speech) => {
					// A narrow window folds the filters behind their button.
					const folded = page.locator('#page_filters_toggle');
					if (await folded.isVisible()) await folded.press('Enter');
					const opener = page.locator('#app_filter_btn');
					await opener.focus();
					await page.keyboard.press('Enter');
					const inDialog = () =>
						page.evaluate(() => !!document.activeElement.closest('[role="dialog"][aria-modal]'));
					assert.ok(await inDialog(), 'the app filter takes the focus');
					await page.keyboard.press('Escape');
					assert.ok(
						await opener.evaluate((node) => node === document.activeElement),
						'Escape closes the app filter and the focus returns to its opener'
					);
					// The period status is written on the frame after the filter
					// closed; under a screen reader, the reopened dialog's focus
					// speech must not cut it off before it is said (Orca missed it
					// in both walks of run 49759306416 as the focus moved on).
					await page.waitForFunction(
						() => document.getElementById('range_status').textContent.trim() !== ''
					);
					if (speech) await speech.settle();
					await opener.press('Enter');
					assert.ok(await inDialog(), 'the app filter opens again');
				}
			}
		]
	},
	{
		id: 'metrics_apps',
		bridge: 'metrics_apps_bridge',
		// The macOS host's path: it calls the bootstrap with the manifest, the
		// user's categories and the application icons.
		fill: (page) =>
			page.evaluate(
				(source) => window.bootstrapMetricsAppsData((0, eval)('(' + source + ')')(), {}, {}),
				appsManifest.toString()
			),
		ready: '#types_chart svg',
		// The first view is the filled state; each other view is its own.
		states: [
			...Object.values(SCREEN_VIEWS)
				.flat()
				.slice(1)
				.map((view) => ({ name: 'view-' + view, enter: (page) => showsScreenView(page, view) })),
			{
				// A figure's explanation opens on keyboard focus, not on hover only,
				// Escape hides it, and the next figure's opens (WCAG 1.4.13).
				name: 'card-tip',
				placed: true,
				enter: async (page) => {
					await showsScreenView(page, 'switches');
					const marks = page.locator('#view_switches .tooltip');
					const shown = (at) =>
						marks
							.nth(at)
							.locator('.tooltiptext')
							.evaluate((text) =>
								Promise.all(text.getAnimations().map((each) => each.finished)).then(
									() => getComputedStyle(text).opacity === '1'
								)
							);
					await marks.nth(0).focus();
					assert.ok(await shown(0), 'the focused mark shows its explanation');
					await page.keyboard.press('Escape');
					assert.ok(!(await shown(0)), 'Escape hides the explanation');
					await page.keyboard.press('Tab');
					assert.ok(await shown(1), 'the next mark shows its own');
				}
			},
			{
				// The two lists of filters and the comparison, all open.
				name: 'filters',
				enter: async (page) => {
					const folded = page.locator('#page_filters_toggle');
					if (await folded.isVisible()) await folded.press('Enter');
					await page.locator('#btn-compare-prev').press('Enter');
					assert.ok(await page.locator('#compare-rows tr').nth(5).isVisible());
					await page.locator('#category-filter-label').press('Enter');
					const pill = page.locator('#category-filter-buttons button').first();
					await pill.press('Enter');
					assert.equal(
						await page
							.locator('#category-filter-buttons button')
							.first()
							.getAttribute('aria-pressed'),
						'false',
						'the first category is left out'
					);
				}
			},
			{
				// Opened from the keyboard: the focus goes into the dialog and the
				// page behind it is inert, Escape closes it and gives the focus back.
				name: 'drilldown',
				enter: async (page) => {
					await showsScreenView(page, 'apps');
					const opener = page.locator('#apps-table .app-name-btn', { hasText: 'Code' });
					await opener.focus();
					await page.keyboard.press('Enter');
					const inDialog = () =>
						page.evaluate(() => !!document.activeElement.closest('[role="dialog"][aria-modal]'));
					assert.ok(await inDialog(), 'the drill-down takes the focus');
					await page.keyboard.press('Escape');
					assert.ok(
						await opener.evaluate((node) => node === document.activeElement),
						'Escape closes the drill-down and the focus returns to its opener'
					);
					await opener.press('Enter');
					assert.ok(await inDialog(), 'the drill-down opens again');
				}
			}
		]
	},
	{
		id: 'layout_manager',
		bridge: 'layout_manager_bridge',
		// The hosts send the strings with the first state; the fake host reads
		// them as a native host does (hostCatalogue).
		host: async function (message) {
			if (!message || message.action !== 'ready') return;
			const strings = await hostCatalogue();
			const layout = (id, name, version, sha256, author) => ({
				id,
				name,
				family: id,
				version,
				sha256,
				author,
				licence: 'MIT',
				homepage: 'https://ergopti.fr',
				platforms: ['linux', 'macos', 'windows']
			});
			window.initData({
				strings,
				source_editor: true,
				state: {
					platform: 'windows',
					shortcut_menu_path: 'shortcuts/menu.ahk',
					// What the Windows host declares (LayoutManager_Capabilities): the
					// page refuses a state without it and renders no row.
					capabilities: {
						install_system: {
							scope: 'listed',
							ids: ['ergopti'],
							reason: 'layout_manager.reason_system_install_windows'
						},
						add_source: { scope: 'none', reason: 'layout_manager.reason_add_source_windows' }
					},
					index: {
						layouts: [
							layout('ergopti', 'Ergopti', '2.2.2', 'a', 'Ergopti authors'),
							layout('ergol', 'Ergo-L', '1.0.2', 'b', 'NuclearSquid'),
							layout('fresh', 'Fresh', '3.0.0', 'c', 'Someone')
						]
					},
					source: 'network',
					error: null,
					installed: {
						ergopti: layout('ergopti', 'Ergopti', '2.2.2', 'a', 'Ergopti authors'),
						ergol: layout('ergol', 'Ergo-L', '1.0.1', 'old', 'NuclearSquid')
					},
					active: 'ergopti',
					result: { id: 'ergol', action: 'install', ok: true }
				}
			});
		},
		ready: '#layout-list li'
	}
]);
