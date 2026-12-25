// apps/ergotype/tests/web/unit/page-board.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Board Tests
 * DESCRIPTION:
 * What the trainer asks its keyboard to draw: the layout's keys on its board
 * and look, the next key and its modifiers with the line that names them, and
 * the pressed key, lit right or wrong until shortly after its release.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { getGeometry, openPage, plain, say, sayNext, settle } = require('./page-fixture.cjs');

// How long a wrong key waits for a driver's Backspace, and a key stays lit.
const REPLACE_MS = 60;
const HIT_HOLD_MS = 120;

// ============================
// ======= 1/ Layout ==========
// ============================

test("the board is mounted once with the layout's keys, then updated", async () => {
	const page = await openPage();
	assert.equal(page.board.mounts.length, 1);
	const { container, config } = page.board.mounts[0];
	assert.equal(container.id, 'tr-board');
	assert.equal(config.model.name, 'Ergopti');
	assert.deepEqual(plain(config.model.keys.KeyA.base), { kind: 'text', text: 'a' });
	assert.equal(config.geometry, getGeometry('iso'));
	const { labels, ...options } = plain(config.options);
	assert.equal(typeof labels, 'object');
	assert.deepEqual(options, {
		name: 'Ergopti',
		slots: ['base', 'shift'],
		keycap: true,
		deadKey: null,
		keys: { Space: { caption: 'Ergopti' } }
	});
	const { look, magnifier, legend, table, colorLegend } = config;
	assert.deepEqual(
		[look, magnifier, legend, table, colorLegend],
		['classic', false, false, false, 'fingers']
	);

	page.paint();
	const before = page.board.updates.length;
	page.pick('tr-layout', 'zeta');
	assert.equal(page.board.mounts.length, 1);
	assert.equal(page.board.updates.length, before + 1);
	const change = page.board.updates.at(-1);
	assert.deepEqual(Object.keys(change).sort(), ['geometry', 'look', 'model', 'options']);
	assert.equal(change.geometry, getGeometry('ansi'));
	assert.equal(change.options.name, 'Zeta');
	assert.deepEqual(
		plain(change.options.keys),
		{ Space: { caption: 'Zeta' } },
		'no mark of the old text'
	);
	assert.equal(page.text('tr-board-title'), say('.board_title', { name: 'Zeta' }));
	page.pick('tr-layout', 'azerty');
	assert.equal(page.board.updates.at(-1).geometry, getGeometry('iso'));
});

test('the accessibility menu gives the board its contrast look, and takes it back', async () => {
	const page = await openPage();
	page.rootAttribute('data-a11y-contrast', 'high');
	assert.deepEqual(plain(page.board.updates.at(-1)), { look: 'contrast' });
	page.pick('tr-layout', 'azerty');
	assert.equal(page.board.updates.at(-1).look, 'contrast');
	page.rootAttribute('data-a11y-contrast', 'normal');
	assert.deepEqual(plain(page.board.updates.at(-1)), { look: 'classic' });
	// Before the board is there, the change is read when it is mounted.
	const early = await openPage({ search: '?layout=thin' });
	early.rootAttribute('data-a11y-contrast', 'high');
	assert.equal(early.board.mounts.length, 0);
	await early.layoutsArrive();
	assert.equal(early.board.mounts[0].config.look, 'contrast');
});

test('a layout with an unknown board or fingering is refused by name', async () => {
	const page = await openPage({
		data(data) {
			data.layouts[1].geometry = 'round';
			data.layouts[2].fingering = 'feet';
		}
	});
	await assert.rejects(page.pick('tr-layout', 'zeta').results[0], {
		message: 'typing trainer: zeta has the unknown board round'
	});
	await assert.rejects(page.pick('tr-layout', 'azerty').results[0], {
		message: 'typing trainer: no fingering feet'
	});
	await assert.rejects(page.pick('tr-layout', 'gone').results[0], {
		message: 'typing trainer: no layout '
	});
});

// ============================
// ======= 2/ Keys ============
// ============================

