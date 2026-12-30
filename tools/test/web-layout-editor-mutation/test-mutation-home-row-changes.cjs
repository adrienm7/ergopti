// tools/test/web-layout-editor-mutation/test-mutation-home-row-changes.cjs

/**
 * ==============================================================================
 * MODULE: Home Row Window Changes
 * DESCRIPTION:
 * What the window of the home row modifiers asks its host: one message per
 * change, the whole `[home_row]` table it keeps, and nothing when a change says
 * nothing or a time cannot be read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	BOARD,
	HANDS,
	hostState,
	keysOf,
	loadHomeRow
} = require('../ui-pages/support/mutation-home-row-page.cjs');

const set = (home_row) => ({ session: 'home-row-1', action: 'set', home_row });

/** An opened window, its ready message consumed. */
function opened(over) {
	const page = loadHomeRow();
	page.open(over);
	return page;
}

test('the window says it is ready, then nothing while it draws a state', () => {
	const page = loadHomeRow();
	assert.deepEqual(page.posted(), ['ready']);
	page.open();
	assert.deepEqual(page.posted(), []);
});

test('each switch sends one message with the table it changes', () => {
	const page = opened();
	assert.deepEqual(page.set('enabled', 'checked', true), [set({ enabled: true })]);
	assert.deepEqual(page.set('opposite', 'checked', false), [set({ opposite_hand: false })]);
	assert.deepEqual(page.set('one-shots', 'checked', true), [set({ layer_one_shots: true })]);
	assert.deepEqual(page.set('layer-hand', 'value', 'both'), [set({ one_shot_hand: 'both' })]);
});

test('a ready-made order is sent as its name, the own choice sends nothing', () => {
	const page = opened();
	assert.deepEqual(page.set('order', 'value', 'gasc'), [set({ preset: 'gasc' })]);
	assert.deepEqual(page.set('order', 'value', 'gacs'), [set({})]);
	const own = opened({ settings: { keys: { ...keysOf('gacs'), KeyA: 'ctrl' } } });
	assert.deepEqual(own.set('order', 'value', 'own'), []);
});

test('a modifier chosen for a home row key is kept, « none » takes it away', () => {
	const page = opened();
	page.board().onKey({ key: { id: 'KeyA' } });
	assert.deepEqual(page.set('chosen', 'value', 'ctrl'), [
		set({ keys: { ...keysOf('gacs'), KeyA: 'ctrl' } })
	]);
	// The empty hand of the little finger is what the file says for « none ».
	const [{ home_row }] = page.set('chosen', 'value', '');
	assert.deepEqual(home_row, { keys: { ...keysOf('gacs'), KeyA: '' } });
});

test('a hand chosen for another key is sent with that key alone', () => {
	const page = opened();
	page.board().onKey({ key: { id: 'KeyQ' } });
	assert.deepEqual(page.set('chosen', 'value', 'right'), [set({ hands: { KeyQ: 'right' } })]);
});

test('the hands of the fingering are taken over in one message', () => {
	const fingering = JSON.stringify({ profiles: { mine: { fingers: { KeyQ: 'ri', KeyY: 'li' } } } });
	const page = opened({ fingering });
	assert.equal(page.el('fingering-item').hidden, false);
	page.el('fingering').click();
	assert.deepEqual(page.posted(), [set({ hands: { KeyQ: 'right', KeyY: 'left' } })]);
});

test('the fingering is offered only when it would move a key', () => {
	assert.equal(opened().el('fingering-item').hidden, true);
	assert.equal(opened({ fingering: 'not json' }).el('fingering-item').hidden, true);
	const same = JSON.stringify({ profiles: { mine: { fingers: { KeyQ: 'lp' } } } });
	assert.equal(opened({ fingering: same }).el('fingering-item').hidden, true);
});

test('the defaults keep what is switched on and drop every other choice', () => {
	const page = opened({
		platform: 'macos',
		settings: {
			enabled: true,
			layer_one_shots: true,
			one_shot_hand: 'right',
			opposite_hand: false,
			hold_ms: 400,
			prior_idle_ms: 0,
			quick_tap_ms: 10,
			keys: { ...keysOf('gacs'), KeyF: 'alt' },
			hands: { ...HANDS, KeyQ: 'right' }
		}
	});
	page.el('defaults').click();
	assert.deepEqual(page.posted(), [set({ enabled: true, layer_one_shots: true })]);
});

test('restart and close each send their own message', () => {
	const page = opened({ needs_restart: true });
	assert.equal(page.el('restart-section').hidden, false);
	page.el('restart').click();
	assert.deepEqual(page.posted(), [{ session: 'home-row-1', action: 'restart' }]);
	page.el('close').click();
	assert.deepEqual(page.posted(), [{ action: 'cancel', session: 'home-row-1' }]);
});

test('before the host answered, closing names no session', () => {
	const page = loadHomeRow();
	page.posted();
	page.el('close').click();
	assert.deepEqual(page.posted(), [{ action: 'cancel', session: '' }]);
});

test('Escape closes, unless something else already took the key', () => {
	const page = opened();
	page.document.dispatch('keydown', { key: 'Escape' });
	assert.deepEqual(page.posted(), [{ action: 'cancel', session: 'home-row-1' }]);
	page.document.dispatch('keydown', { key: 'Enter' });
	page.document.dispatch('keydown', { key: 'Escape', defaultPrevented: true });
	assert.deepEqual(page.posted(), []);
});

test('a time is rounded and kept within its bounds', () => {
	const page = opened();
	const [low, high] = BOARD.bounds.hold_ms;
	const sent = (value) => page.set('hold_ms', 'value', value).map((m) => m.home_row.hold_ms);
	assert.deepEqual(sent('300.6'), [301]);
	assert.deepEqual(sent('5'), [low]);
	assert.deepEqual(sent('99999'), [high]);
	assert.deepEqual(sent(String(low)), [low]);
	assert.deepEqual(sent(String(high)), [high]);
	assert.deepEqual(page.set('prior_idle_ms', 'value', '-3'), [set({ prior_idle_ms: 0 })]);
	assert.deepEqual(page.set('quick_tap_ms', 'value', '120'), [set({ quick_tap_ms: 120 })]);
});

test('a time that cannot be read sends nothing and shows the one in force again', () => {
	const page = opened({ settings: { hold_ms: 320 } });
	for (const bad of ['', 'abc', 'Infinity']) {
		assert.deepEqual(page.set('hold_ms', 'value', bad), [], bad);
		assert.equal(page.el('hold_ms').value, '320', bad);
	}
});

test('the answer of another session changes nothing', () => {
	const page = opened();
	page.receive(hostState({ session: 'other' }));
	page.el('close').click();
	assert.deepEqual(page.posted(), [{ action: 'cancel', session: 'home-row-1' }]);
});

test('the host’s answer to a write is said, an answer without one says nothing', () => {
	const page = opened();
	assert.equal(page.el('status').textContent, '');
	page.open({ notice: 'saved' });
	assert.equal(page.el('status').textContent, 'keepawake.library.saved');
	page.open({ notice: 'write_refused' });
	assert.equal(page.el('status').textContent, 'shortcut_sequences.editor.write_refused');
	page.open();
	assert.equal(page.el('status').textContent, 'shortcut_sequences.editor.write_refused');
});
