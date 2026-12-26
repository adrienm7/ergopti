// tools/test/test-mutation-import-wizard-reading.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Reading Test
 * DESCRIPTION:
 * Every way an export reaches the dialog: picked files and folders, dropped
 * files and folders, a pasted text and the files a host read itself. Each is
 * one source, announced, and what cannot be read is named; nothing is written.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const AHK = '::zq::zed';
const OTHER = '::xy::why';

const read = (count) => text('import.read_done', { count });
const failed = (name) => text('import.read_error', { name });

/** An opened page. */
function opened(options) {
	const page = loadPage(options);
	page.open();
	return page;
}

/** A file that fails when its bytes are asked for. */
const broken = (name, relative) => ({
	...file(name, '', relative),
	arrayBuffer: async () => {
		throw new Error('NotReadableError');
	}
});

/** A dropped file system entry: a file, or a folder whose reader answers in batches. */
function entry(name, content) {
	if (typeof content === 'string')
		return { name, isFile: true, file: (done) => done(file(name, content)) };
	return {
		name,
		isFile: false,
		createReader() {
			const batches = content.map((child) => [child]);
			return { readEntries: (done) => done(batches.shift() || []) };
		}
	};
}

const droppedEntry = (value) => ({ webkitGetAsEntry: () => value });

/** Drops on the zone as a browser does. */
function drop(page, dataTransfer) {
	return page.$('import-drop').dispatch('drop', { dataTransfer });
}

/** Picked files are one source each, and the picker is left empty for the next pick. */
async function checkPickedFiles() {
	const page = opened();
	await page.files(file('mine.ahk', AHK), file('other.ahk', OTHER));
	assert.deepEqual(page.titles(), ['mine.ahk', 'other.ahk']);
	assert.equal(page.status(), read(2));
	assert.equal(page.$('import-files').value, '', 'the same file can be picked again');
	assert.deepEqual(page.record.saves, []);
}

/** A file that cannot be read is named, the others are read, and the next pick starts clean. */
async function checkUnreadable() {
	const page = opened();
	await page.files(broken('gone.ahk'), file('mine.ahk', AHK), broken('lost.ahk'));
	assert.deepEqual(page.titles(), ['mine.ahk']);
	assert.equal(page.status(), `${failed('gone.ahk')} ${failed('lost.ahk')}`);
	await page.files(file('other.ahk', OTHER));
	assert.equal(page.status(), read(2));
}

/** A picked folder is one source named by the folder, with paths below it. */
async function checkPickedFolder() {
	const page = opened();
	const yaml = 'matches:\n  - trigger: ":zz"\n    replace: "zed"\n';
	await page.pick('import-folder', [
		file('base.yml', yaml, 'match/base.yml'),
		file('more.yml', 'matches:\n  - trigger: ":aa"\n    replace: "ay"\n', 'match/sub/more.yml')
	]);
	assert.deepEqual(page.titles(), ['match']);
	assert.deepEqual(
		page.rows().map((row) => [row[1], row[3]]),
		[
			[':zz', text('import.category_new', { name: 'Imported' })],
			[':aa', text('import.category_new', { name: 'sub / more' })]
		]
	);
	assert.equal(page.$('import-folder').value, '');
	assert.equal(page.status(), read(1));

	await page.pick('import-folder', []);
	assert.equal(page.titles().length, 1, 'an empty pick adds nothing');

	await page.pick('import-folder', [file('one.yml', yaml, 'lone/one.yml')]);
	assert.equal(page.titles()[1], 'lone', 'a folder of one file is read too');
}

/** While files are over the zone it says they will be copied, and it stops when they leave. */
async function checkDragOver() {
	const page = opened();
	const zone = page.$('import-drop');
	const dataTransfer = {};
	const over = await zone.dispatch('dragover', { dataTransfer });
	assert.equal(over.defaultPrevented, true, 'the browser does not open the file itself');
	assert.equal(dataTransfer.dropEffect, 'copy');
	assert.equal(zone.className, 'import-drop over');
	await zone.dispatch('dragleave', {});
	assert.equal(zone.className, 'import-drop');
}

