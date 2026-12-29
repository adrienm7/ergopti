// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-outline-output.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — Dead Keys, Preview and Export as Drawn
 * DESCRIPTION:
 * The dead keys and their rules, the preview bar and the export report with its
 * downloads and its two installs, as a screen reader and the stylesheet meet
 * them, and the « Export » tool brought into view for another Studio tool.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { outline } = require('../lib/mutation-l3800-outline.cjs');
const { layer, openSource, strike } = require('../lib/mutation-layout-editor-tools.cjs');
const { choices } = require('../lib/mutation-layout-editor-keys.cjs');

const SOURCE = [
	layer('base', [], 'KeyA = { text = "a" }, KeyB = { dead_key = "acute" }'),
	'[[dead_keys]]\nid = "acute"\nname = "Acute"\nterminator = "´"\n',
	'rules = [{ input = "a", text = "á" }, { input = "b", next = "grave" }]\n',
	'[[dead_keys]]\nid = "grave"\nterminator = "`"\nrules = [{ input = "a", text = "à" }]\n'
].join('');

const shown = (page, selector, closed = ['select']) => outline(page.get(selector), closed);

test('the dead keys are chosen among named buttons, the current one said in words', async () => {
	const page = await openSource(SOURCE);
	await page.openTool('dead_keys');
	assert.deepEqual(shown(page, '#le-dead-keys'), [
		'section class=le-panel id=le-dead-keys',
		'  h2 "Dead keys"',
		'  p class=le-note "A dead key waits for the next key: each rule turns a typed character into a result or into another dead key."',
		'  p class=le-tabs',
		'    button type=button class=le-tab data-dead=acute "Acute ´"',
		'    button type=button class=le-tab data-dead=grave "grave `"',
		'  input type=text id=le-dead-id placeholder=dead key identifier',
		'  input type=text id=le-dead-terminator placeholder=^ size=4',
		'  button type=button id=le-dead-add "Add"'
	]);
	page.click('[data-dead="acute"]');
	assert.deepEqual(shown(page, '#le-dead-keys'), [
		'section class=le-panel id=le-dead-keys',
		'  h2 "Dead keys"',
		'  p class=le-note "A dead key waits for the next key: each rule turns a typed character into a result or into another dead key."',
		'  p class=le-tabs',
		'    button type=button class=le-tab active aria-current=true data-dead=acute "Acute ´"',
		'    button type=button class=le-tab data-dead=grave "grave `"',
		'  input type=text id=le-dead-id placeholder=dead key identifier',
		'  input type=text id=le-dead-terminator placeholder=^ size=4',
		'  button type=button id=le-dead-add "Add"',
		'  table class=le-rules id=le-rules',
		'    tr',
		'      td "a"',
		'      td "á"',
		'      td',
		'        button type=button class=danger "Remove"',
		'    tr',
		'      td "b"',
		'      td "→ grave"',
		'      td',
		'        button type=button class=danger "Remove"',
		'  input type=text id=le-rule-input size=4',
		'  input type=text id=le-rule-output size=6',
		'  select id=le-rule-next',
		'  button type=button id=le-rule-add "Add the rule"',
		'  button type=button class=danger id=le-dead-remove "Remove the dead key acute"'
	]);
	assert.deepEqual(choices(page, '#le-rule-next'), [
		['', 'No chain'],
		['acute', 'Acute'],
		['grave', 'grave']
	]);
	assert.equal(page.get('#le-rule-next').value, '');
});

test('the preview is a titled bar, and says the dead key it waits on', async () => {
	const page = await openSource(SOURCE);
	strike(page, 'KeyA', 'KeyB');
	page.editor.render();
	assert.deepEqual(shown(page, '.le-preview'), [
		'section class=le-preview',
		'  h2 id=le-preview-title "Try it"',
		'  div class=le-try id=le-try',
		'    output class=le-preview-output id=le-preview-output data-placeholder=Type here with your keyboard aria-live=polite "a"',
		'    input type=text id=le-preview-input class=le-try-keys aria-labelledby=le-preview-title aria-describedby=le-preview-output autocomplete=off',
		'    button type=button class=le-try-clear id=le-preview-clear title=Clear aria-label=Clear "×"',
		'  p class=le-note "Dead key acute waiting for the next key."'
	]);
	page.click('#le-preview-clear');
	assert.equal(page.active, page.get('#le-preview-input'));
	assert.deepEqual(shown(page, '#le-preview-output'), [
		'output class=le-preview-output id=le-preview-output data-placeholder=Type here with your keyboard aria-live=polite'
	]);
});

