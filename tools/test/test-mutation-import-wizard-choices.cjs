// tools/test/test-mutation-import-wizard-choices.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Choices Test
 * DESCRIPTION:
 * A choice the user made for a row stays on that row of that source through
 * every redraw of the preview: another source read or removed, the category
 * changed, an advice followed. It is never handed to a row of another source,
 * and what is imported is what was chosen. Same page on Windows, macOS and
 * Linux.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text } = require('./support/mutation-import-wizard-page.cjs');

const csv = (name, ...rows) => file(name, ['trigger,replacement', ...rows, ''].join('\n'));

/** An opened page. */
function opened(options) {
	const page = loadPage(options);
	page.open();
	return page;
}

const choice = (page, group, row) => page.$(`import-resolution-${group}-${row}`);

/** Every choice on screen, by trigger in screen order. */
const choices = (page) => page.rows().map((row) => `${row[1]}=${row[4]}`);

/** The triggers and outputs the import wrote. */
function written(page) {
	assert.equal(page.record.saves.length, 1);
	return page.record.saves[0].flatMap((section) =>
		section.entries.map(
			(entry) => `${entry.trigger}=${entry.output}${entry.enabled === false ? ' off' : ''}`
		)
	);
}

/** Removing a source keeps the choices of the sources left, and leaks none of its own. */
async function checkRemoval() {
	const page = opened();
	await page.files(csv('a.csv', 'zqa,one'), csv('b.csv', 'zqa,two', 'zqb,three', 'zqc,four'));
	await page.choose('import-resolution-0-0', 'leave');
	await page.choose('import-resolution-1-1', 'leave');
	await page.choose('import-resolution-1-2', 'off');
	await page.press(text('import.remove_source'), page.all('header')[0]);
	assert.deepEqual(choices(page), ['zqa=add', 'zqb=leave', 'zqc=off']);
	await page.press(text('import.confirm', { count: 2 }));
	assert.deepEqual(written(page), ['zqa=two', 'zqc=four off']);
}

/** Reading more and changing the category keep every choice. */
async function checkRedraws() {
	const page = opened({
		data: { sections: [{ name: 's', entries: [{ trigger: 'zqd', output: 'mine' }] }] }
	});
	await page.files(csv('a.csv', 'zqa,one', 'zqd,theirs'));
	await page.choose('import-resolution-0-0', 'off');
	await page.choose('import-resolution-0-1', 'rename');
	await page.files(csv('b.csv', 'zqb,two'));
	await page.choose('import-category', 'Work');
	assert.deepEqual(choices(page), ['zqa=off', 'zqd=rename', 'zqb=add']);
	assert.equal(choice(page, 0, 1).value, 'rename');
}

/** A row whose status changes takes the default of what it became, not the old choice. */
async function checkStatusChange() {
	const page = opened();
	await page.files(csv('a.csv', 'zqa,one'), csv('b.csv', 'zqa,two'));
	await page.choose('import-resolution-1-0', 'rename');
	await page.press(text('import.remove_source'), page.all('header')[0]);
	assert.deepEqual(choices(page), ['zqa=add']);
}

/** Rows left out by an advice move the others up, and each keeps its own choice. */
async function checkAdviceKeeps() {
	const page = opened();
	await page.files(csv('a.csv', 'zqa,same text', 'zqb,same text', 'zqc,other'));
	await page.choose('import-resolution-0-2', 'off');
	await page.press(text('import.advice.keep_one', { trigger: 'zqa' }));
	assert.deepEqual(choices(page), ['zqa=add', 'zqc=off']);
}

/** Two rows of one trigger on one line of a source each keep their own choice. */
async function checkTwins() {
	const page = opened();
	await page.paste('::zqa::one\n::zqa::two');
	await page.files(csv('a.csv', 'zqb,x'));
	const before = choices(page);
	await page.choose('import-category', 'Work');
	assert.deepEqual(choices(page), before);
}

(async () => {
	await checkRemoval();
	await checkRedraws();
	await checkStatusChange();
	await checkAdviceKeeps();
	await checkTwins();
	console.log('ok - import wizard choices: 5 checks');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
