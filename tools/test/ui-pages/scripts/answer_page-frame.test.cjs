// tools/test/ui-pages/scripts/answer_page-frame.test.cjs

/**
 * ==============================================================================
 * MODULE: Answer Page Frame
 * DESCRIPTION:
 * Drives a window of views through AnswerPage.wire: which view is on screen,
 * what the answer block shows and when it is written again, the folded filters,
 * and the search over the measures with its keyboard.
 *
 * FEATURES & RATIONALE:
 * 1. A small DOM with a real selector matcher: an unknown or empty selector
 *    throws as a browser would, instead of answering for the script.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { current, page } = require('../support/mutation-answer-page.cjs');

// ===== Refused pages =====

assert.throws(
	() => page({ skip: ['views'] }).wire(),
	/^Error: answer_page\.js: the page has no view$/
);
assert.throws(
	() => page({ skip: ['nav', 'tabs'] }).wire(),
	/^Error: answer_page\.js: the page has no view$/
);
{
	const p = page();
	p.root.appendChild(p.el('button', { 'data-view': 'nowhere' }));
	assert.throws(() => p.wire(), /^Error: answer_page\.js: no view nowhere$/);
}
assert.throws(
	() => page({ skip: ['block'] }).wire(),
	/^Error: answer_page\.js: the page has no answer block$/
);

// ===== Views =====

{
	const p = page();
	p.tabs[1].setAttribute('aria-current', 'page');
	const { frame, calls } = p.wire();
	assert.equal(frame.current(), 'speed', 'the first view that is not hidden');
	assert.equal(calls.answer.length, 0, 'wiring asks nothing');
	assert.equal(current(p.tabs[0]), 'page');
	assert.equal(current(p.tabs[1]), null, 'the other tab is unmarked');
	assert.equal(current(p.step('speed')), 'page');
	assert.equal(current(p.step('rhythm')), null);
	assert.equal(p.nav.children[0].hidden, false);
	assert.equal(p.nav.children[1].hidden, true);
	assert.equal(p.block.className, 'answer subject-blue');

	p.step('mistakes').click();
	assert.equal(frame.current(), 'mistakes');
	assert.deepEqual(
		Object.values(p.views).map((view) => view.hidden),
		[true, true, true, false]
	);
	assert.equal(current(p.tabs[1]), 'page');
	assert.equal(current(p.tabs[0]), null);
	assert.equal(current(p.step('speed')), null);
	assert.equal(current(p.step('mistakes')), 'page');
	assert.equal(p.nav.children[0].hidden, true);
	assert.equal(p.nav.children[1].hidden, false);
	assert.equal(p.block.className, 'answer subject-red');
	assert.equal(p.title.textContent, 'About mistakes');
	assert.deepEqual(calls.shown, [['mistakes', 'About mistakes']], 'told once on screen');
	assert.equal(p.main.scrollTop, 0);

	frame.show('rhythm');
	assert.equal(current(p.tabs[0]), 'page', 'a tab leads to every step of its own');
	assert.equal(current(p.step('rhythm')), 'page');
	assert.throws(() => frame.show('gone'), /^Error: answer_page\.js: no view gone$/);
	assert.equal(frame.current(), 'rhythm');
}
{
	// No onShow, a view outside any scroller, and a page given as the root.
	const p = page();
	Object.defineProperty(p.views.rhythm, 'parentElement', { get: () => null, set() {} });
	const elsewhere = p.context.document.querySelectorAll;
	p.document.querySelectorAll = () => assert.fail('the given root is searched');
	const { frame } = p.wire({ root: p.root, onShow: undefined });
	frame.show('rhythm');
	assert.equal(p.title.textContent, 'About rhythm');
	p.document.querySelectorAll = elsewhere;
}

// ===== Answer block =====

{
	const p = page();
	const { frame, calls, answers } = p.wire();
	const size = () => calls.answer[calls.answer.length - 1][1];

	p.block.clientWidth = 48;
	frame.refresh();
	assert.equal(calls.answer.length, 0, 'a block without width is not written');
	p.block.clientWidth = 49;
	frame.refresh();
	assert.deepEqual(calls.answer, [['speed', { width: 1, height: 180, letters: 1 }]]);
	p.block.clientWidth = 707;
	frame.refresh();
	assert.equal(size().width, 659);
	assert.equal(p.block.className, 'answer subject-blue is-narrow');
	p.block.clientWidth = 707.6;
	frame.refresh();
	assert.equal(size().width, 660);
	assert.equal(p.block.className, 'answer subject-blue');

	p.block.spacing = '0.75px';
	frame.refresh();
	assert.equal(size().letters, 1.1);
	p.block.spacing = 'normal';
	frame.show('rhythm');
	assert.equal(size().letters, 1.45, 'the large block has larger letters');

	// Resizing the window writes again.
	const asked = calls.answer.length;
	p.window.listeners.resize();
	assert.equal(calls.answer.length, asked + 1);

	// What is written, and only when it changed.
	const answer = { title: 'ab', note: 'c', figure: '12', unit: 'wpm' };
	const sizes = [];
	answer.draw = (given) => {
		sizes.push(given.width);
		return '<svg></svg><details></details>';
	};
	answers.current = () => ({ ...answer });
	const writes = () => p.drawing.writes;
	let before = writes();
	frame.refresh();
	assert.equal(writes(), before + 1);
	assert.equal(sizes[0], 660);
	assert.equal(p.title.textContent, 'ab');
	assert.equal(p.note.textContent, 'c');
	assert.equal(p.figure.hidden, false);
	assert.equal(p.figure.children[0].textContent, '12');
	assert.equal(p.figure.children[1].textContent, 'wpm');
	assert.equal(p.figure.dataset.figureOf, '', 'a figure of no named source');
	answer.from = 'records';
	answer.title = 'sourced';
	frame.refresh();
	assert.equal(p.figure.dataset.figureOf, 'records');
	delete answer.from;
	answer.title = 'ab';
	frame.refresh();
	assert.equal(p.drawing.markup, '<svg></svg><details></details>');
	frame.refresh();
	assert.equal(writes(), before + 1, 'the same words are not written twice');

	for (const change of [
		{ title: 'a', note: 'bc' },
		{ note: 'other' },
		{ figure: '13' },
		{ unit: 'cpm' },
		{ draw: () => '<svg></svg><details></details><i></i>' },
		{ title: 'new' }
	]) {
		Object.assign(answer, change);
		before = writes();
		frame.refresh();
		assert.equal(writes(), before + 1, Object.keys(change).join());
	}

	// An open table of values stays open, a closed one closed.
	const table = () => p.drawing.querySelector('details');
	answer.title = 'closed';
	frame.refresh();
	assert.equal(table().open, false);
	table().open = true;
	answer.title = 'still';
	frame.refresh();
	assert.equal(table().open, true);
	delete answer.draw;
	frame.refresh();
	assert.equal(table(), null);
	assert.equal(p.drawing.markup, '', 'an answer without a drawing clears it');

	answers.current = () => ({ title: 'bare' });
	frame.refresh();
	assert.equal(p.note.textContent, '');
	assert.equal(p.figure.hidden, true);
	assert.equal(p.figure.children[0].textContent, '');
	assert.equal(p.figure.children[1].textContent, '');
	answers.current = () => null;
	frame.refresh();
	assert.equal(p.title.textContent, 'bare', 'no answer leaves the block');
}

// ===== Filters =====

{
	const p = page();
	p.wire();
	p.toggle.click();
	assert.equal(p.toggle.getAttribute('aria-expanded'), 'true');
	p.toggle.click();
	assert.equal(p.toggle.getAttribute('aria-expanded'), 'false');
}

// ===== Search =====

for (const missing of ['input', 'list', 'status'])
	assert.throws(
		() => page({ skip: [missing] }).wire({ measures: 'h3' }),
		/^Error: answer_page\.js: the page has no search$/,
		missing
	);
{
	// Without measures the page has no search, whatever its markup.
	const p = page({ skip: ['list'] });
	p.wire();
	assert.equal(p.input.listeners.input, undefined);
}

/** A wired page whose views hold measures, and the means to type in its search. */
function searchable() {
	const p = page();
	const { el } = p;
	const measure = (view, attributes, children = []) =>
		p.views[view].appendChild(el('h3', attributes, children));
	const speed = measure('speed', { text: '  Vitesse \n  élevée ' }, [
		el('button', { text: 'info' })
	]);
	measure('speed', { text: 'Vitesse élevée' });
	const helped = el('div', { title: 'Keys per minute' });
	p.views.speed.appendChild(helped);
	helped.appendChild(el('h3', { text: 'Cadence' }));
	helped.appendChild(el('h3'));
	const again = measure('rhythm', { text: 'Vitesse élevée' });
	p.views.mistakes.appendChild(el('h3', { text: 'Orphan' }));
	const wired = p.wire({ measures: 'h3' });
	const type = (value) => {
		p.input.value = value;
		p.input.emit('input');
		return p.list.children.map((item) => item.children[0].textContent);
	};
	return { ...p, ...wired, type, speed, again };
}

