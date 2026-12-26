// tools/test/test-mutation-import-wizard-remaps.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Remaps Test
 * DESCRIPTION:
 * A remap file in the dialog: each key with its kind and what the app can do
 * with it or why not, and the tap-hold settings to copy. Nothing is changed for
 * the user. A script holding hotstrings and remaps gets both reports.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const KEYD = '[ids]\n*\n[main]\ncapslock = overload(control, esc)\nleftshift+a = b\n';
const SMALL = 'button type="button" class="btn btn-sm btn-s"';

/** An opened page holding the files. */
async function previewed(...files) {
	const page = loadPage();
	page.open();
	await page.files(...files);
	return page;
}

const groups = (page) => page.all('section', page.$('import-groups'));
const row = (status, key, kind, result) => [
	`        tr class="import-row ${status}"`,
	'          th scope="row"',
	`            code | ${key}`,
	`          td | ${text('import.remap_kind.' + kind)}`,
	`          td | ${result}`
];
const header = (index, name) => [
	`section class="import-group" aria-labelledby="import-title-${index}"`,
	'  header class="import-group-head"',
	`    h3 id="import-title-${index}" | ${name} — ${text('import.remap.title')}`,
	`    ${SMALL} id="import-remove-${index}" aria-label="${text('import.remove_source')} ${name}" | ${text('import.remove_source')}`
];
const table = (name, rows) => [
	`  div class="import-table-wrap" tabindex="0" role="group" aria-label="${name}"`,
	'    table class="import-table"',
	'      thead',
	'        tr',
	...['key', 'kind', 'result'].map(
		(column) => `          th scope="col" | ${text('import.remap.col.' + column)}`
	),
	'      tbody',
	...rows.flat()
];

/** What maps is shown with its settings, what does not with its reason, then the fragment. */
async function checkReport() {
	const page = await previewed(file('keyd.conf', KEYD));
	const [group] = groups(page);
	const fragment = '[tap_hold.keys.caps_lock]\ntap_action = "escape"\nhold_modifier = "ctrl"\n';
	const setting = 'tap_action = "escape", hold_modifier = "ctrl"';
	assert.deepEqual(page.outline(group), [
		...header(0, 'keyd.conf'),
		`  p | ${text('import.remap.intro')}`,
		...table('keyd.conf', [
			row('new', 'caps_lock', 'tap_hold', text('import.remap.maps', { setting })),
			row('duplicate', 'leftshift+a', 'combo', text('import.remap_reason.combo'))
		]),
		`  pre class="import-report" tabindex="0" aria-label="tap_hold.toml" | ${fragment}`,
		`  ${SMALL} | ${text('import.remap.copy_fragment')}`
	]);
	assert.equal(page.$('import-confirm').disabled, true, 'a remap is never imported');
	await page.press(text('import.remap.copy_fragment'));
	assert.deepEqual(page.clipboard, [fragment]);
	assert.equal(page.status(), text('import.remap.copied'));
	assert.deepEqual(page.record.saves, []);
}

/** Without anything to reproduce the report says so and offers nothing to copy. */
async function checkNothingMaps() {
	const page = await previewed(file('karabiner.json', '{"manipulators": ['));
	const [group] = groups(page);
	const unreadable = text('import.remap_reason.unreadable');
	assert.deepEqual(page.outline(group), [
		...header(0, 'karabiner.json'),
		`  p | ${text('import.remap.none')}`,
		...table('karabiner.json', [row('duplicate', 'karabiner.json', 'other', unreadable)])
	]);
}

/** A script with hotstrings and remaps is one source with both reports; each can be removed. */
async function checkBothReports() {
	const page = await previewed(file('mine.ahk', '::zq::zed\nCapsLock::Esc'));
	assert.deepEqual(page.titles(), ['mine.ahk', `mine.ahk — ${text('import.remap.title')}`]);
	assert.equal(page.status(), text('import.read_done', { count: 1 }));
	await page.choose('import-category', 'Work');
	assert.equal(groups(page).length, 2);
	await page.$('import-remove-1').click();
	assert.deepEqual(page.titles(), ['mine.ahk']);
	await page.files(file('keyd.conf', KEYD));
	await page.$('import-remove-0').click();
	assert.deepEqual(page.titles(), [`keyd.conf — ${text('import.remap.title')}`]);
}

run('ok - import wizard remaps: 3 checks', async () => {
	await checkReport();
	await checkNothingMaps();
	await checkBothReports();
});
