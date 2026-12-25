// tools/test/analyzer-comparer/state-history.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Undo History
 * DESCRIPTION:
 * Changes each part of the Comparer's settings and layout list as a visitor
 * does, and checks that Undo says what it takes back and puts the setting and
 * its control back, and that Redo replays it.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, corpusOf, strings, read } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const stepName = (kind, key) =>
	EN[`edit_history.${kind}_step`].replace('{step}', EN[`edit_history.step.${key}`]);

const undoName = (p) => p.$('la-undo').getAttribute('aria-label');
const boxOf = (p, id) => {
	const name = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((layout) => layout.id === id).name;
	return Array.from(p.all('#la-layout-list .la-layout'))
		.find((label) => label.querySelector('.la-layout-name').textContent === name)
		.querySelector('input');
};

/**
 * One step: the change, its name on Undo, then the state and the control before
 * it, then again after Redo.
 */
async function step(p, key, change, look) {
	const before = look();
	await change();
	const after = look();
	assert.notDeepEqual(after, before, `${key}: the change is not seen`);
	assert.equal(undoName(p), stepName('undo', key));
	await p.press('la-undo');
	assert.deepEqual(look(), before, `${key}: undone`);
	assert.equal(p.$('la-redo').getAttribute('aria-label'), stepName('redo', key));
	await p.press('la-redo');
	assert.deepEqual(look(), after, `${key}: redone`);
}

const control = (p, id) => () => p.$(id).value;

/** A change that leaves the ticks as they were is still a step of the list. */
async function ownChoice() {
	// Unticking the layouts of a search that shows none changes only whose choice
	// the selection is.
	const bare = await mount({ saved: { corpus: 'custom', selectionChosen: false } });
	await bare.choose('la-filter', 'no layout is called this');
	await bare.press('la-none');
	assert.equal(undoName(bare), stepName('undo', 'layouts'), 'only the choice itself changed');
	await bare.press('la-undo');
	assert.equal(bare.saved().selectionChosen, false);
}

/** A page on « My typing » with one layout ticked. */
async function typedPage() {
	const typed = corpusOf('my_typing', 'aaaa bbbb cccc').tables;
	typed.final = corpusOf('final', 'dddd').tables;
	return mount({
		saved: { corpus: 'my_typing', selected: ['qwerty'], textMode: 'mixed' },
		host: { corpora: [{ id: 'my_typing', tables: typed }, corpusOf('sample', 'abc abc')] }
	});
}

/** The ticks of the list and their « + ». */
async function listSteps(p) {
	await step(
		p,
		'layouts',
		() => p.press(boxOf(p, 'bepo')),
		() => [boxOf(p, 'bepo').checked, p.saved().selected.slice().sort()]
	);
	const plusBox = () =>
		boxOf(p, 'qwerty').closest('.la-layout-item').querySelector('.la-plus input');
	await step(
		p,
		'layouts',
		() => p.press(plusBox()),
		() => [plusBox().checked, p.saved().plus]
	);
}

/** The weights, the ideal load, the shortcut letters and the forms. */
async function scoreSteps(p) {
	await step(
		p,
		'weights',
		() => p.choose('la-weight-sfb', '7'),
		() => [p.$('la-weight-sfb').value, p.saved().weights.sfb]
	);
	await step(
		p,
		'weights',
		() => p.choose('la-floor-sfb', '0.5'),
		() => [p.$('la-floor-sfb').value, p.saved().floors.sfb]
	);
	const ideal = () => Array.from(p.all('#la-ideal-list input'));
	await step(
		p,
		'ideal_load',
		async () => {
			const [a, b] = ideal();
			const share = Number(a.value);
			a.value = String(share - 0.5);
			await p.choose(b, String(Number(b.value) + 0.5));
		},
		() => [ideal().map((input) => input.value), p.saved().idealLoad]
	);
	const letter = () => p.one('#la-shortcut-letters input');
	await step(
		p,
		'shortcut_letters',
		() => p.choose(letter(), '3.5'),
		() => [letter().value, p.saved().shortcuts]
	);
	const form = () => p.one('#la-form-list input');
	await step(
		p,
		'keyboard_forms',
		() => p.choose(form(), '9'),
		() => [form().value, p.saved().formWeights]
	);
}

/** The text, the board and the format. */
async function boardSteps(p) {
	await step(
		p,
		'corpus',
		() => p.choose('la-corpus', 'sample'),
		() => [p.$('la-corpus').value, p.saved().corpus]
	);
	await p.choose('la-corpus', 'my_typing');
	await step(
		p,
		'text_mode',
		() => p.choose('la-text-mode', 'typed'),
		() => [p.$('la-text-mode').value, p.saved().textMode]
	);
	await step(
		p,
		'keyboard',
		() => p.choose('la-keyboard', 'ansi'),
		() => [p.$('la-keyboard').value, p.saved().keyboard]
	);
	await step(p, 'format', () => p.choose('la-format', '60'), control(p, 'la-format'));
}

/** The presets and the fingering. */
async function presetSteps(p) {
	await step(
		p,
		'presets',
		async () => {
			p.$('la-preset-name').value = 'Mine';
			await p.fire('la-preset-save', 'submit');
		},
		() => [p.saved().presets.map((preset) => preset.name), p.$('la-preset-none').hidden]
	);
	const fingering = () => read('window.LAYOUT_ANALYSIS_FINGERING').snapshot();
	const base = () => p.one('#la-fingering select');
	await step(
		p,
		'fingering',
		() => p.choose(base(), Array.from(base().options)[1].value),
		() => [base().value, fingering()]
	);
	await p.press('la-undo');
	assert.equal(fingering(), null);
}

/** Two parts changed at once have no name of their own. */
async function twoParts() {
	const free = await mount({ saved: { corpus: 'custom', selectionChosen: false } });
	await free.choose('la-keyboard', 'ansi');
	assert.equal(undoName(free), stepName('undo', 'settings'));
	await free.press('la-undo');
	assert.equal(free.$('la-keyboard').value, 'iso');
}

/** A link’s layouts become the visitor’s own as they move through the history. */
async function linkedSteps() {
	const linked = await mount({
		saved: { corpus: 'custom', selected: ['bepo'] },
		search: '?layouts=qwerty'
	});
	await linked.choose('la-keyboard', 'ansi');
	assert.deepEqual(linked.saved().selected, ['bepo']);
	await linked.press('la-undo');
	assert.deepEqual(linked.saved().selected, ['qwerty']);
}

async function main() {
	await ownChoice();
	const p = await typedPage();
	await listSteps(p);
	await scoreSteps(p);
	await boardSteps(p);
	await presetSteps(p);
	await twoParts();
	await linkedSteps();
	console.log('[OK] the Comparer’s undo history');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
