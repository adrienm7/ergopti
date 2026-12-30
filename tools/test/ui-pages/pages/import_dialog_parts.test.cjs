// tools/test/ui-pages/pages/import_dialog_parts.test.cjs

/**
 * ==============================================================================
 * MODULE: Import Dialog Parts Test
 * DESCRIPTION:
 * What every part of the import dialog relies on: its texts, its elements, its
 * clipboard, the files a source holds, and what an imported tap or hold becomes
 * in the settings.
 *
 * ROOT CAUSE ENCODED:
 * A setting this system does not have, written all the same, would leave a key
 * that does nothing; the import must say why it cannot be kept instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { Remap, catalog, plain, page: library } = require('../../support/mutation-import-plan.cjs');
const { loadPage, text, run } = require('../../support/mutation-import-wizard-page.cjs');

/** The dialog's own functions, in an opened page. */
function dialog(options) {
	const page = loadPage(options);
	page.open();
	return { page, parts: vm.runInContext('HOTSTRING_IMPORT_WIZARD_PARTS', page.context) };
}

/** A text no locale has is a mistake of the page, never shown as « null ». */
function checkTexts() {
	const { parts } = dialog();
	assert.equal(parts.t('import.confirm', { count: 3 }), text('import.confirm', { count: 3 }));
	assert.throws(() => parts.t('import.no_such_text'), /missing locale key import\.no_such_text/);
}

/** An attribute without a value is left out, « true » is one without a text. */
function checkElements() {
	const { parts } = dialog();
	const node = parts.el('button', { title: null, lang: undefined, hidden: false, disabled: true });
	assert.deepEqual(
		['title', 'lang', 'hidden', 'disabled'].map((name) => node.getAttribute(name)),
		[null, null, null, '']
	);
}

/** Without the clipboard of a secure page, the copy goes through a field of the dialog. */
async function checkCopy() {
	const { page, parts } = dialog({ clipboard: false });
	const { doc } = page;
	const modal = doc.getElementById(parts.MODAL_ID);
	const copy = doc.execCommand;
	const fields = () => page.all('textarea', modal).filter((field) => field.value === 'my report');
	let inside = 0;
	doc.execCommand = (command) => {
		inside = fields().length;
		// A browser gives the focus to the field it copies from.
		fields()[0].focus();
		return copy.call(doc, command);
	};
	const opener = page.$('import-choose-files');
	opener.focus();
	await parts.copy('my report', 'copied');
	assert.equal(inside, 1, 'the page behind the dialog takes no selection');
	assert.equal(page.status(), 'copied');
	assert.ok(doc.activeElement === opener, 'the focus is back where it was');
	assert.equal(fields().length, 0, 'the field is gone');

	// A document may have no focused element at all.
	Object.defineProperty(doc, 'activeElement', { get: () => null });
	doc.execCommand = () => false;
	await parts.copy('my report', 'copied');
	assert.equal(page.status(), text('import.copy_failed'));
}

/** A large export is decoded once, whatever asks for its text. */
function checkFiles() {
	const fresh = library();
	const parts = fresh.run('HOTSTRING_IMPORT_PARTS');
	const decode = parts.decodeText;
	let decoded = 0;
	parts.decodeText = (bytes) => ((decoded += 1), decode(bytes));
	const bytes = new Uint8Array(Buffer.from('trigger'));
	const [first] = parts.makeSource('a', [{ path: 'a.txt', bytes }]).files;
	assert.deepEqual([first.text, first.text, first.replaced], ['trigger', 'trigger', false]);
	const [second] = parts.makeSource('b', [{ path: 'b.txt', bytes }]).files;
	assert.deepEqual([second.replaced, second.replaced, second.text], [false, false, 'trigger']);
	assert.equal(decoded, 2);
}

/** A setting is kept only where it exists. */
function checkSettings() {
	const without = (field, value) => ({
		...catalog,
		[field]: new Set([...catalog[field]].filter((entry) => entry !== value))
	});
	const judged = (item, rules) =>
		plain(Remap.judge({ where: '', kind: 'remap', key: 'fn', ...item }, rules));
	assert.equal(judged({ tap: 'none' }, without('actions', 'none')).setting.tap_action, 'none');
	const [layer] = catalog.layers;
	const held = { tap: 'escape', hold: { layer } };
	assert.equal(judged(held, catalog).setting.hold_layer, layer);
	const refused = judged(held, without('layers', layer));
	assert.deepEqual([refused.maps, refused.reason], [false, 'layer_not_available']);
}

run('PASS import dialog parts (texts, elements, clipboard, files, settings)', async () => {
	checkTexts();
	checkElements();
	await checkCopy();
	checkFiles();
	checkSettings();
});