{
	const p = searchable();
	const BOTH = ['Vitesse élevéeSpeed step', 'Vitesse élevéeRhythm step'];
	assert.deepEqual(p.type('  VITESSE  Elevee '), BOTH, 'once per view, without case or accent');
	assert.equal(p.status.textContent, '2 found');
	assert.equal(p.list.hidden, false);
	const first = p.list.children[0];
	assert.equal(first.tag, 'li');
	assert.equal(first.children[0].tag, 'button');
	assert.equal(first.children[0].type, 'button');
	assert.equal(first.children[0].children[0].tag, 'small');
	assert.equal(p.speed.children.length, 1, 'the page keeps its own buttons');

	assert.deepEqual(p.type('vitesse cadence'), [], 'every word is asked');
	assert.equal(p.status.textContent, '0 found');
	assert.equal(p.list.hidden, true);
	assert.deepEqual(p.type('info'), [], 'a button is not part of a measure');
	assert.deepEqual(p.type('minute'), ['CadenceSpeed step'], 'its help is searched');
	assert.deepEqual(p.type('cadencekeys'), [], 'text and help stay apart');
	assert.deepEqual(p.type('stryker'), []);
	assert.deepEqual(p.type('orphan'), ['Orphan'.concat('Error step')]);
	assert.deepEqual(p.type(''), []);
	assert.equal(p.status.textContent, '');
	assert.deepEqual(p.type('   '), []);
	assert.equal(p.status.textContent, '');
	assert.equal(p.list.hidden, true);

	// A view no step leads to names no place.
	p.step('mistakes').remove();
	assert.deepEqual(p.type('orphan'), ['Orphan']);
}
{
	const p = searchable();
	for (let i = 0; i < 15; i++) p.views.rhythm.appendChild(p.el('h3', { text: `Many ${i}` }));
	assert.equal(p.type('many').length, 12, 'twelve results at most');
	assert.equal(p.status.textContent, '12 found');
}
{
	// Choosing a result leads to its measure and closes the search.
	const p = searchable();
	p.type('vitesse');
	p.list.children[1].children[0].click();
	assert.equal(p.frame.current(), 'rhythm');
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
	assert.equal(p.input.value, '');
	assert.equal(p.again.tabIndex, -1);
	assert.equal(p.document.activeElement, p.again);
	assert.equal(p.again.scrolled.block, 'center');
}
{
	// The keyboard of the search.
	const p = searchable();
	const press = (key) => p.document.activeElement.emit('keydown', { key });
	p.input.focus();
	p.type('vitesse');
	const [one, two] = p.list.children.map((item) => item.children[0]);

	assert.equal(press('a').prevented, false);
	assert.equal(p.document.activeElement, p.input);
	assert.equal(press('ArrowUp').prevented, false, 'nothing is above the input');
	assert.equal(p.document.activeElement, p.input);
	assert.equal(press('ArrowDown').prevented, true);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('a').prevented, false);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('Enter').prevented, false, 'a result handles its own Enter');
	assert.equal(p.frame.current(), 'speed');
	assert.equal(press('ArrowDown').prevented, true);
	assert.equal(p.document.activeElement, two);
	assert.equal(press('ArrowDown').prevented, false, 'nothing is below the last');
	assert.equal(p.document.activeElement, two);
	assert.equal(press('ArrowUp').prevented, true);
	assert.equal(p.document.activeElement, one);
	assert.equal(press('ArrowUp').prevented, true);
	assert.equal(p.document.activeElement, p.input);

	two.focus();
	const escape = press('Escape');
	assert.equal(escape.stopped, true);
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
	assert.equal(p.input.value, '');
	assert.equal(p.document.activeElement, p.input);
	p.input.value = 'kept';
	assert.equal(press('Escape').stopped, false, 'a closed search lets Escape through');
	assert.equal(p.input.value, 'kept');

	const nothing = press('Enter');
	assert.equal(nothing.prevented, true);
	assert.equal(p.frame.current(), 'speed');
	p.type('vitesse');
	p.views.speed.hidden = true;
	assert.equal(press('Enter').prevented, true);
	assert.equal(p.calls.shown.length, 1, 'Enter takes the first result');
	assert.equal(p.views.speed.hidden, false);

	// A click outside closes the search, one inside does not.
	p.type('vitesse');
	p.status.click();
	assert.equal(p.list.hidden, false);
	p.outside.click();
	assert.equal(p.list.hidden, true);
	assert.equal(p.list.children.length, 0);
	assert.equal(p.status.textContent, '');
}

console.log('[OK] answer page frame');
