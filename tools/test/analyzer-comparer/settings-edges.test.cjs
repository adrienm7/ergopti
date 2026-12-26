// tools/test/analyzer-comparer/settings-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Settings at Their Edges
 * DESCRIPTION:
 * The first saved preset saved again, an emptied grade, the section icons after
 * a change of language, the board weights' labels and what the page says of a
 * layout the reader pasted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { strings } = require('../lib/comparer-mount.cjs');
const { open } = require('./settings-helpers.cjs');

const EN = strings('en');
const ROWS = 'qwertyuiop\nasdfghjkl;\nzxcvbnm,./';

/** Saving the first preset's name again replaces it and says so. */
async function replaceFirst({ $, send, saved, status }) {
	const save = async (name) => {
		$('la-preset-name').value = name;
		await send('la-preset-save', 'submit');
	};
	await save('First');
	await save('Second');
	await save('First');
	assert.deepEqual(
		saved().presets.map((preset) => preset.name),
		['First', 'Second']
	);
	assert.equal(
		status().textContent,
		EN['layout_analysis.presets.replaced'].replace('{name}', 'First')
	);
}

/** An emptied grade is refused, not read as zero. */
async function emptyGrade({ $, choose, saved }) {
	const before = saved().grades.sfb.two_rows;
	assert.notEqual(before, 0);
	await choose('la-grade-sfb-two_rows', '');
	assert.equal($('la-grade-sfb-two_rows').getAttribute('aria-invalid'), 'true');
	assert.equal(saved().grades.sfb.two_rows, before);
}

/** A board weight is named by its keyboard form. */
async function formLabels({ $ }) {
	for (const input of $('la-form-list').querySelectorAll('input'))
		assert.equal(
			input.parentElement.textContent,
			EN[`layout_analysis.forms.${input.dataset.id}`],
			input.dataset.id
		);
}

/** A pasted layout is the reader's own: the page says nothing of its license. */
async function ownLicence({ $, choose, press, openView }) {
	await choose('la-paste', ROWS);
	await press('la-paste-add');
	await openView('details');
	await choose('la-frame-main', 'user_pasted');
	assert.equal($('la-details-licence').textContent, '');
}

/** Each section keeps one icon, however often the page's words arrive. */
async function oneIcon({ all, one, press, document, dom, settle }) {
	await press(one('#la-preset-mine li[data-index="0"] .la-preset-use'));
	document.dispatchEvent(new dom.Event('i18n:applied'));
	await settle();
	await press(one('#la-preset-mine li[data-index="0"] .la-preset-use'));
	const headings = all('#la-side-score [data-section-icon] .la-heading h2');
	assert.ok(headings.length > 3);
	for (const heading of headings)
		assert.equal(heading.querySelectorAll('.la-section-icon').length, 1);
}

/** A preset being renamed keeps its field and what is typed while settings are saved. */
async function renameSurvivesASave({ one, press, choose }) {
	await press(one('#la-preset-mine li[data-index="0"] [data-mine="rename"]'));
	const field = one('#la-preset-rename-field');
	field.value = 'Half typed';
	await choose('la-weight-sfb', '300');
	assert.ok(one('#la-preset-rename-field') === field, 'the field is not drawn again');
	assert.equal(field.value, 'Half typed');
}

/** Ticking everything again, in another order, is no step to take back. */
async function sameTicksNoStep({ one, press }) {
	const box = () => one('#la-layout-list input[type="checkbox"]');
	await press('la-every');
	await press(box());
	await press(box());
	await press('la-every');
	await press('la-undo');
	assert.equal(box().checked, false, 'the undo takes back the last real change');
}

(async () => {
	const page = await open();
	for (const scenario of [
		replaceFirst,
		emptyGrade,
		formLabels,
		ownLicence,
		oneIcon,
		renameSurvivesASave,
		sameTicksNoStep
	])
		await scenario(page);
	console.log('[OK] the Comparer’s settings at their edges');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
