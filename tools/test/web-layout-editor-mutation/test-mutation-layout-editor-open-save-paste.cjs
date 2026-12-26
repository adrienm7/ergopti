// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-open-save-paste.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, Paste and Drop
 * DESCRIPTION:
 * « Paste a layout… » and files or text dropped on the editor open in new
 * tabs; the dialog says what it recognizes and keeps a refused text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const {
	SAMPLES,
	utf16,
	blankPage,
	typeOnKey,
	snapshot,
	exported
} = require('../lib/mutation-layout-editor-open-save.cjs');

const REFUSED = 'This layout file is damaged or incomplete, so nothing was imported (no key).';
const NOT_DETECTED =
	'Format not recognized yet: paste a whole layout file, a cyanophage link or three rows of characters.';

/** What the paste dialog shows under its field. */
function dialogState(page) {
	const detected = page.get('#le-paste-detected');
	const refusal = page.get('#le-paste-refusal');
	return {
		detected: detected.textContent,
		kind: detected.className,
		disabled: page.get('#le-paste-open').disabled,
		refusal: refusal.hidden ? null : refusal.textContent
	};
}

const open = (page) => page.get('#le-paste-dialog').hasAttribute('open');

// ============================
// ======= 1/ The dialog ======
// ============================

test('the paste dialog opens empty, focused and named', async () => {
	const page = await blankPage();
	page.click('#le-tabs-paste');
	assert.equal(open(page), true);
	assert.equal(page.active.id, 'le-paste-text');
	assert.equal(page.get('#le-paste-dialog').getAttribute('aria-labelledby'), 'le-paste-title');
	assert.equal(page.text('#le-paste-title'), 'Paste a layout');
	assert.equal(page.text('#le-paste-open'), 'Open in a new tab');
	assert.equal(page.text('#le-paste-cancel'), 'Cancel');
	assert.match(page.text('#le-paste-help'), /^Choose a file, drop one here, or paste a layout\./);
	assert.equal(
		page.get('#le-paste-dialog').querySelector('label').textContent,
		'Paste a layout (a file’s text, a link or rows of characters)'
	);
	const field = page.get('#le-paste-text');
	assert.equal(field.getAttribute('rows'), '8');
	assert.equal(field.getAttribute('spellcheck'), 'false');
	assert.equal(field.getAttribute('aria-describedby'), 'le-paste-detected le-paste-help');
	assert.equal(page.get('#le-paste-detected').getAttribute('aria-live'), 'polite');
	assert.equal(page.get('#le-paste-refusal').getAttribute('role'), 'alert');
	assert.equal(page.get('#le-tabs-paste').getAttribute('aria-haspopup'), 'dialog');
	assert.deepEqual(dialogState(page), {
		detected: '',
		kind: 'le-paste-detected ',
		disabled: true,
		refusal: null
	});
});

test('the dialog names the format as the text is typed, and only then offers to open', async () => {
	const page = await blankPage();
	page.click('#le-tabs-paste');
	const cases = [
		['   ', '', 'le-paste-detected ', true],
		['hello', NOT_DETECTED, 'le-paste-detected none', true],
		[SAMPLES.xkb, '✓ Recognized format: XKB (Linux)', 'le-paste-detected ok', false],
		[SAMPLES.klc, '✓ Recognized format: KLC (Windows)', 'le-paste-detected ok', false],
		['', '', 'le-paste-detected ', true]
	];
	for (const [text, detected, kind, disabled] of cases) {
		page.type('#le-paste-text', text);
		assert.deepEqual(dialogState(page), { detected, kind, disabled, refusal: null }, text);
	}
});

test('a refused text stays in the dialog, the tabs unchanged, until it is edited', async () => {
	const page = await boot();
	await typeOnKey(page, 'KeyA', 'é');
	const before = snapshot(page);
	await page.paste(SAMPLES.emptyXkb);
	assert.equal(open(page), true);
	assert.equal(dialogState(page).refusal, REFUSED);
	assert.equal(page.get('#le-paste-text').value, SAMPLES.emptyXkb);
	assert.deepEqual(snapshot(page), before);
	assert.equal(page.message(), null);
	page.type('#le-paste-text', 'hello');
	assert.equal(dialogState(page).refusal, null);
});

test('Cancel closes the dialog and it opens empty again', async () => {
	const page = await blankPage();
	await page.paste(SAMPLES.emptyXkb);
	page.click('#le-paste-cancel');
	assert.equal(open(page), false);
	assert.equal(page.tabs().length, 1);
	page.click('#le-tabs-paste');
	assert.deepEqual(dialogState(page), {
		detected: '',
		kind: 'le-paste-detected ',
		disabled: true,
		refusal: null
	});
	assert.equal(page.get('#le-paste-text').value, '');
	assert.equal(page.$$('#le-paste-dialog').length, 1);
});

