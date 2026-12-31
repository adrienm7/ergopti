// tools/test/test-mutation-editor-page-s1-list.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Moving, Clicking and Searching the List
 * DESCRIPTION:
 * A drag leaves no mark behind, a section moves from the keyboard only within
 * the list, a click opens the field it was on, a search matches one field at a
 * time and a long result is drawn in slices into its section's list.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const section = (name, entries) => ({ name, description: name, entries, _exp: true });
const open = (...sections) => openPage().open(payload(sections));
const rows = (p) => p.$$('.entry-row').length;

// A drag that ends without a drop leaves no card draggable or highlighted.
{
	const p = open(section('a', []), section('b', []));
	const cards = () => p.$$('.sec-card');
	p.fire('dh-0', 'mousedown', {});
	assert.equal(cards()[0].draggable, true);
	const dataTransfer = { setData() {} };
	p.fire(cards()[0], 'dragstart', { dataTransfer });
	p.tick(0);
	p.fire(cards()[1], 'dragover', { dataTransfer });
	assert.deepEqual(
		cards().map((c) => c.className),
		['sec-card dragging', 'sec-card drag-over']
	);
	p.fire(cards()[0], 'dragend', {});
	assert.deepEqual(
		cards().map((c) => [c.className, c.draggable]),
		[
			['sec-card', false],
			['sec-card', false]
		]
	);
	const others = [p.$('main'), p.byId('secs-container')];
	assert.deepEqual(
		others.map((node) => [node.draggable, node.getAttribute('class')]),
		[
			[undefined, 'app'],
			[undefined, 'secs-container']
		],
		'the cleanup touches the cards only'
	);
}

// A list the host replaces right after a drag starts leaves nothing to mark.
{
	const p = open(section('a', []), section('b', []));
	p.fire(p.$$('.sec-card')[1], 'dragstart', { dataTransfer: { setData() {} } });
	p.win.updateData(p.run("({ sections: [], trigger_char: '★' })"));
	assert.doesNotThrow(() => p.tick(0));
}

// The arrows move a section within the list, never past an end of it.
{
	const p = open(section('a', []), section('b', []));
	const order = () => p.sent('save').at(-1).sections_order;
	p.press('dh-1', 'ArrowDown');
	p.press('dh-0', 'ArrowUp');
	assert.equal(p.sent('save').length, 0);
	p.press('dh-1', 'ArrowUp');
	assert.deepEqual(order(), ['b', 'a']);
}

// One selected character is a selection, not a click.
{
	const p = open(section('a', [entry('t', 'xy')]));
	const label = p.$('.sec-title');
	const range = p.doc.createRange();
	range.setStart(label.firstChild, 0);
	range.setEnd(label.firstChild, 1);
	p.doc.selection.addRange(range);
	p.click(p.$('.trig-lbl'));
	assert.equal(p.byId('entry-modal').classList.contains('on'), false);
}

// A click on a command inside a replacement opens the form in the replacement.
{
	const p = open(section('a', [entry('t', 'x{Left}')]));
	p.click(p.$('.entry-row .tc'));
	p.tick(80);
	assert.ok(p.focused() === p.byId('e-out'));
}

// A search matches inside one field, and an empty field matches nothing.
{
	const p = open(section('a', [entry('ab', 'xx'), entry('', ''), entry('c', 'd')]));
	for (const query of ['mutated', 'xxab', 'abxx']) {
		p.win.onSearch(query);
		assert.equal(rows(p), 0, query);
	}
	p.win.onSearch('xx');
	assert.equal(rows(p), 1);
	assert.equal(p.byId('search-clear').style.display, 'flex');
	p.win.onSearch('');
	assert.equal(p.byId('search-clear').style.display, 'none');
}

// What a first drawing leaves out follows ten rows a turn, inside the list.
(async () => {
	const many = Array.from({ length: 70 }, (_, i) => entry('k' + i, 'v'));
	const p = open(section('a', many));
	let now = 0;
	p.win.performance = { now: () => (now += 100) };
	p.win.onSearch('k');
	assert.equal(rows(p), 40);
	// One turn of the page: the pending promises, then the timers already due.
	const turn = async () => {
		p.tick(0);
		await new Promise((resolve) => setImmediate(resolve));
	};
	while (rows(p) === 40) await turn();
	assert.equal(rows(p), 50);
	await p.settle();
	const list = p.$('#sc-0 .entries');
	assert.equal(list.childNodes.length, 70);
	assert.ok(list.childNodes.every((node) => node.tagName === 'LI'));
	assert.equal(rows(p), 70);
	console.log('hotstring editor moves, opens and searches its list');
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
