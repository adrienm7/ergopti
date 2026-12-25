// tools/test/analyzer-formats/info_popover.redraw.test.cjs

/**
 * ==============================================================================
 * MODULE: Info Popover Redraw and Placement Tests
 * DESCRIPTION:
 * Where the focus goes when the page redrew the button of an open popover, and
 * where the popover sits under its button.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, open, STRINGS } = require('./info_popover.page.cjs');

/** A button that differs from its twin by its class only. */
const restyled = (button) => {
	button.className += ' other';
	return button;
};

// ======= 4/ Redraws ============
// ===============================

/** A page whose table is redrawn, and its second « i » found again. */
function redrawnTable() {
	const p = page({ strings: STRINGS });
	const table = p.make('div', { id: 'table' });
	let row;
	let buttons;
	// A redraw replaces the row, its id included.
	const draw = () => {
		table.replaceChildren();
		row = p.make('div', { id: 'row' }, table);
		const other = p.INFO.button('fingering');
		const note = p.INFO.note('About X', 'X');
		const noteOther = p.INFO.note('About X', 'Z');
		const chipName = p.INFO.note('About Z', 'X');
		buttons = [p.INFO.button('sfb'), p.INFO.button('sfb')];
		row.append(other, note, noteOther, chipName, ...buttons);
	};
	draw();
	p.click(buttons[1]);
	draw();
	p.click(p.part('.la-popover-close'));
	assert.ok(p.document.activeElement === buttons[1], 'the second « i » again');
	assert.equal(buttons[1].getAttribute('aria-expanded'), 'false');
	assert.equal(buttons[0].getAttribute('aria-expanded'), 'false');
	return { p, table, draw, buttons: () => buttons, row: () => row };
}

function redrawnNotes({ p, draw, row }) {
	// Each of the notes finds itself, by its class, words and name.
	for (const at of [1, 2, 3]) {
		const nth = () => row().children[at];
		p.click(nth());
		draw();
		p.key(p.part('.la-popover-close'), 'Escape');
		assert.ok(p.document.activeElement === nth(), `note ${at}`);
	}
}

function redrawnAmongAlikes({ p, table }) {
	// A redraw that adds look-alikes before the button, each differing in one
	// thing only (class, item, words, name): the focus finds the right one.
	for (const [make, decoys] of [
		[
			() => p.INFO.button('sfb'),
			[() => p.INFO.button('fingering'), () => restyled(p.INFO.button('sfb'))]
		],
		[
			() => p.INFO.note('About X', 'X'),
			[
				() => p.INFO.note('About X', 'Z'),
				() => p.INFO.note('About Z', 'X'),
				() => restyled(p.INFO.note('About X', 'X'))
			]
		]
	]) {
		for (const decoy of decoys) {
			const first = make();
			table.replaceChildren(first);
			p.click(first);
			const again = make();
			table.replaceChildren(decoy(), again);
			p.click(p.part('.la-popover-close'));
			assert.ok(p.document.activeElement === again, again.getAttribute('aria-label'));
		}
	}
}

function movedButtons({ p, table }) {
	// The same button, moved while open, keeps the focus it gave.
	const [moved, still] = [p.INFO.button('sfb'), p.INFO.button('sfb')];
	table.replaceChildren(moved, still);
	p.click(moved);
	table.append(moved);
	p.click(p.part('.la-popover-close'));
	assert.ok(p.document.activeElement === moved);
	assert.equal(still.getAttribute('aria-expanded'), 'false');

	// Redrawn outside the unnamed box it was in, it is found by its named place.
	const box = p.make('div', {}, table);
	const boxed = p.INFO.button('sfb');
	table.replaceChildren(box);
	box.append(boxed);
	p.click(boxed);
	const unboxed = p.INFO.button('sfb');
	box.replaceChildren();
	p.make('div', {}, table).append(unboxed);
	p.click(p.part('.la-popover-close'));
	assert.ok(p.document.activeElement === unboxed);
}

function goneButtons({ p, table, draw, buttons }) {
	// Nothing alike left: the focus stays where it is.
	p.click(buttons()[1]);
	table.replaceChildren();
	p.make('div', { id: 'row' }, table);
	const elsewhere = p.make('button');
	p.document.activeElement = elsewhere;
	p.key(elsewhere, 'Escape');
	assert.ok(!open(p));
	assert.ok(p.document.activeElement === elsewhere);

	// The whole page redrawn, body included, finds nothing and does not fail.
	draw();
	p.click(buttons()[0]);
	const popover = p.popover();
	p.document.body.remove();
	p.send(p.document, 'keydown', { key: 'Escape' });
	assert.equal(popover.hidden, true);
}

function redraws() {
	const redrawn = redrawnTable();
	redrawnNotes(redrawn);
	redrawnAmongAlikes(redrawn);
	movedButtons(redrawn);
	goneButtons(redrawn);
}

function redrawnOwner() {
	// A redrawn button keeps its popover: pressing it closes it.
	const p = page({ strings: STRINGS });
	const info = p.INFO.button('sfb');
	p.document.body.append(info);
	p.click(info);
	info.remove();
	const again = p.INFO.button('sfb');
	p.document.body.append(again);
	p.click(p.part('.la-popover-close'));
	assert.ok(p.document.activeElement === again);
}

// ===============================
// ======= 5/ Place ==============
// ===============================

function placement() {
	const p = page({ strings: STRINGS });
	const info = p.make('button', { class: 'la-info', 'data-info': 'sfb' });
	const style = () => {
		const { width, left, top } = p.popover().style;
		return [width, left, top];
	};
	p.resize();
	assert.deepEqual(style(), [undefined, undefined, undefined], 'closed: nothing to seat');
	for (const [clientWidth, left, scroll, zoom, wanted] of [
		[1000, 100, [0, 0], null, ['360px', '100px', '56px']],
		[1000, 0, [0, 0], null, ['360px', '12px', '56px']],
		[1000, 900, [0, 0], null, ['360px', '628px', '56px']],
		[300, 100, [0, 0], null, ['276px', '12px', '56px']],
		[1000, 100, [5, 7], null, ['360px', '105px', '63px']],
		[1000, 100, [6, 8], 2, ['360px', '53px', '35px']],
		[1000, 900, [0, 0], 2, ['360px', '128px', '31px']]
	]) {
		p.document.documentElement.clientWidth = clientWidth;
		[p.window.scrollX, p.window.scrollY] = scroll;
		const popover = p.popover();
		popover.offsetWidth = zoom ? 360 : undefined;
		popover.rect = zoom ? { width: 360 * zoom } : undefined;
		info.rect = { left, bottom: 50 };
		p.click(info);
		assert.deepEqual(style(), wanted, `${clientWidth} ${left} ${scroll} ${zoom}`);
		p.click(info);
	}
	p.popover().rect = undefined;
	p.document.documentElement.clientWidth = 1000;
	[p.window.scrollX, p.window.scrollY] = [0, 0];
	info.rect = { left: 100, bottom: 50 };
	p.click(info);
	info.rect = { left: 200, bottom: 80 };
	p.resize();
	assert.deepEqual(style(), ['360px', '200px', '86px'], 'follows its button');
	info.remove();
	info.rect = { left: 400, bottom: 90 };
	p.resize();
	assert.deepEqual(style(), ['360px', '200px', '86px'], 'a gone button moves nothing');
}

module.exports = async () => {
	redraws();
	redrawnOwner();
	placement();
};