/** Dropped folders and files are one source each, read with their tree in name order. */
async function checkDroppedEntries() {
	const page = opened();
	const zone = page.$('import-drop');
	await zone.dispatch('dragover', { dataTransfer: {} });
	const folder = entry('scripts', [
		entry('b.ahk', '::bbb::two'),
		entry('sub', [entry('c.ahk', '::ccc::three')]),
		entry('a.ahk', '::aaa::one')
	]);
	const event = await drop(page, {
		items: [droppedEntry(folder), droppedEntry(entry('mine.ahk', AHK))],
		files: []
	});
	assert.equal(event.defaultPrevented, true);
	assert.equal(zone.className, 'import-drop');
	assert.deepEqual(page.titles(), ['scripts', 'mine.ahk']);
	assert.deepEqual(
		page.rows().map((row) => row[1]),
		['aaa', 'bbb', 'ccc', 'zq']
	);
	assert.equal(page.status(), read(2));
}

/** The folders inside a dropped folder name its categories, as when the folder is picked. */
async function checkDroppedTree() {
	const page = opened();
	const yaml = 'matches:\n  - trigger: ":zz"\n    replace: "zed"\n';
	const tree = entry('match', [entry('sub', [entry('more.yml', yaml)])]);
	await drop(page, { items: [droppedEntry(tree)] });
	assert.equal(page.rows()[0][3], text('import.category_new', { name: 'sub / more' }));
}

/** A lone dropped file entry is named after itself. */
async function checkDroppedFileEntry() {
	const page = opened();
	await drop(page, { items: [droppedEntry(entry('solo.csv', 'trigger,replacement\nzq,zed\n'))] });
	assert.deepEqual(page.titles(), ['solo.csv']);
	assert.equal(page.rows()[0][1], 'zq');
}

/** Where the browser gives no entries, the dropped files are read. */
async function checkDroppedFiles() {
	for (const items of [
		undefined,
		[],
		[{}],
		[droppedEntry(null)],
		[droppedEntry(entry('mine.ahk', AHK)), droppedEntry(null)]
	]) {
		const page = opened();
		await drop(page, { items, files: [file('mine.ahk', AHK), file('other.ahk', OTHER)] });
		assert.deepEqual(page.titles(), ['mine.ahk', 'other.ahk']);
		assert.equal(page.status(), read(2));
	}
}

/** A dropped folder that cannot be listed is named. */
async function checkDroppedUnreadable() {
	const page = opened();
	const locked = {
		name: 'locked',
		isFile: false,
		createReader: () => ({ readEntries: (_, reject) => reject(new Error('denied')) })
	};
	const gone = { name: 'gone.ahk', isFile: true, file: (_, reject) => reject(new Error('gone')) };
	await drop(page, { items: [droppedEntry(locked), droppedEntry(gone)] });
	assert.equal(page.status(), `${failed('locked')} ${failed('gone.ahk')}`);
	assert.deepEqual(page.titles(), []);
}

/** A pasted text is one source; an empty box does nothing. */
async function checkPaste() {
	const page = opened();
	await page.paste('  \n ');
	assert.deepEqual(page.titles(), []);
	assert.equal(page.status(), '');
	assert.equal(page.$('import-paste-text').value, '  \n ');

	await page.paste('trigger,replacement\nzq,Zoë\n');
	assert.deepEqual(page.titles(), [text('import.pasted_name')]);
	assert.equal(page.rows()[0][2], 'Zoë');
	assert.equal(page.$('import-paste-text').value, '', 'the box is emptied');
	assert.equal(page.status(), read(1));
	assert.deepEqual(page.record.saves, []);
}

/** The files a host read for the page are read like picked ones, and its failures named. */
async function checkHostFiles() {
	const page = opened({ hostPicks: true });
	const data = Buffer.from('::zq::Zoë €').toString('base64');
	await page.context.importFiles({
		ok: true,
		files: [{ name: 'mine.ahk', data }],
		unread: ['big.bin']
	});
	assert.deepEqual(page.titles(), ['mine.ahk']);
	assert.equal(page.rows()[0][2], 'Zoë €');
	assert.equal(page.status(), failed('big.bin'));

	for (const answer of [undefined, null, { ok: false, files: [], unread: ['x'] }, { ok: 1 }])
		await page.context.importFiles(answer);
	assert.deepEqual(page.titles(), ['mine.ahk']);
	assert.equal(page.status(), failed('big.bin'), 'a canceled pick says nothing new');
}

run('ok - import wizard reading: 11 checks', async () => {
	await checkPickedFiles();
	await checkUnreadable();
	await checkPickedFolder();
	await checkDragOver();
	await checkDroppedEntries();
	await checkDroppedTree();
	await checkDroppedFileEntry();
	await checkDroppedFiles();
	await checkDroppedUnreadable();
	await checkPaste();
	await checkHostFiles();
});
