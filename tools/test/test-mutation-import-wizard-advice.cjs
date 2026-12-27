// tools/test/test-mutation-import-wizard-advice.cjs

/**
 * ==============================================================================
 * MODULE: Import Wizard Advice Test
 * DESCRIPTION:
 * The advice shown above the preview and what each button does when pressed:
 * use the suggested trigger, import only one of the triggers of a text, or turn
 * a trigger that would never fire off. Nothing is written by any of them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage, file, text, run } = require('./support/mutation-import-wizard-page.cjs');

const csv = (name, ...rows) => file(name, ['trigger,replacement', ...rows, ''].join('\n'));
const JOIN = ' », « ';

/** An opened page holding the files. */
async function previewed(files, data) {
	const page = loadPage({ data });
	page.open();
	await page.files(...files);
	return page;
}

/** The advice on screen, as each line reads. */
const advice = (page) =>
	page
		.all('.import-advice')
		.flatMap((panel) => page.all('span', panel))
		.map((line) => line.textContent);

const line = (code, values) => `${text('import.advice.' + code, values)} `;
const triggers = (page) => page.rows().map((row) => row[1]);
const resolutions = (page) => page.rows().map((row) => row[4]);
const existing = (...entries) => ({ sections: [{ name: 's', description: 'S', entries }] });

/** No advice, no panel. */
async function checkNone() {
	const page = await previewed([csv('a.csv', 'zqa★,one')]);
	assert.equal(page.all('.import-advice').length, 0);
}

/** The panel is titled and explains each finding, with its action numbered. */
async function checkPanel() {
	const page = await previewed([csv('a.csv', 'zqa,same text', 'zqb,same text', 'the,them')]);
	const [panel] = page.all('.import-advice');
	const code = 'import.advice.';
	assert.deepEqual(page.outline(panel), [
		'section class="import-group import-advice" aria-labelledby="import-advice-title"',
		`  h3 id="import-advice-title" | ${text(code + 'title')}`,
		`  p | ${text(code + 'hint')}`,
		'  ul',
		'    li',
		`      span | ${line('same_text', { triggers: `zqa${JOIN}zqb` })}`,
		`      button type="button" class="btn btn-sm btn-s" id="import-advice-0" | ${text(code + 'keep_one', { trigger: 'zqa' })}`,
		'    li',
		`      span | ${line('common_word', { trigger: 'the', word: 'the' })}`,
		`      button type="button" class="btn btn-sm btn-s" id="import-advice-1" | ${text(code + 'use_suggestion', { suggestion: 'the★' })}`
	]);
	assert.ok(page.$('import-groups').childNodes[0] === panel, 'the advice comes first');
}

/** « Use X » changes the trigger of every row that has it, then says so. */
async function checkUseSuggestion() {
	const page = await previewed([csv('a.csv', 'the,them', 'zqa,x'), csv('b.csv', 'the,other')]);
	const [use] = page.buttons(text('import.advice.use_suggestion', { suggestion: 'the★' }));
	await use.click();
	assert.deepEqual(triggers(page), ['the★', 'zqa', 'the★']);
	assert.equal(page.status(), text('import.advice.applied'));
	assert.deepEqual(advice(page), []);
	await page.choose('import-category', 'Work');
	assert.deepEqual(triggers(page), ['the★', 'zqa', 'the★'], 'the answer survives a redraw');
	assert.deepEqual(page.record.saves, []);
}

/** « Import only X » leaves out every other trigger of that text. */
async function checkKeepFirst() {
	const page = await previewed([csv('a.csv', 'zqa,same', 'zqb,same', 'zqc,same', 'zqd,else')]);
	await page.press(text('import.advice.keep_one', { trigger: 'zqa' }));
	assert.deepEqual(triggers(page), ['zqa', 'zqd']);
	assert.equal(page.status(), text('import.advice.applied'));
	await page.choose('import-category', 'Work');
	assert.deepEqual(triggers(page), ['zqa', 'zqd']);
}

/** The trigger the user already has is the one kept. */
async function checkKeepExisting() {
	const page = await previewed(
		[csv('a.csv', 'zqa,same text', 'zqb,same text')],
		existing({ trigger: 'mine★', output: 'same text' })
	);
	const [first] = advice(page);
	assert.equal(first, line('same_text', { triggers: ['mine★', 'zqa', 'zqb'].join(JOIN) }));
	await page.press(text('import.advice.keep_one', { trigger: 'mine★' }));
	assert.deepEqual(triggers(page), []);
	assert.equal(page.$('import-confirm').disabled, true);
}

/** A trigger the user has under the imported one too is not the one kept. */
async function checkKeepNotImported() {
	const page = await previewed(
		[csv('a.csv', 'zqa,same text', 'zqc,same text')],
		existing({ trigger: 'zqa', output: 'same text' }, { trigger: 'zqb', output: 'same text' })
	);
	await page.press(text('import.advice.keep_one', { trigger: 'zqb' }));
	assert.deepEqual(triggers(page), []);
}

/** When an advice takes several with it, the focus goes to the nearest one left. */
async function checkFocusAfterAdvice() {
	const page = await previewed([csv('a.csv', 'the,x', 'and,y'), csv('b.csv', 'and,z')]);
	await page.$('import-advice-2').click();
	assert.equal(page.doc.activeElement.id, 'import-advice-0');
}

/** A trigger the other fires before is turned off when new. */
async function checkTurnOff() {
	const page = await previewed(
		[csv('a.csv', 'Zqadr,away', 'zqother,o')],
		existing({ trigger: 'zqadr', output: 'mine' })
	);
	assert.deepEqual(advice(page), [line('same_trigger', { trigger: 'Zqadr', other: 'zqadr' })]);
	await page.press(text('import.advice.turn_off', { trigger: 'Zqadr' }));
	assert.deepEqual(resolutions(page), ['off', 'add']);
	assert.equal(page.status(), text('import.advice.applied'));
	assert.deepEqual(advice(page), []);
}

/** Turning off a row that replaces the user's keeps theirs instead. */
async function checkTurnOffConflict() {
	const page = await previewed(
		[csv('a.csv', 'zqadr,new')],
		existing({ trigger: 'Zqadr', output: 'a' }, { trigger: 'zqadr', output: 'mine' })
	);
	await page.choose('import-resolution-0-0', 'replace');
	await page.press(text('import.advice.turn_off', { trigger: 'zqadr' }));
	assert.deepEqual(resolutions(page), ['keep']);
	assert.equal(page.$('import-confirm').disabled, true, 'nothing is left to import');
	assert.deepEqual(page.record.saves, []);
}

run('ok - import wizard advice: 9 checks', async () => {
	await checkNone();
	await checkPanel();
	await checkUseSuggestion();
	await checkKeepFirst();
	await checkKeepExisting();
	await checkKeepNotImported();
	await checkFocusAfterAdvice();
	await checkTurnOff();
	await checkTurnOffConflict();
});
