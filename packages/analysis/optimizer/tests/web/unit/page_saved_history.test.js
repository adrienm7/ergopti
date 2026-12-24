// packages/analysis/optimizer/tests/web/unit/page_saved_history.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Undo History Tests
 * DESCRIPTION:
 * Undo and Redo on the Optimiser's settings: each change is one step named after
 * what it changed, undoing them all gives the first settings back and redoing
 * them all the last ones, on screen as in this browser's storage. Then what a
 * change does to the answer of the page: a setting the start's score depends on
 * measures it again, another leaves it alone.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, fire, openPage, said } = require('../support/optimizer_page.js');

const CHOICES = 'ergopti.layout_optimizer.v1';

/** Presses the key of a board that shows a character. */
function press(page, board, char) {
	const key = page
		.$(board)
		.querySelectorAll('.keyviz-button')
		.find((button) => button.getAttribute('aria-label').startsWith(`${char}, `));
	assert.ok(key, `${board} has no key ${char}`);
	key.click();
}

/** The box of a section of hotstrings. */
const section = (page, id) => page.$('lo-shortcuts-list').querySelector(`input[value="${id}"]`);

/** What Undo says it would take back. */
const undoName = (page) => page.$('lo-undo').getAttribute('aria-label');
const step = (name) => said('edit_history.undo_step', { step: said(`edit_history.step.${name}`) });

// ====================================
// ======= 1/ Steps ===================
// ====================================

test('every change of a setting is a step named after what it changed', () => {
	const page = openPage();
	const set = (id, value) => () => change(page.$(id), value);
	const click = (id) => () => page.$(id).click();
	const tab = (id, act) => () => {
		page.$(`lo-tab-${id}`).click();
		act();
	};
	const changes = [
		['corpus', set('lo-corpus', 'custom')],
		['corpus', click('lo-shortcuts')],
		['corpus', () => section(page, 'rolls.hc').click()],
		['start', set('lo-start', 'bepo')],
		['start', click('lo-start-mode-random')],
		['keyboard', set('lo-keyboard', 'corne')],
		['moves', click('lo-switch-altgr')],
		['pins', () => press(page, 'lo-pin-board', 'u')],
		['pins', tab('shortcuts', () => press(page, 'lo-qwerty-board', 'z'))],
		['pins', click('lo-shortcut-mode-shortcut')],
		['pins', tab('zones', () => press(page, 'lo-zone-board', 'u'))],
		['search', set('lo-seconds', '45')],
		['search', set('lo-iterations', '250')],
		['search', set('lo-restarts', '12')],
		['search', set('lo-seed', '77')],
		['search', set('lo-accuracy', 'fast')],
		['search', set('lo-method', 'tabu')],
		['change_penalty', set('lo-change-weight', '2.5')],
		['change_penalty', click('lo-change-limit')],
		['change_penalty', set('lo-change-max', '14')],
		// Another start clears the keys fixed on the one before: two settings at once.
		['settings', set('lo-start', 'colemak')]
	];
	assert.equal(undoName(page), said('edit_history.undo'));
	assert.deepEqual(
		changes.map(([, act]) => {
			act();
			return undoName(page);
		}),
		changes.map(([name]) => step(name))
	);
});

