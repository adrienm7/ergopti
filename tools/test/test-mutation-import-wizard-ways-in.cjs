// tools/test/test-mutation-import-wizard-ways-in.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Ways In Test
 * DESCRIPTION:
 * What the user finds when the « import from another app » dialog opens on
 * Windows, macOS and Linux: a labeled dialog with its ways in, the tools found
 * on the computer and where each keeps its data, and nothing written by
 * opening, choosing or closing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const SMALL = 'btn btn-sm btn-s';
const PLAIN = 'btn btn-s';
const BUTTON = (classes, extra) => `button type="button" class="${classes}"${extra || ''}`;

/** The dialog as it first opens, without the list of where to find each export. */
function expectedDialog() {
	const inputs = (id, label, folder) =>
		`      input type="file" id="${id}" multiple${folder ? ' webkitdirectory' : ''} hidden aria-label="${text(label)}"`;
	return [
		'div class="overlay on" id="import-modal"',
		'  section class="modal import-modal" role="dialog" aria-modal="true" aria-labelledby="import-title"',
		`    h2 id="import-title" | ${text('import.title')}`,
		`    p class="import-intro" | ${text('import.intro')}`,
		'    section id="import-detected" class="import-detected" aria-labelledby="import-detected-title" hidden',
		'    div id="import-drop" class="import-drop"',
		`      p | ${text('import.drop')}`,
		'      div class="import-actions"',
		`        ${BUTTON(PLAIN, ' id="import-choose-files"')} | ${text('import.choose_files')}`,
		`        ${BUTTON(PLAIN)} | ${text('import.choose_folder')}`,
		inputs('import-files', 'import.choose_files'),
		inputs('import-folder', 'import.choose_folder', true),
		'    details class="import-paste"',
		`      summary | ${text('import.paste_label')}`,
		`      label for="import-paste-text" class="theme-sr-only" | ${text('import.paste_label')}`,
		'      textarea id="import-paste-text" rows="6" spellcheck="false"',
		`      ${BUTTON(PLAIN)} | ${text('import.paste_read')}`,
		'    div class="fg"',
		`      label for="import-category" | ${text('import.default_category_label')}`,
		`      input id="import-category" type="text" value="${text('import.default_category')}"`,
		'    div id="import-groups"',
		'    p id="import-status" class="import-status" role="status"',
		'    footer class="modal-foot"',
		`      ${BUTTON(PLAIN, ' id="import-undo" hidden')} | ${text('import.undo')}`,
		`      ${BUTTON(PLAIN)} | ${text('common.close')}`,
		`      ${BUTTON('btn btn-p', ' id="import-confirm" disabled')} | ${text('import.nothing')}`
	];
}

/** Opening shows one labeled dialog with the focus inside, and writes nothing. */
function checkFirstOpen() {
	const page = loadPage();
	page.open();
	const modal = page.$('import-modal');
	const lines = page.outline(modal);
	const where = lines.findIndex((line) => line.includes('class="import-where"'));
	const after = lines.findIndex((line) => line.includes('div class="fg"'));
	assert.deepEqual([...lines.slice(0, where), ...lines.slice(after)], expectedDialog());
	assert.ok(modal.contains(page.doc.activeElement), 'the focus is in the dialog');
	assert.equal(page.status(), '');
	assert.deepEqual(page.record.saves, []);
}

/** Close and Escape give the focus back; a composed character keeps the dialog open. */
async function checkClosing() {
	const page = loadPage();
	page.open();
	await page.press(text('common.close'));
	assert.deepEqual(page.record.closed, ['import-modal']);
	assert.ok(page.doc.activeElement === page.opener);

	page.open();
	assert.equal(page.all('.overlay').length, 1, 'the dialog is built once');
	const inside = page.$('import-category');
	await inside.dispatch('keydown', { key: 'a', keyCode: 65 });
	await inside.dispatch('keydown', { key: 'Escape', isComposing: true, keyCode: 27 });
	await inside.dispatch('keydown', { key: 'Escape', isComposing: false, keyCode: 229 });
	assert.equal(page.record.closed.length, 1, 'none of those closes it');
	await inside.dispatch('keydown', { key: 'Escape', isComposing: false, keyCode: 27 });
	assert.equal(page.record.closed.length, 2);
	assert.ok(page.doc.activeElement === page.opener);
	assert.deepEqual(page.record.saves, []);
}

/** A status left from a past use is cleared when the dialog opens again. */
async function checkStatusCleared() {
	const page = loadPage();
	page.open();
	await page.files(file('mine.ahk', '::zq::zed'));
	assert.notEqual(page.status(), '');
	page.wizard.close();
	page.open();
	assert.equal(page.status(), '');
}

/** The pickers open the file dialog they name; a host that reads the files is asked instead. */
async function checkPickers() {
	const page = loadPage();
	page.open();
	await page.press(text('import.choose_files'));
	await page.press(text('import.choose_folder'));
	assert.deepEqual(page.doc.fileDialogs, ['import-files', 'import-folder']);
	assert.equal(page.record.hostPicks, 0);

	const hosted = loadPage({ hostPicks: true });
	hosted.open();
	await hosted.press(text('import.choose_files'));
	assert.equal(hosted.record.hostPicks, 1);
	assert.deepEqual(hosted.doc.fileDialogs, []);
	assert.equal(hosted.buttons(text('import.choose_folder'))[0].hidden, true);
}

