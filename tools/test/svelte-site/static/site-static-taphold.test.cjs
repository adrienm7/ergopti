// tools/test/svelte-site/static/site-static-taphold.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Tap-hold Try-out Test
 * DESCRIPTION:
 * Behaviour of the page script taphold.js with a stand-in clock.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Element, run, check } = require('../support/site-static-page.cjs');

/** One role of a card, said in two parts. */
function role(name) {
	const element = new Element('p', { dataset: { role: name } });
	element.append(
		new Element('b', { text: `  ${name} key ` }),
		new Element('span', { text: `\n${name} does ` })
	);
	return element;
}

/** A card: a drawn key and its two roles. */
function card() {
	const element = new Element('li');
	const drawing = new Element('kbd');
	const tap = role('tap');
	const hold = role('hold');
	element.append(drawing, tap, hold);
	element.on('kbd', drawing).on('[data-role=tap]', tap).on('[data-role=hold]', hold);
	return { element, drawing, tap, hold };
}

const TAP = 'tap key → tap does';
const HOLD = 'hold key → hold does';

/** Two cards with taphold.js run on them, and what drives the first key. */
function tryOut() {
	const cards = [card(), card()];
	const list = new Element('ul', {
		dataset: { threshold: '180' },
		children: cards.map((each) => each.element)
	}).on('[data-role]', ...cards.flatMap((each) => [each.tap, each.hold]));
	const answer = new Element('p');
	const document = new Element('document', { createElement: (tag) => new Element(tag) })
		.on('.tapholds', list)
		.on('.tapholds + [role=status]', answer);
	const timers = new Map();
	let last = 0;
	run('taphold.js', {
		document,
		setTimeout: (task, delay) => {
			timers.set(++last, { task, delay });
			return last;
		},
		clearTimeout: (id) => timers.delete(id)
	});

	const { element, drawing, tap, hold } = cards[0];
	const button = element.children[0];
	assert.equal(button.tagName, 'BUTTON');
	assert.equal(button.type, 'button');
	assert.equal(button.children[0], drawing);
	const captured = [];
	button.setPointerCapture = (id) => captured.push(id);
	const fire = async (type, event = {}) => {
		let prevented = 0;
		await button.emit(type, { preventDefault: () => prevented++, ...event });
		return prevented;
	};
	const active = () =>
		cards.flatMap((each) => [each.tap, each.hold]).map((each) => each.dataset.active);
	const elapse = () => {
		const [[id, timer]] = timers;
		assert.equal(timer.delay, 180);
		timers.delete(id);
		timer.task();
	};
	const clear = () => {
		answer.textContent = '';
		delete tap.dataset.active;
		delete hold.dataset.active;
	};
	return {
		cards,
		answer,
		timers,
		drawing,
		tap,
		hold,
		button,
		captured,
		fire,
		active,
		elapse,
		clear
	};
}

check(async () => {
	const keys = tryOut();
	const { cards, timers, drawing, button, captured, fire, active } = keys;
	const { answer, clear, elapse } = keys;

	// A short press is the tap.
	cards[1].hold.dataset.active = '';
	await fire('pointerdown', { pointerId: 7 });
	assert.deepEqual(captured, [7]);
	assert.deepEqual(active(), [undefined, undefined, undefined, undefined]);
	assert.equal(timers.size, 1);
	await fire('pointerup');
	assert.equal(timers.size, 0);
	assert.deepEqual(active(), ['', undefined, undefined, undefined]);
	assert.equal(answer.textContent, TAP);

	// A long press is the hold, and its release says nothing more.
	for (const end of ['pointerup', 'pointercancel', 'blur']) {
		clear();
		await fire('pointerdown', { pointerId: 1 });
		elapse();
		assert.deepEqual(active(), [undefined, '', undefined, undefined]);
		assert.equal(answer.textContent, HOLD);
		await fire(end);
		assert.equal(answer.textContent, HOLD);
		// The release frees the key for the next press.
		await fire('pointerdown', { pointerId: 2 });
		assert.equal(timers.size, 1);
		await fire(end);
		assert.equal(answer.textContent, TAP);
	}

	// A second press while held changes nothing.
	clear();
	await fire('pointerdown', { pointerId: 1 });
	await fire('pointerdown', { pointerId: 2 });
	assert.equal(timers.size, 1);
	elapse();
	await fire('pointerdown', { pointerId: 3 });
	assert.equal(timers.size, 0);
	assert.equal(answer.textContent, HOLD);
	await fire('pointerup');

	// A release without a press says nothing.
	clear();
	await fire('pointerup');
	assert.equal(answer.textContent, '');
	assert.deepEqual(active(), [undefined, undefined, undefined, undefined]);

	await pressesWithoutPointer(keys);
});

/** Keys, the context menu and clicks. */
async function pressesWithoutPointer({ answer, timers, fire, clear }) {
	// Space and Enter press; other keys are left to the page.
	for (const key of [' ', 'Enter']) {
		clear();
		assert.equal(await fire('keydown', { key }), 1);
		assert.equal(timers.size, 1);
		await fire('keyup', { key: 'a' });
		assert.equal(timers.size, 1);
		await fire('keyup', { key });
		assert.equal(timers.size, 0);
		assert.equal(answer.textContent, TAP);
	}
	clear();
	assert.equal(await fire('keydown', { key: 'a' }), 0);
	assert.equal(timers.size, 0);

	assert.equal(await fire('contextmenu'), 1);

	// A click without a press, as a screen reader makes, is the tap.
	clear();
	await fire('click', { detail: 1 });
	assert.equal(answer.textContent, '');
	await fire('click', { detail: 0 });
	assert.equal(answer.textContent, TAP);
	clear();
	await fire('keydown', { key: ' ' });
	await fire('click', { detail: 0 });
	assert.equal(answer.textContent, '');
}