test('undoing every step gives the first settings back, redoing them the last ones', () => {
	const first = {
		pinnedCodes: ['KeyS'],
		qwertyPins: ['z'],
		zones: { u: ['KeyS'] },
		plusSections: ['rolls.sx']
	};
	const page = openPage({ local: { [CHOICES]: JSON.stringify(first) } });
	const kept = () => page.local.json(CHOICES);
	const before = kept();
	// What a browser fills in at once is one step, with the change that follows it.
	const filled = {
		corpus: 'custom',
		start: 'bepo',
		keyboard: 'corne',
		seconds: '45',
		iterations: '250',
		restarts: '12',
		seed: '77',
		accuracy: 'fast',
		method: 'tabu',
		'change-weight': '2.5',
		'change-max': '14'
	};
	for (const [id, value] of Object.entries(filled)) page.$(`lo-${id}`).value = value;
	for (const id of ['start-mode-random', 'change-limit', 'switch-altgr', 'switch-thumbKeys'])
		page.$(`lo-${id}`).checked = true;
	const acts = [
		() => press(page, 'lo-pin-board', 'a'),
		() => page.$('lo-shortcuts').click(),
		() => section(page, 'rolls.hc').click(),
		() => {
			page.$('lo-tab-shortcuts').click();
			press(page, 'lo-qwerty-board', 'c');
		},
		() => page.$('lo-shortcut-mode-shortcut').click(),
		() => {
			page.$('lo-tab-zones').click();
			press(page, 'lo-zone-board', 'a');
		}
	];
	for (const act of acts) act();
	const last = kept();
	assert.equal(last.start, 'bepo');

	for (let i = 0; i < acts.length; i++) page.$('lo-undo').click();
	// The tab of the boards is a view, no setting: it stays where the reader left it.
	assert.deepEqual(kept(), { ...before, placeTab: 'zones' });
	assert.equal(page.$('lo-undo').getAttribute('aria-disabled'), 'true');
	assert.equal(page.$('lo-start-mode-layout').checked, true);
	assert.equal(page.$('lo-shortcut-mode-letter').checked, true);
	assert.equal(page.$('lo-shortcuts').checked, false);
	assert.equal(page.$('lo-change-max').disabled, true);
	assert.equal(page.$('lo-custom').hidden, true);

	for (let i = 0; i < acts.length; i++) page.$('lo-redo').click();
	// A step keeps the keys and the letters fixed sorted, whatever the order of the clicks.
	assert.deepEqual(kept(), { ...last, pinnedCodes: ['KeyQ', 'KeyS'], qwertyPins: ['c', 'z'] });
	assert.equal(page.$('lo-redo').getAttribute('aria-disabled'), 'true');
	assert.equal(page.$('lo-start-mode-random').checked, true);
	assert.equal(page.$('lo-shortcut-mode-shortcut').checked, true);
	assert.equal(page.$('lo-shortcuts').checked, true);
	assert.equal(page.$('lo-custom').hidden, false);
});

// ====================================
// ======= 2/ The start's score =======
// ====================================

/** The figure of the answer, once the page has had the time to measure it. */
async function figure(page) {
	await page.clock.advance(100);
	return page.root.querySelector('.answer-figure').textContent.trim();
}

test('the start is measured again for another start, keyboard, text or set of shortcuts', async () => {
	const page = openPage();
	const seen = [await figure(page)];
	/** Changes something and notes the figure, which must be a new one. */
	const measured = async (act) => {
		await act();
		const now = await figure(page);
		assert.notEqual(now, seen[seen.length - 1]);
		seen.push(now);
	};
	const paste = (text) => async () => {
		page.$('lo-text').value = text;
		fire(page.$('lo-text'), 'input');
		await page.clock.advance(400);
		fire(page.$('lo-text'), 'change');
	};
	await measured(() => change(page.$('lo-start'), 'bepo'));
	await measured(() => change(page.$('lo-keyboard'), 'corne'));
	change(page.$('lo-corpus'), 'custom');
	await measured(paste('Wagon kiwi whisky. '.repeat(20)));
	await measured(paste(`Quatre quilles attaquent le quai. ${TEXT}`));
	page.$('lo-shortcuts').click();
	await figure(page);
	await measured(() => section(page, 'distances_reduction.qu').click());
});

test('a setting the score of the start does not depend on leaves it on screen', async () => {
	const page = openPage();
	const before = await figure(page);
	assert.notEqual(before, '');
	change(page.$('lo-seed'), '9');
	// Another view and back, before the page has had the time to measure again.
	page.$('lo-step-swaps').click();
	page.$('lo-step-prepare').click();
	assert.equal(page.root.querySelector('.answer-figure').textContent.trim(), before);
});
