// tools/test/test-mutation-palette-choice-list.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Choice List Rows Tests
 * DESCRIPTION:
 * Executes the choice list of the palette page over an entry holding several
 * results: how each row is marked, which one stays in view, the digit and chord
 * keys, and a pointer on a row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./support/mutation-palette-page.cjs');

const OUTPUTS = ['Hello', 'Hi', 'Hey'];
/** A page turned into the choice list of those outputs. */
function choosing() {
	const it = load();
	it.receive({
		session: 'choice-1',
		mode: 'choose',
		entries: OUTPUTS.map((output, at) => ({ id: 'r' + (at + 1), output })),
		keys: {}
	});
	return it;
}
const chosen = (it) => it.last().id;

{
	const it = choosing();
	const [first, second] = it.rows();
	assert.equal(first.id, 'result-0');
	assert.equal(first.attributes.role, 'option');
	assert.deepEqual([first.className, second.className], ['active', '']);
	const [output, keycap] = first.children;
	assert.deepEqual([output.tag, output.className, output.dir], ['span', 'output', 'auto']);
	assert.equal(output.title, 'Hello', 'the pointer shows the whole text');
	assert.deepEqual([keycap.tag, keycap.className], ['kbd', 'keycap']);
	assert.equal(keycap.attributes['aria-hidden'], 'true', 'the keycap is not read twice');
	it.scrolled.length = 0;
	it.pageKey({ key: 'ArrowDown' });
	assert.deepEqual(it.scrolled.at(-1), ['result-1', 'nearest'], 'the active row stays in view');
	assert.deepEqual(
		it.rows().map((row) => row.className),
		['', 'active', '']
	);
}
{
	const it = choosing();
	it.pageKey({ key: 'PageDown' });
	it.pageKey({ key: 'PageUp' });
	it.pageKey({ key: 'PageDown' });
	it.pageKey({ key: 'Enter' });
	assert.equal(chosen(it), 'r3');
}
{
	const it = choosing();
	for (const modifier of ['ctrlKey', 'metaKey', 'altKey'])
		assert.equal(
			it.pageKey({ key: '2', code: 'Digit2', [modifier]: true }),
			false,
			`${modifier} leaves the digit to the system`
		);
	assert.deepEqual(it.sent(), ['ready']);
	assert.equal(it.pageKey({ key: '1', code: 'Digit1' }), true);
	assert.equal(chosen(it), 'r1', 'the first digit types the first row');
}
{
	const it = choosing();
	it.pageKey({ key: '2', code: 'Numpad2' });
	assert.equal(chosen(it), 'r2');
}
{
	const it = choosing();
	const list = it.elements.results;
	it.fire(list, 'click', { target: list });
	assert.deepEqual(it.sent(), ['ready'], 'a click beside the rows chooses nothing');
	it.fire(list, 'click', { target: it.rows()[2].children[0] });
	assert.equal(chosen(it), 'r3');
}
{
	const it = choosing();
	assert.equal(it.pageKey({ key: 'Enter', keyCode: 229 }), false, 'an input method keeps Enter');
	assert.deepEqual(it.sent(), ['ready']);
}

console.log('PASS hotstring choice list rows (marks, view, digits, chords, pointer)');
