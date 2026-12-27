// tools/test/test-mutation-import-wizard-finish.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Finish Test
 * DESCRIPTION:
 * Importing writes exactly the chosen rows through the editor's save, once, in
 * the editor's order; undo takes it back in one step and leaves what the user
 * edited since; closing without importing writes nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, plain, run } = require('./support/mutation-import-wizard-page.cjs');

const csv = (name, ...rows) => file(name, ['trigger,replacement', ...rows, ''].join('\n'));
const DATA = {
	sections: [{ name: 'work', description: 'Work', entries: [{ trigger: 'zqm', output: 'mine' }] }]
};

/** An opened page holding the files. */
async function previewed(files, options) {
	const page = loadPage({ data: DATA, ...options });
	page.open();
	await page.files(...files);
	return page;
}

const confirmLabel = (count) => text('import.confirm', { count });
const written = (sections) =>
	sections.map((section) => [
		section.description || section.name,
		section.entries.map(
			(entry) => `${entry.trigger}=${entry.output}${entry.enabled === false ? ' off' : ''}`
		)
	]);

/** The button counts the rows that will be written: kept and left out ones are not. */
async function checkCount() {
	const page = await previewed([csv('a.csv', 'zqb,two', 'zqa,one', 'zqm,theirs', 'zqc,three')]);
	const confirm = page.$('import-confirm');
	assert.equal(confirm.textContent, confirmLabel(3));
	await page.choose('import-resolution-0-0', 'leave');
	assert.equal(confirm.textContent, confirmLabel(2));
	await page.choose('import-resolution-0-2', 'replace');
	assert.equal(confirm.textContent, confirmLabel(3));
	await page.choose('import-resolution-0-2', 'keep');
	await page.choose('import-resolution-0-1', 'leave');
	await page.choose('import-resolution-0-3', 'leave');
	assert.equal(confirm.textContent, text('import.nothing'));
	assert.equal(confirm.disabled, true);
	await confirm.click();
	assert.deepEqual(page.record.saves, []);
}

/** Importing writes the chosen rows, says what it did and empties the preview. */
async function checkConfirm() {
	const page = await previewed(
		[csv('a.csv', 'zqb,two', 'zqa,one', 'zqm,theirs', 'zqc,three', 'zqd,four')],
		{ compare: (a, b) => b.trigger.localeCompare(a.trigger) }
	);
	await page.choose('import-resolution-0-2', 'rename');
	await page.choose('import-resolution-0-3', 'leave');
	await page.choose('import-resolution-0-4', 'off');
	await page.press(confirmLabel(4));
	assert.equal(page.record.saves.length, 1);
	const [saved] = page.record.saves;
	assert.deepEqual(written(saved), [
		['Work', ['zqm=mine']],
		[
			text('import.default_category'),
			['zqm2=theirs', 'zqd=four off', 'zqb=two', 'zqa=one'].sort().reverse()
		]
	]);
	assert.equal(page.$('import-groups').childNodes.length, 0);
	assert.equal(page.$('import-confirm').disabled, true);
	assert.equal(page.$('import-confirm').textContent, text('import.nothing'));
	assert.equal(page.$('import-undo').hidden, false);
	assert.equal(
		page.status(),
		text('import.done', { added: 3, replaced: 0, renamed: 1, categories: 1 })
	);
	await page.$('import-confirm').click();
	assert.equal(page.record.saves.length, 1, 'a second press writes nothing');
}

/** Undo puts the hotstrings back and goes away; there is nothing to undo twice. */
async function checkUndo() {
	const page = await previewed([csv('a.csv', 'zqa,one', 'zqm,theirs')]);
	await page.choose('import-resolution-0-1', 'replace');
	await page.press(confirmLabel(2));
	await page.press(text('import.undo'));
	assert.equal(page.record.saves.length, 2);
	assert.deepEqual(plain(page.port.data().sections), DATA.sections);
	assert.equal(page.$('import-undo').hidden, true);
	assert.equal(page.status(), text('import.undone'));
	await page.$('import-undo').click();
	assert.equal(page.record.saves.length, 2);
}

/** A row the user edited since the import stays, and is counted. */
async function checkUndoEdited() {
	const page = await previewed([csv('a.csv', 'zqa,one', 'zqb,two')]);
	await page.press(confirmLabel(2));
	const added = page.port.data().sections[1];
	// The editor saves an edited row as a new object in the same place.
	const at = added.entries.findIndex((entry) => entry.trigger === 'zqa');
	added.entries[at] = { ...plain(added.entries[at]), output: 'edited' };
	await page.press(text('import.undo'));
	assert.equal(page.status(), text('import.undone_edited', { count: 1 }));
	assert.deepEqual(written(plain(page.port.data().sections))[1][1], ['zqa=edited']);
}