test('the next line names the finger and level, or the character alone', async () => {
	const page = await openPage({ text: 'Az\u2019.' });
	assert.equal(page.text('tr-next'), sayNext('A', 'lp', 'shift'));
	page.paint();
	assert.deepEqual(page.marks(), {
		KeyA: ['tr-next-key'],
		ShiftLeft: ['keyviz-pressed'],
		ShiftRight: ['keyviz-pressed']
	});
	page.down('KeyA', { shiftKey: true });
	assert.equal(
		page.text('tr-next'),
		say('.next_unknown', { char: 'z' }),
		'no finger is given its key'
	);
	page.press('IntlRo');
	// The typographic apostrophe is typed by the plain one's key.
	assert.equal(page.text('tr-next'), sayNext('\u2019', 'rm', 'shift'));
});

test('the board is redrawn once after the text paints, for the latest stroke', async () => {
	const page = await openPage({ text: 'abes.' });
	page.paint();
	const before = page.board.updates.length;
	page.press('KeyA', 'KeyQ', 'KeyD');
	assert.equal(page.board.updates.length, before);
	page.clock.frame();
	assert.equal(page.board.updates.length, before, 'the frame paints the text first');
	page.clock.advance(0);
	assert.equal(page.board.updates.length, before + 1);
	const { options } = page.board.updates.at(-1);
	assert.deepEqual(Object.keys(page.board.updates.at(-1)), ['options']);
	assert.deepEqual(plain(options), {
		slots: ['base', 'shift'],
		keycap: true,
		deadKey: null,
		keys: {
			KeyD: { classes: ['tr-key-right'] },
			KeyS: { classes: ['tr-next-key'] },
			Space: { caption: 'Ergopti' }
		}
	});
	page.press('KeyS');
	page.paint();
	assert.equal(page.board.updates.length, before + 2, 'the next key draws again');
});

test('a key stays lit until shortly after its release', async () => {
	const page = await openPage({ text: 'abes.' });
	page.down('KeyA');
	page.clock.advance(1000);
	page.paint();
	assert.deepEqual(page.marks().KeyA, ['tr-key-right'], 'held, it stays lit');
	page.up('KeyJ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(page.marks().KeyA, ['tr-key-right'], 'another key is released');
	page.up('KeyA');
	page.clock.advance(HIT_HOLD_MS - 1);
	page.paint();
	assert.deepEqual(page.marks().KeyA, ['tr-key-right']);
	page.clock.advance(1);
	page.paint();
	assert.deepEqual(page.marks(), { KeyQ: ['tr-next-key'] });
	page.up('KeyA');
	assert.equal(page.clock.timers.size, page.clock.intervals(), 'nothing more to put out');
});

test('a key pressed while the last one goes out keeps its own light', async () => {
	const page = await openPage({ text: 'abes.' });
	page.press('KeyA');
	page.clock.advance(HIT_HOLD_MS - 20);
	page.down('KeyQ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(page.marks().KeyQ, ['tr-key-right']);
});

test('a wrong key lights wrong, until its release or shortly after', async () => {
	const held = await openPage({ text: 'ab.' });
	held.down('KeyD');
	held.clock.advance(REPLACE_MS);
	held.paint();
	assert.deepEqual(held.marks(), { KeyD: ['tr-key-wrong'], KeyA: ['tr-next-key'] });
	held.clock.advance(1000);
	held.paint();
	assert.deepEqual(held.marks().KeyD, ['tr-key-wrong'], 'held, it stays lit');
	held.up('KeyD');
	held.clock.advance(HIT_HOLD_MS);
	held.paint();
	assert.equal(held.marks().KeyD, undefined);

	// Released before it was judged: it is put out by itself.
	const released = await openPage({ text: 'ab.' });
	released.press('KeyD');
	released.clock.advance(REPLACE_MS);
	released.paint();
	assert.deepEqual(released.marks().KeyD, ['tr-key-wrong']);
	released.clock.advance(HIT_HOLD_MS);
	released.paint();
	assert.equal(released.marks().KeyD, undefined);

	// A key whose release the field never hears, the focus gone elsewhere.
	const left = await openPage({ text: 'ab.' });
	left.down('KeyD');
	left.$('tr-drill').focus();
	left.clock.advance(REPLACE_MS + HIT_HOLD_MS);
	left.paint();
	assert.equal(left.marks().KeyD, undefined);
});

test('a key put out while a new text is written waits for it', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	page.click('tr-new');
	page.clock.advance(HIT_HOLD_MS);
	await settle();
	page.paint();
	assert.deepEqual(page.marks(), { KeyA: ['tr-next-key'] });
});
