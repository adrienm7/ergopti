// tools/test/test-mutation-editor-tools-config-messages.cjs

/**
 * ==============================================================================
 * MODULE: Delays and Colors Window — What Each Control Sends
 * DESCRIPTION:
 * Runs the real window: each delay, color, priority and tooltip control of a
 * category or a section posts its own message and nothing else; a refused value
 * is said on the field and posts nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openWindow, state, category } = require('./lib/mutation-editor-tools-config.cjs');

// The page asks its host for the state once, at once or when the document is ready.
{
	const ready = openWindow();
	assert.deepEqual(ready.take(), ['ready']);
	const loading = openWindow({ readyState: 'loading' });
	assert.deepEqual(loading.take(), []);
	loading.document.dispatchEvent(new loading.context.Event('DOMContentLoaded'));
	assert.deepEqual(loading.take(), ['ready']);
}

// The three window buttons.
{
	const page = openWindow();
	page.take();
	const [grey, resetAll, close] = page.all('.actions button');
	page.press(grey);
	assert.deepEqual(page.take(), [{ action: 'set_all_grey' }]);
	page.press(resetAll);
	assert.deepEqual(page.take(), [{ action: 'reset_all' }]);
	page.press(close);
	assert.deepEqual(page.take(), [{ action: 'close' }]);
}

/** A window with one category, its file controls then its section controls. */
function opened(cat = category(), more = {}) {
	const page = openWindow();
	page.push(state({ categories: [cat], ...more }));
	page.take();
	return page;
}

const personal = () =>
	category({ personal_path: '/p/x.toml', ext_id: 'ext.a', sections: [{ name: 'sec' }] });
const levels = [
	['.cat-head', '', 'ANY_DELAY', 'ANY_PRIORITY'],
	['.sec', 'sec', 'ANY_ANY_DELAY', 'ANY_ANY_PRIORITY']
];
const field = (page, level, name) => page.$(`${level} .field-${name}`);
const control = (page, level, name) => field(page, level, name).querySelector('input, select');
const reset = (page, level, name) => field(page, level, name).querySelector('.reset');

for (const [level, sec] of levels) {
	for (const [cat, path, ext] of [
		[category(), '', ''],
		[personal(), '/p/x.toml', 'ext.a']
	]) {
		const page = opened(cat);
		const base = (action, more = {}) => ({
			action,
			category: 'cat',
			group: 'common',
			section: sec,
			personal_path: path,
			ext_id: ext,
			...more
		});
		const check = (act, message) => {
			act();
			assert.deepEqual(page.take(), [message], `${level} ${message.action} ${path}`);
		};
		check(
			() => page.change(control(page, level, 'delay'), '1500'),
			base('set_delay', { ms: 1500 })
		);
		check(() => page.change(control(page, level, 'delay'), ''), base('clear_delay'));
		check(() => page.press(reset(page, level, 'delay')), base('clear_delay'));
		check(
			() => page.change(control(page, level, 'color'), '#0000FF'),
			base('set_color', { hex: '#0000FF' })
		);
		check(() => page.press(reset(page, level, 'color')), base('clear_color'));
		check(
			() => page.change(control(page, level, 'priority'), '42'),
			base('set_priority', { priority: 42 })
		);
		check(() => page.change(control(page, level, 'priority'), '  '), base('clear_priority'));
		check(() => page.press(reset(page, level, 'priority')), base('clear_priority'));
		const box = control(page, level, 'tooltip');
		check(
			() => {
				box.checked = false;
				page.change(box);
			},
			base('set_tooltip', { show_tooltip: false })
		);
		check(
			() => {
				box.checked = true;
				page.change(box);
			},
			base('set_tooltip', { show_tooltip: true })
		);
		reset(page, level, 'tooltip').disabled = false;
		check(() => page.press(reset(page, level, 'tooltip')), base('clear_tooltip'));
		// Without a chosen color there is nothing to set.
		page.change(control(page, level, 'color'), 'no such color');
		assert.deepEqual(page.take(), [], `${level} empty color`);
	}
}

// A refused value is said on the field with the accepted range and sends nothing.
for (const [level, , delayKey, priorityKey] of levels) {
	const page = opened();
	for (const [name, key, value] of [
		['delay', delayKey, '-5'],
		['delay', delayKey, '12.5'],
		['priority', priorityKey, '101'],
		['priority', priorityKey, '-1']
	]) {
		const input = control(page, level, name);
		input.reported = 0;
		page.change(input, value);
		assert.deepEqual(page.take(), [], `${level} ${name} ${value}`);
		const expected = page.run(
			`(() => { const V = window.ErgoptiValueCheck; const entry = V.entryFor(V.SCHEMA, V.KEY.HOTSTRINGS_CONFIG_${key});` +
				`return V.renderMessage(V.messageParts(entry, V.parseEntry(entry, '${value}')), _t); })()`
		);
		assert.ok(expected.length > 0);
		assert.equal(input.customMessage, expected, `${level} ${name} ${value}`);
		assert.equal(input.reported, 1);
		// An admitted value clears the complaint.
		page.change(input, '10');
		assert.equal(input.customMessage, '');
		assert.equal(page.take().length, 1);
	}
}

// Text the number field cannot read is refused, not taken for a blank.
for (const name of ['delay', 'priority']) {
	const page = opened();
	const input = control(page, '.cat-head', name);
	input.validity = { badInput: true };
	page.change(input, '');
	assert.deepEqual(page.take(), [], name);
	assert.notEqual(input.customMessage, '', name);
	assert.equal(input.reported, 1, name);
}

console.log('[OK] every control of the window sends its own message and nothing else.');