const DETECTED = [
	{ id: 'espanso', path: '/srv/me/.config/espanso/match' },
	{ id: 'not_a_tool', path: '/srv/me/x' },
	{ id: 'alfred', path: '/srv/me/alfred' }
];

/** The tools found here come first, each with its path to copy. */
async function checkDetected() {
	const page = loadPage({ detected: DETECTED });
	page.open();
	const section = page.$('import-detected');
	const row = (name, path) => [
		'    li |   ',
		`      strong | ${name}`,
		`      code dir="ltr" | ${path}`,
		`      ${BUTTON(SMALL, ` aria-label="${text('import.detected.copy_path')} ${name}"`)} | ${text('import.detected.copy_path')}`
	];
	assert.deepEqual(page.outline(section), [
		'section id="import-detected" class="import-detected" aria-labelledby="import-detected-title"',
		`  h3 id="import-detected-title" | ${text('import.detected.title')}`,
		`  p | ${text('import.detected.hint')}`,
		'  ul',
		...row('Espanso', DETECTED[0].path),
		...row('Alfred', DETECTED[2].path)
	]);
	await page.all('button', section)[1].click();
	assert.deepEqual(page.clipboard, [DETECTED[2].path]);
	assert.equal(page.status(), text('import.detected.path_copied'));
	assert.deepEqual(page.record.saves, []);
}

/** Without a clipboard API the path is copied from a hidden field, and a failure is said. */
async function checkCopyWithoutClipboard() {
	const page = loadPage({ detected: DETECTED, clipboard: false });
	page.open();
	const copy = page.all('button', page.$('import-detected'))[0];
	const fields = () => page.all('textarea', page.$('import-modal')).length;
	const before = fields();
	let attributes;
	const exec = page.doc.execCommand;
	page.doc.execCommand = (command) => {
		attributes = page.outline(page.doc.selected)[0];
		return exec(command);
	};
	await copy.click();
	assert.deepEqual(page.doc.copied, [DETECTED[0].path]);
	assert.equal(attributes, 'textarea class="theme-sr-only" aria-hidden="true"');
	assert.equal(fields(), before, 'the field is taken away');
	assert.ok(page.doc.activeElement === copy, 'the focus is back on the button');
	assert.equal(page.status(), text('import.detected.path_copied'));

	page.doc.execCommandWorks = false;
	await copy.click();
	assert.equal(page.status(), text('import.copy_failed'));
}

/** No tool found, or only unknown ones: the section is hidden and left empty. */
function checkNothingDetected() {
	const options = { detected: [...DETECTED] };
	const page = loadPage(options);
	page.open();
	page.wizard.close();
	options.detected.length = 0;
	options.detected.push({ id: 'not_a_tool', path: '/srv/me/x' });
	page.open();
	const section = page.$('import-detected');
	assert.equal(section.hidden, true);
	assert.equal(section.childNodes.length, 0);
}

/** Where each tool keeps its data is written as the user's system writes a path. */
function checkWhereToFind() {
	const isolated = (path) => `\u2066${path}\u2069`;
	const expected = {
		linux: ['Espanso', '$XDG_CONFIG_HOME/espanso/match'],
		windows: ['Espanso', '%APPDATA%/espanso/match'],
		macos: ['Espanso', '~/Library/Application Support/espanso/match']
	};
	for (const [platform, [tool, path]] of Object.entries(expected)) {
		const page = loadPage({ platform });
		page.open();
		const details = page.all('.import-where')[0];
		assert.equal(details.tagName, 'DETAILS');
		assert.equal(page.all('summary', details)[0].textContent, text('import.where_title'));
		assert.deepEqual(page.outline(details).slice(0, 3), [
			'details class="import-where"',
			`  summary | ${text('import.where_title')}`,
			'  ul'
		]);
		const lines = page.all('li', details).map((item) => item.textContent);
		assert.ok(
			lines.includes(text('import.where_folder', { tool, path: isolated(path) })),
			platform
		);
		assert.ok(lines.includes(text('import.where_export', { tool: 'Raycast' })), platform);
		assert.equal(new Set(lines).size, lines.length, 'one line per tool');
	}
}

/** The category of snippets without a folder is what the user typed, else the default. */
async function checkCategory() {
	const page = loadPage();
	page.open();
	const category = () => page.rows()[0][3];
	await page.choose('import-category', 'Early');
	assert.equal(page.$('import-confirm').disabled, true);
	assert.equal(page.$('import-confirm').textContent, text('import.nothing'));
	await page.files(file('mine.ahk', '::zq::zed'));
	assert.equal(category(), text('import.category_new', { name: 'Early' }));
	await page.choose('import-category', '  Work  ');
	assert.equal(category(), text('import.category_new', { name: 'Work' }));
	await page.choose('import-category', '   ');
	assert.equal(category(), text('import.category_new', { name: text('import.default_category') }));
	assert.deepEqual(page.record.saves, []);
}

run('ok - import wizard ways in: 9 checks', async () => {
	checkFirstOpen();
	await checkClosing();
	await checkStatusCleared();
	await checkPickers();
	await checkDetected();
	await checkCopyWithoutClipboard();
	checkNothingDetected();
	checkWhereToFind();
	await checkCategory();
});
