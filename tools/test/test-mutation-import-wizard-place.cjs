// tools/test/test-mutation-import-wizard-place.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Place Test
 * DESCRIPTION:
 * Where things are and stay in the dialog: the path of a line inside a dropped
 * folder, the focus when its control is gone, the choice made on one of two
 * rows of the same snippet, and a tool that keeps its data in two folders.
 *
 * FEATURES & RATIONALE:
 * 1. A button does not take the focus when clicked in a WebKit view, so the
 *    focused list can be the one a redraw removes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const csv = (name, ...rows) => file(name, ['trigger,replacement', ...rows, ''].join('\n'));

/** An opened page. */
function opened(options) {
	const page = loadPage(options);
	page.open();
	return page;
}

/** A line of a file at the root of a dropped folder is named from that folder. */
async function checkDroppedPath() {
	const page = opened();
	const content = csv('x.csv', ',nothing', 'zq,zed');
	const child = { name: 'x.csv', isFile: true, file: (done) => done(content) };
	const batches = [[child]];
	const folder = {
		name: 'exports',
		isFile: false,
		createReader: () => ({ readEntries: (done) => done(batches.shift() || []) })
	};
	await page.$('import-drop').dispatch('drop', {
		dataTransfer: { items: [{ webkitGetAsEntry: () => folder }], files: [] }
	});
	const skipped = page.all('li', page.$('import-skipped-0')).map((line) => line.textContent);
	assert.equal(skipped.length, 1);
	assert.ok(skipped[0].startsWith('x.csv:2 '), skipped[0]);
}

/** A focused list that goes hands the focus to the one before it, never to a later one. */
async function checkFocusBefore() {
	const page = opened();
	await page.files(
		csv('a.csv', 'zqa,a'),
		csv('b.csv', 'zqb,b'),
		file('keyd.conf', '[ids]\n*\n[main]\ncapslock = esc\n'),
		csv('c.csv', 'zqc,c')
	);
	page.$('import-format-1').focus();
	await page.$('import-remove-0').dispatch('click');
	assert.equal(page.doc.activeElement.id, 'import-format-0');
}

/** The choice made on the first of two rows of one snippet survives a redraw. */
async function checkTwinChoice() {
	const page = opened();
	await page.files(
		file('base.yml', 'matches:\n  - triggers: [":zz", ":zz"]\n    replace: "zed"\n')
	);
	assert.equal(page.rows().length, 2);
	await page.choose('import-resolution-0-0', 'off');
	await page.choose('import-category', 'Work');
	assert.equal(page.rows()[0][4], 'off');
}

/** Two folders of one tool are both listed, apart. */
function checkTwoFolders() {
	const page = loadPage({ platform: 'linux' });
	const tool = page.context.HOTSTRING_IMPORT.catalogueEntry('espanso');
	tool.locations.linux.push({ base: 'HOME', segments: ['snippets'] });
	page.open();
	const isolated = (path) => `\u2066${path}\u2069`;
	const path = ['$XDG_CONFIG_HOME/espanso/match', '~/snippets'].map(isolated).join(', ');
	const lines = page.all('li', page.all('.import-where')[0]).map((item) => item.textContent);
	assert.ok(lines.includes(text('import.where_folder', { tool: tool.name, path })));
}

run('ok - import wizard place: 4 checks', async () => {
	await checkDroppedPath();
	await checkFocusBefore();
	await checkTwinChoice();
	checkTwoFolders();
});
