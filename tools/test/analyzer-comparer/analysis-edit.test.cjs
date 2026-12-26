// tools/test/analyzer-comparer/analysis-edit.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer « Edit » Gate
 * DESCRIPTION:
 * « Edit » on a ranking row hands a copy to the app's editor, or on the site
 * keeps it for this tab and opens « Éditer », framed or not; a refused storage
 * is said, another failure surfaces, and a layout gone meanwhile is named.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');
const LIBRARY = ['qwerty', 'azerty', 'bepo'];
const opened = [];
const messages = [];

const tableRow = (page, id) => {
	const button = page.one(`#la-table button[data-edit="${id}"]`);
	let node = button;
	while (node.localName !== 'tr') node = node.parentNode;
	return { button, row: node };
};
const copyOf = (id) => {
	const source = h.libraryOf(id);
	return {
		...source,
		id: `${id}_copy`,
		name: say('mine.copy_name', { name: source.name }),
		origin: 'user'
	};
};

async function mountEdit() {
	const saved = { selected: ['qwerty', 'bepo', 'mine_kept'], selectionChosen: true, imported: [] };
	const page = await mount({
		saved,
		host: {
			openEditor: (layout) => opened.push(layout),
			// A built-in corpus that never arrives: the rows stay as they were.
			loadCorpus: () => new Promise(() => {})
		},
		search: '?lang=en',
		before: (p) => {
			h.harness(LIBRARY);
			const kept = { id: 'mine_kept', name: 'My kept', rows: h.libraryOf('azerty').rows };
			saved.imported.push(kept);
			const key = window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY;
			p.localStorage.setItem(key, JSON.stringify(saved));
		}
	});
	await page.openView('table');
	return page;
}

/** The app's editor takes the copy, and nothing else happens. */
async function checkApp(page) {
	await page.press(tableRow(page, 'qwerty').button);
	assert.equal(opened.length, 1);
	assert.deepEqual(opened[0], copyOf('qwerty'));
	assert.equal(window.LAYOUT_ANALYSIS_FILES.takeEditorHandoff(), null);
	assert.deepEqual(page.location.navigations, []);
	assert.deepEqual(page.posted, []);
}

/** The site: the copy is kept for this tab, then « Éditer » is opened. */
async function checkSite(page) {
	delete window.LAYOUT_ANALYSIS_HOST.openEditor;
	await page.press(tableRow(page, 'bepo').button);
	const handed = window.LAYOUT_ANALYSIS_FILES.takeEditorHandoff();
	assert.deepEqual(handed, JSON.parse(JSON.stringify(copyOf('bepo'))));
	// The editor's page stands beside this one, in the page's language.
	const editor = new URL('../layout_editor/index.html?lang=en', page.location.href);
	assert.deepEqual(page.location.navigations, [editor.href]);
	// Framed by the Studio: it is asked to open « Éditer », the frame stays.
	Object.defineProperty(globalThis, 'parent', {
		configurable: true,
		writable: true,
		value: { postMessage: (data, origin) => messages.push({ data, origin }) }
	});
	await page.press(tableRow(page, 'bepo').button);
	assert.deepEqual(messages, [
		{
			data: { type: window.LAYOUT_ANALYSIS_FILES.OPEN_EDITOR_MESSAGE },
			origin: page.location.origin
		}
	]);
	assert.equal(page.location.navigations.length, 1);
}

/** A storage that refuses is said in words; any other failure surfaces as it is. */
async function checkFailures(page) {
	page.sessionStorage.full = true;
	await page.press(tableRow(page, 'bepo').button);
	assert.equal(page.text('la-status'), say('error.studio_handoff_failed'));
	assert.equal(messages.length, 1);
	assert.equal(page.location.navigations.length, 1);
	page.sessionStorage.full = false;
	const files = window.LAYOUT_ANALYSIS_FILES;
	for (const error of [Object.assign(new Error('other'), { code: 'other' }), undefined]) {
		window.LAYOUT_ANALYSIS_FILES = {
			...files,
			handOffToEditor: () => {
				throw error;
			}
		};
		let caught = 'nothing';
		try {
			tableRow(page, 'bepo').button.click();
		} catch (raised) {
			caught = raised;
		}
		assert.equal(caught, error);
	}
	window.LAYOUT_ANALYSIS_FILES = files;
}

/**
 * A layout removed while the next comparison waits for its corpus is still the
 * user's own row, and « Edit » on it names what is missing.
 */
async function checkRemoved(page) {
	const stale = tableRow(page, 'mine_kept').button;
	h.change(page, 'la-corpus', window.LAYOUT_ANALYSIS_DATA.corpora[0].id);
	Array.from(page.all('#la-layout-list li.la-own'))
		.find((li) => li.querySelector('.la-layout-name').textContent === 'My kept')
		.querySelector('.la-mine-remove')
		.click();
	await h.turns(3);
	h.send(page.$('la-row-name'), 'input');
	assert.ok(tableRow(page, 'mine_kept').row.classList.contains('la-row-mine'));
	assert.ok(!tableRow(page, 'bepo').row.classList.contains('la-row-mine'));
	assert.throws(() => stale.click(), /no compared layout mine_kept/);
}

async function main() {
	const page = await mountEdit();
	await checkApp(page);
	await checkSite(page);
	await checkFailures(page);
	await checkRemoved(page);
	console.log('OK: « Edit » hands the editor a copy, or says why it cannot.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