/** After an import the next one starts from nothing, answers to advice included. */
async function checkNextImport() {
	const page = await previewed([csv('a.csv', 'zqa,same text', 'zqb,same text', 'the,them')]);
	await page.press(text('import.advice.keep_one', { trigger: 'zqa' }));
	await page.press(text('import.advice.use_suggestion', { suggestion: 'the★' }));
	await page.press(confirmLabel(2));
	await page.press(text('import.undo'));
	await page.files(csv('a.csv', 'zqa,same text', 'zqb,same text', 'the,them'));
	assert.deepEqual(
		page.rows().map((row) => row[1]),
		['zqa', 'zqb', 'the']
	);
	assert.equal(page.status(), text('import.read_done', { count: 1 }));
}

/** Closing with a preview on screen writes nothing, and the preview is still there. */
async function checkCancel() {
	const page = await previewed([csv('a.csv', 'zqa,one')]);
	await page.press(text('common.close'));
	page.open();
	assert.deepEqual(page.titles(), ['a.csv']);
	await page.$('import-modal').dispatch('keydown', { key: 'Escape' });
	assert.deepEqual(page.record.saves, []);
	assert.deepEqual(plain(page.port.data()), DATA);
}

/** Removing a source takes its rows out; the focus goes to the nearest source left. */
async function checkRemove() {
	const page = await previewed([
		csv('a.csv', 'zqa,1'),
		csv('b.csv', 'zqb,2'),
		csv('c.csv', 'zqc,3')
	]);
	const remove = (index) => page.$(`import-remove-${index}`);
	await remove(1).click();
	assert.deepEqual(page.titles(), ['a.csv', 'c.csv']);
	assert.ok(page.doc.activeElement === remove(1), 'the same place');
	await remove(1).click();
	assert.ok(page.doc.activeElement === remove(0), 'the one before');
	await remove(0).click();
	assert.deepEqual(page.titles(), []);
	assert.ok(page.doc.activeElement === page.$('import-choose-files'));
	assert.equal(page.$('import-confirm').disabled, true);
	assert.deepEqual(page.record.saves, []);
}

/** A redraw leaves a focus it did not take away where it was, and removed notes stay gone. */
async function checkFocusUntouched() {
	const page = await previewed([csv('a.csv', 'zqa,1'), csv('b.csv', ',none')]);
	// The focus is on nothing, as after a click on the page's background.
	page.doc.focused = null;
	await page.choose('import-format-0', 'atext');
	assert.ok(page.doc.activeElement === page.doc.body, 'no focus is taken');
	const [paste] = page.buttons(text('import.paste_read'));
	paste.focus();
	await page.choose('import-category', 'Later');
	assert.ok(page.doc.activeElement === paste);
	page.$('import-skipped-1').open = true;
	await page.$('import-remove-1').click();
	assert.deepEqual(page.titles().slice(-1), ['a.csv']);
}

/** A redraw keeps the focused list, the opened notes and a focus that was elsewhere. */
async function checkPlaceKept() {
	const page = await previewed([csv('a.csv', 'zqa,1', ',none'), csv('b.csv', ',none')]);
	page.$('import-skipped-0').open = true;
	page.$('import-resolution-0-0').focus();
	await page.choose('import-resolution-0-0', 'off');
	assert.equal(page.doc.activeElement.id, 'import-resolution-0-0');
	assert.equal(page.$('import-skipped-0').open, true);
	assert.equal(page.$('import-skipped-1').open, false);
	page.$('import-category').focus();
	await page.choose('import-category', 'Later');
	assert.ok(page.doc.activeElement === page.$('import-category'), 'focus outside is left alone');
	await page.$('import-remove-1').click();
	assert.equal(page.$('import-skipped-0').open, true, 'the source left keeps its notes opened');
	assert.ok(page.$('import-skipped-1') === null);
}

run('ok - import wizard finish: 9 checks', async () => {
	await checkCount();
	await checkConfirm();
	await checkUndo();
	await checkUndoEdited();
	await checkNextImport();
	await checkCancel();
	await checkRemove();
	await checkFocusUntouched();
	await checkPlaceKept();
});
