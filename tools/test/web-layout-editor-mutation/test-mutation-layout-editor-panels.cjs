// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-panels.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Navigation, Sticker, Version and Help Panels
 * DESCRIPTION:
 * What the four secondary panels show and keep: a sticker size left empty, a
 * version name still being typed, the view a restore goes back to, how a
 * comparison is laid out and what each help topic says.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { typeOnKey, exported } = require('../lib/mutation-layout-editor-open-save.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }');

const attributes = (node, names) => names.map((name) => node.getAttribute(name));

async function tool(id, page) {
	const shown = page || (await boot());
	await shown.openTool(id);
	return shown;
}

/** Types in a field without leaving it, which a browser commits on blur. */
function typing(page, selector, text) {
	page.type(selector, text, { change: false });
	const field = page.get(selector);
	field.addEventListener('blur', () => page.fire(field, 'change'));
}

async function saveVersion(page, name) {
	await tool('versions', page);
	page.type('#le-version-name', name);
	page.click('#le-version-save');
	await page.settle();
}

// ====================================
// ======= 1/ Navigation and help =====
// ====================================

test('the navigation panel explains itself and offers a held key and a file', async () => {
	const page = await tool('navigation');
	const panel = page.get('#le-navigation');
	assert.equal(panel.getAttribute('class'), 'le-panel');
	assert.equal(panel.querySelector('h2').textContent, page.t('layout_editor.tools.navigation'));
	const note = panel.querySelector('p');
	assert.deepEqual(
		[note.getAttribute('class'), note.textContent],
		['le-note', page.t('layout_editor.nav.note')]
	);
	const hold = page.get('#le-nav-hold');
	assert.equal(hold.options[0].textContent, page.t('layout_editor.nav_hold_placeholder'));
	const label = hold.parentNode;
	assert.equal(label.getAttribute('class'), 'le-inline');
	assert.ok(label.textContent.startsWith(page.t('layout_editor.nav_hold')));
	assert.equal(label.parentNode.getAttribute('class'), 'le-buttons');
	const button = page.get('#le-nav-import');
	assert.deepEqual(
		[button.getAttribute('type'), button.textContent],
		['button', page.t('layout_editor.btn.nav_import')]
	);
	page.click(button);
	assert.equal(page.pickers.at(-1).id, 'le-nav-file');
});

test('the sticker panel starts with no size and offers to print', async () => {
	const page = await tool('stickers');
	const size = page.get('#le-sticker-mm');
	assert.equal(size.value, '');
	assert.equal(size.getAttribute('type'), 'number');
	const label = size.parentNode;
	assert.equal(label.getAttribute('class'), 'le-inline');
	assert.ok(label.textContent.startsWith(page.t('layout_editor.sticker.size')));
	assert.equal(label.parentNode.getAttribute('class'), 'le-buttons');
	assert.equal(page.get('#le-sticker-tool').getAttribute('class'), 'le-panel');
	assert.deepEqual(attributes(page.get('#le-print'), ['type', 'class']), ['button', 'primary']);
});

test('the help panel gives each task its own named section', async () => {
	const page = await tool('help');
	const panel = page.get('#le-help');
	assert.equal(panel.getAttribute('class'), 'le-panel le-help');
	assert.equal(panel.querySelector('h2').textContent, page.t('layout_editor.tools.help'));
	const notes = panel.children.filter((node) => node.localName === 'p');
	assert.deepEqual(
		notes.map((node) => [node.getAttribute('class'), node.textContent]),
		[
			['le-note', page.t('layout_editor.help.intro')],
			['le-note', page.t('layout_editor.help.credit')]
		]
	);
	for (const section of panel.children.filter((node) => node.localName === 'section')) {
		assert.equal(section.getAttribute('class'), 'le-help-topic');
		assert.equal(section.getAttribute('aria-labelledby'), section.children[0].id);
	}
});

// ================================
// ======= 2/ Versions ============
// ================================

test('a version name still being typed names the version saved', async () => {
	const page = await tool('versions');
	typing(page, '#le-version-name', 'Kept');
	// As Safari does: pressing a button leaves the focus in the field.
	page.fire('#le-version-save', 'click');
	await page.settle();
	assert.deepEqual(page.message(), { kind: 'ok', text: 'Version « Kept » saved.' });
});

test('restoring keeps a name being typed and shows the base layer again', async () => {
	const page = await openSource(BASE + layer('shift', ['shift'], 'KeyB = { text = "B" }'));
	await saveVersion(page, 'one');
	page.click('#le-layerbar [data-layer="shift"]');
	typing(page, '#le-version-name', 'Next');
	const restore = page
		.$$('#le-versions-table button')
		.find((button) => button.textContent === page.t('layout_editor.versions.restore'));
	page.fire(restore, 'click');
	await page.settle();
	assert.equal(page.get('#le-version-name').value, 'Next');
	assert.equal(page.get('#le-layerbar [data-layer="base"]').getAttribute('aria-selected'), 'true');
});

/** Opens the comparison of the only saved version with the layout shown. */
async function compare(page) {
	await tool('versions', page);
	const button = page
		.$$('#le-versions-table button')
		.find((entry) => entry.textContent === page.t('layout_editor.versions.compare'));
	page.click(button);
	await page.settle();
	return page.get('#le-version-diff');
}

test('a comparison is a titled block of notes, the same or not', async () => {
	const page = await boot();
	await saveVersion(page, 'one');
	const same = await compare(page);
	assert.equal(same.getAttribute('class'), 'le-version-diff');
	assert.equal(same.querySelector('p').getAttribute('class'), 'le-note');
	await typeOnKey(page, 'KeyA', 'é');
	const other = page.get('#le-version-diff');
	assert.equal(other.getAttribute('class'), 'le-version-diff');
	assert.equal(page.get('#le-version-diff p').getAttribute('class'), 'le-note');
});

test('a layer the layout lost is named as the version had it', async () => {
	const page = await openSource(BASE + layer('shift', ['shift'], 'KeyB = { text = "B" }'));
	await saveVersion(page, 'one');
	await tool('layers', page);
	page.click('#le-layerbar [data-layer="shift"]');
	page.click('#le-layer-remove');
	const diff = await compare(page);
	const cells = diff.querySelectorAll('tbody tr td');
	assert.equal(cells[0].textContent, page.t('layout_editor.fill.level.shift'));
});

test('the branch drawn before a version is kept from a screen reader', async () => {
	const page = await boot();
	await saveVersion(page, 'one');
	await typeOnKey(page, 'KeyA', 'é');
	await saveVersion(page, 'two');
	assert.equal(page.get('.le-version-branch').getAttribute('aria-hidden'), 'true');
});

test('an imported file compared with its conversion only says that they differ', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await boot();
	await page.openFile('k.keylayout', file.bytes);
	await saveVersion(page, 'one');
	page.click('#le-convert');
	page.answer(true);
	const diff = await compare(page);
	assert.equal(diff.getAttribute('class'), 'le-version-diff');
	const note = diff.querySelector('p');
	assert.deepEqual(
		[note.getAttribute('class'), note.textContent],
		['le-note', page.t('layout_editor.versions.differs_preserved')]
	);
});

test('the layers tool heads the panel that holds its two forms', async () => {
	const page = await tool('layers');
	const panel = page.get('#le-layers');
	assert.equal(panel.querySelector('h2').textContent, page.t('layout_editor.tools.layers'));
	assert.equal(page.get('#le-layer-add-form').parentNode.getAttribute('class'), 'le-subpanels');
});
