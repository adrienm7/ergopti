// tools/test/mutation/tools/maintainer-live/checks-windows-rows.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Windows And Pickers
 * DESCRIPTION:
 * The Versions tabs, the two window titles, the shared pickers and the consume
 * row, each against a scripted driver.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import products from '../../../../lib/product/identifiers.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

const tab = (name, active = name, spinner = 0) => `${name}=${active}/spinner:${spinner}/rows:3`;
const tabsWorld = (report) => ({ script: { run: { versions_tabs: report } } });

test('versions-tabs passes when both tabs repaint at once', async () => {
	const report = `${tab('stable')} ${tab('dev')}`;
	await assertPass(
		'versions-tabs',
		tabsWorld(report),
		`2 tabs switched inside the click, no spinner: ${report}`
	);
});

for (const [name, report, detail] of [
	['one tab', tab('stable'), 'fewer than two channel tabs: '],
	[
		'a spinner',
		`${tab('stable')} ${tab('dev', 'dev', 1)}`,
		'a tab switch showed the spinner or did not activate its tab: '
	],
	[
		'another tab active',
		`${tab('stable')} ${tab('dev', 'stable')}`,
		'a tab switch showed the spinner or did not activate its tab: '
	]
])
	test(`versions-tabs fails on ${name}`, async () => {
		await assertVerdict('versions-tabs', tabsWorld(report), 'FAIL', `${detail}${report}`);
	});

for (const [name, message, detail] of [
	[
		'no release list',
		'versions_tabs: no release list arrived',
		'the Versions window got no release list from the network'
	],
	[
		'the native window',
		'versions_tabs: native fallback',
		'the driver chose its native Versions window: WebView2 is missing or free memory is too low'
	]
])
	test(`versions-tabs is not executed with ${name}`, async () => {
		await assertVerdict('versions-tabs', tabsWorld(new Error(message)), 'NOT EXECUTED', detail);
	});

test('versions-tabs does not swallow another failure', async () => {
	await assert.rejects(
		runCheck('versions-tabs', tabsWorld(new Error('versions_tabs: broke'))),
		/broke/
	);
});

const BRAND = products.app.display_name;
const TITLES = {
	unused: `${BRAND} — Unused settings`,
	api: `${BRAND} — API endpoint`
};

/** A driver whose two windows are titled `titles`. */
const titleWorld = (titles) => ({
	script: { run: { window_titles: `unused=${titles.unused} api=${titles.api}` } }
});

test('window-titles names the brand once, before each title', async () => {
	await assertPass('window-titles', titleWorld(TITLES), `"${TITLES.unused}" and "${TITLES.api}"`);
});

for (const name of ['unused', 'api'])
	test(`window-titles names the ${name} window when its title differs`, async () => {
		const wrong = `${BRAND} — ${TITLES[name]}`;
		await assertVerdict(
			'window-titles',
			titleWorld({ ...TITLES, [name]: wrong }),
			'FAIL',
			`${name}: the window is titled "${wrong}", expected "${TITLES[name]}"`
		);
	});

const pickerWorld = (tap, hold) => ({ script: { run: { open_window: [tap, hold] } } });
const window_ = (title) => `title=${title} class=Picker`;

test('taphold-pickers passes when both rows open a titled picker', async () => {
	await assertPass(
		'taphold-pickers',
		pickerWorld(window_('Tap'), window_('Hold')),
		'Tap opened "Tap" (Picker); Hold opened "Hold" (Picker)'
	);
});

for (const [name, tap, hold] of [
	['the tap picker', window_(''), window_('H')],
	['the hold picker', window_('T'), window_('')]
])
	test(`taphold-pickers fails when ${name} has no caption`, async () => {
		await assertVerdict(
			'taphold-pickers',
			pickerWorld(tap, hold),
			'FAIL',
			'a picker opened without a caption'
		);
	});

const pairWorld = (tap, hold) => ({ script: { run: { pair_menu_pick: [tap, hold] } } });

test('keycombo-picker passes when tap and hold open a picker', async () => {
	await assertPass(
		'keycombo-picker',
		pairWorld('title=T rows=2', 'title=H rows=3'),
		'the pair menu offers 2; Tap opened "T", Hold opened "H"'
	);
});

test('keycombo-picker names the picker without a caption and its menu', async () => {
	await assertVerdict(
		'keycombo-picker',
		pairWorld('title= rows=2', 'title=H rows=3'),
		'FAIL',
		'Tap opened a picker without a caption (menu: 2)'
	);
	await assertVerdict(
		'keycombo-picker',
		pairWorld('title=T rows=2', 'title= rows=3'),
		'FAIL',
		'Hold opened a picker without a caption (menu: 3)'
	);
});

const ticked = 'Hotstrings > Expanders > Consumed by > , : Comma  [checked]';
const SAVED = '"hotstrings"."terminator_consume"."comma" = true\n';
function consumeWorld(o = {}) {
	const rows = [...(o.rows ?? ['x, : Comma', ticked, o.submenu ?? 'Expanders > consumed: ,'])];
	return {
		script: {
			run: {
				rows: () => rows.shift(),
				click: (args, session) => session.write('autohotkey/config.toml', o.config ?? SAVED)
			},
			errors: o.errors
		}
	};
}

test('consume-submenu passes when the row ticks and saves', async () => {
	await assertPass(
		'consume-submenu',
		consumeWorld(),
		'saved as hotstrings.terminator_consume.comma, ticked after the reload, suffixed in Expanders'
	);
});

test('consume-submenu is not executed when the comma is already consumed', async () => {
	await assertVerdict(
		'consume-submenu',
		consumeWorld({ rows: [ticked] }),
		'NOT EXECUTED',
		'the comma is already consumed'
	);
});

for (const [name, o, detail] of [
	['another key', { config: '"a"."consume"."dot" = true\n' }, 'no comma consume key reads true'],
	[
		'a key not about consuming',
		{ config: '"a"."comma" = true\n' },
		'no comma consume key reads true'
	],
	[
		'a false value',
		{ config: '"a"."consume"."comma" = false\n' },
		'no comma consume key reads true'
	],
	['no tick', { rows: ['a', 'b', 'c'] }, 'the row is not ticked: c'],
	['no suffix', { submenu: 'Expanders > all' }, 'the Expanders row reads: Expanders > all'],
	['an error', { errors: ['[ERROR] k'] }, 'the log holds an error: [ERROR] k']
])
	test(`consume-submenu fails on ${name}`, async () => {
		await assertVerdict('consume-submenu', consumeWorld(o), 'FAIL', detail);
	});