test('the export is a report by target, its notes, then one download form', async () => {
	const page = await openSource(SOURCE);
	await page.openTool('export');
	assert.deepEqual(shown(page, '#le-export', ['select', 'table']), [
		'section class=le-export id=le-export',
		'  h2 "Export"',
		'  table class=le-report id=le-report',
		'  p class=le-note "Unzip the macOS bundle into ~/Library/Keyboard Layouts, then add the layout in the system settings; Ergoptia installs it directly."',
		'  p class=le-note id=le-dll-note "Windows: the .klc and the keyboard DLLs (x86, x64, ARM64 and the 32-bit copy a 64-bit Windows keeps) download here, built in the page. The installer (.exe) comes from the repository tool (node tools/kbd-dll.cjs build)."',
		'  p class=le-note id=le-kbe-note "KbdEdit .kbe: not offered, because KbdEdit encrypts that format. KbdEdit imports the .keylayout and the Windows .klc downloaded here."',
		'  p class=le-buttons le-export-download',
		'    label class=le-inline "Format:"',
		'      select id=le-export-format',
		'    button type=button id=le-export-download "Download"'
	]);
	const rows = page.$$('#le-report > tr');
	assert.deepEqual(outline(rows[0]), [
		'tr data-target=macos',
		'  td "macOS layout"',
		'  td class=le-status native "Available"',
		'  td'
	]);
	assert.deepEqual(
		rows.map((row) => [row.getAttribute('data-target'), row.childNodes[0].textContent]),
		[
			['macos', 'macOS layout'],
			['linux', 'Linux XKB'],
			['windows', 'Windows KLC'],
			['driver_macos', 'Ergoptia on macOS'],
			['driver_linux', 'Ergoptia on Linux'],
			['driver_windows', 'Ergoptia on Windows'],
			['web', 'Website emulation']
		]
	);
	assert.deepEqual(choices(page, '#le-export-format'), [
		['toml', 'Ergopti source (.toml)'],
		['macos_bundle', 'macOS bundle, ISO + ANSI (.zip)'],
		['macos_iso', 'macOS .keylayout (ISO)'],
		['macos_ansi', 'macOS .keylayout (ANSI)'],
		['xkb', 'Linux XKB files (.zip)'],
		['klc', 'Windows .klc'],
		['dll', 'Windows installer (.zip)'],
		['kla', 'KLA / KLAnext JSON'],
		['kalamine', 'Kalamine TOML'],
		['dof', 'Oxeylyzer DOF (.dof)'],
		['genkey', 'genkey layout (.txt)'],
		['cmini', 'cmini JSON']
	]);
});

test('an application offers its two installs under the downloads, each with its hint', async () => {
	const done = () => Promise.resolve({});
	const host = { platform: 'macos', install: done, emulate: done, exportAssets: undefined };
	const page = await openSource(SOURCE, { host });
	await page.openTool('export');
	const lines = shown(page, '#le-export', ['select', 'table', 'tr']);
	const from = lines.findIndex((line) => line.includes('id=le-export-download'));
	assert.deepEqual(lines.slice(from), [
		'    button type=button id=le-export-download "Download"',
		'  p class=le-buttons',
		'    button type=button id=le-install class=primary "Install on the system"',
		'    button type=button id=le-emulate "Emulate without installing"',
		'  p class=le-note id=le-install-hint "Install: the system gets the layout itself; it types everywhere, even without Ergoptia. What the system cannot hold natively is listed per target in the export table."',
		'  p class=le-note id=le-emulate-hint "Emulate: Ergoptia types the layout over the system one while it runs; nothing is installed and no admin rights are needed."'
	]);
	assert.ok(lines.some((line) => line.includes(page.t('layout_editor.export.targets_note'))));
});

test('a layout another tool sends brings its export tab into view', async (t) => {
	const page = await openSource(SOURCE);
	const moves = [];
	const proto = Object.getPrototypeOf(page.get('#le-undo'));
	const usual = proto.scrollIntoView;
	t.after(() => (proto.scrollIntoView = usual));
	proto.scrollIntoView = function scroll(how) {
		moves.push([this.id, JSON.stringify(how)]);
	};
	page.window.__sent = page.editor.current();
	const sent = page.run('LAYOUT_ANALYSIS_PANEL.layoutFromEditorDoc(__sent)');
	await page.editor.openLayout(sent, { action: 'download', format: 'cmini' });
	await page.settle();
	assert.deepEqual(moves, [['le-tool-tab-export', '{"block":"nearest"}']]);
});