// ====================================
// ======= 2/ What opens ==============
// ====================================

test('a pasted text opens in a new tab after the shown one and closes the dialog', async () => {
	const file = await exported(await boot(), 'toml');
	const keylayout = await exported(await boot(), 'macos_iso');
	const cases = [
		[SAMPLES.rows, 'pasted imported (rows of characters).', 'pasted'],
		[SAMPLES.xkb, 'My XKB imported (XKB (Linux)).', 'My XKB'],
		[file.bytes.toString(), 'pasted.toml opened.', 'My layout (based on Ergopti)'],
		[keylayout.bytes.toString(), 'pasted.keylayout imported without changes.', 'ergopti_custom']
	];
	for (const [text, notice, name] of cases) {
		const page = await blankPage();
		await page.paste(text);
		assert.deepEqual(page.message(), { kind: 'ok', text: notice }, name);
		assert.equal(open(page), false, name);
		assert.deepEqual(page.tabs(), [
			{ name: 'My layout', current: false },
			{ name, current: true }
		]);
		assert.equal(page.get('#le-undo').disabled, true, name);
	}
});

// ============================
// ======= 3/ Drop ============
// ============================

const data = (types, files = [], texts = {}) => ({
	types,
	files,
	getData: (type) => texts[type] || ''
});

test('dragging a file over the editor offers to drop it, and leaving takes the offer back', async () => {
	const page = await blankPage();
	const root = page.get('#layout-editor');
	const over = page.fire(root, 'dragover', { dataTransfer: data(['Files']) });
	assert.equal(over.defaultPrevented, true);
	assert.equal(over.dataTransfer.dropEffect, 'copy');
	assert.equal(root.classList.contains('le-drop-active'), true);
	assert.equal(root.dataset.dropHint, 'Drop layout files to open each one in a new tab');
	page.fire(root, 'dragleave', { relatedTarget: page.get('#le-save') });
	assert.equal(root.classList.contains('le-drop-active'), true);
	page.fire(root, 'dragleave', { relatedTarget: null });
	assert.equal(root.classList.contains('le-drop-active'), false);
});

test('text and links are carried, other drags and drags into a field are left to the browser', async () => {
	const page = await blankPage();
	const root = page.get('#layout-editor');
	for (const type of ['text/plain', 'text/uri-list']) {
		const over = page.fire(root, 'dragover', { dataTransfer: data([type]) });
		assert.equal(over.defaultPrevented, true, type);
	}
	root.classList.remove('le-drop-active');
	for (const event of [
		page.fire(root, 'dragover', { dataTransfer: data(['text/html']) }),
		page.fire(root, 'dragover', {}),
		page.fire(root, 'dragover', { dataTransfer: data(undefined) }),
		page.fire('#le-tabs-import-file', 'dragover', { dataTransfer: data(['Files']) }),
		page.fire('#le-tabs-import-file', 'drop', { dataTransfer: data(['Files']) }),
		page.fire(root, 'drop', { dataTransfer: data(['text/html']) })
	])
		assert.equal(event.defaultPrevented, false);
	assert.equal(root.classList.contains('le-drop-active'), false);
});

test('a dropped link or text reads as a paste, an empty one does nothing', async () => {
	const page = await blankPage();
	const root = page.get('#layout-editor');
	page.fire(root, 'dragover', { dataTransfer: data(['text/plain']) });
	const dropped = page.fire(root, 'drop', {
		dataTransfer: data(['text/uri-list'], [], { 'text/uri-list': SAMPLES.rows })
	});
	assert.equal(dropped.defaultPrevented, true);
	assert.equal(root.classList.contains('le-drop-active'), false);
	assert.equal(page.tabs().length, 2);
	await page.drop('');
	assert.equal(page.tabs().length, 2);
});

test('a refused dropped text is said on the page, with no dialog', async () => {
	const page = await blankPage();
	await page.drop(SAMPLES.emptyXkb);
	assert.deepEqual(page.message(), { kind: 'error', text: REFUSED });
	assert.equal(page.tabs().length, 1);
});

test('dropped files each open in a tab, the unsupported one named', async () => {
	const page = await blankPage();
	await page.drop([
		{ name: 'a.kb', content: SAMPLES.rows },
		{ name: 'notes.md', content: 'x' },
		{ name: 'b.klc', content: utf16(SAMPLES.klc) }
	]);
	assert.deepEqual(page.tabs(), [
		{ name: 'My layout', current: false },
		{ name: 'a', current: true },
		{ name: 'My KLC', current: false }
	]);
	assert.equal(page.message().kind, 'error');
	assert.match(
		page.message().text,
		/^2\slayouts imported, each in its own tab\. Not imported: notes\.md: /
	);
});
