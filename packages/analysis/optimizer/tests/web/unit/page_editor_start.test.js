// packages/analysis/optimizer/tests/web/unit/page_editor_start.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Start From the Editor Tests
 * DESCRIPTION:
 * A start that is a layout open in « Éditer »: the page shows its keys, keeps
 * its fixed keys and zones, begins its history on it, and follows it as the
 * editor changes or closes it. The page used to draw its first board, prune the
 * zones and start the history before it read the editor's list.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { keyOf, pressedOn } = require('./support/boards.js');
const { change, openPage, plain, said } = require('./support/optimizer_page.js');
const { storedKeys } = require('./support/stored_keys.js');

const PINS = 'lo-pin-board';
const { E } = openPage({ mount: false });
let keys = null;
test.before(async () => {
	keys = await storedKeys();
});

/** QWERTY as the editor publishes it, some base characters replaced. */
function mine(characters = {}) {
	const { rows } = plain(E.libraryLayouts().find(({ id }) => id === 'qwerty'));
	for (const [code, char] of Object.entries(characters)) rows[code][0] = char;
	return { id: 'editor_mine', name: 'Mine', rows };
}

/** The page of a reader who comes back to some choices; the editor holds some layouts. */
const visit = (choices, layouts, session) =>
	openPage({
		local: {
			[keys.choices]: JSON.stringify(choices),
			...(layouts && { [keys.editorLayouts]: JSON.stringify(layouts) })
		},
		session
	});
const kept = (page) => page.local.json(keys.choices);
const shown = (page, code) => keyOf(page, PINS, code).textContent;
const publish = (page, layouts) => page.window.LAYOUT_ANALYSIS_FILES.publishEditorLayouts(layouts);

test('the board shows the saved start, its fixed keys pressed', () => {
	const page = visit({ start: 'editor_mine', pinnedCodes: ['KeyQ'] }, [mine({ KeyQ: 'ø' })]);
	assert.equal(shown(page, 'KeyQ'), 'ø');
	assert.deepEqual(pressedOn(page, PINS), ['KeyQ']);
});

test('the zones of the saved start stay, on characters the default one lacks', () => {
	const zones = { ø: ['KeyF'] };
	const page = visit({ start: 'editor_mine', zones }, [mine({ KeyQ: 'ø' })]);
	assert.deepEqual(kept(page).zones, zones);
});

test('a saved start the editor has not listed yet waits, with its zones', () => {
	const zones = { ø: ['KeyF'] };
	const page = visit({ start: 'editor_mine', zones });
	assert.equal(page.$('lo-start').value, 'azerty');
	assert.equal(kept(page).start, 'editor_mine');
	assert.deepEqual(kept(page).zones, zones);
	publish(page, [mine({ KeyQ: 'ø' })]);
	assert.equal(page.$('lo-start').value, 'editor_mine');
	assert.equal(shown(page, 'KeyQ'), 'ø');
	assert.deepEqual(kept(page).zones, zones);
});

test('a run takes the start shown, not the zones of one still awaited', async () => {
	const page = openPage({
		local: {
			[keys.choices]: JSON.stringify({ start: 'editor_mine', zones: { ø: ['KeyF'] } })
		},
		workers: true
	});
	page.$('lo-run').click();
	await page.clock.advance(0);
	const { request } = page.workers[0].sent[0];
	assert.equal(request.start.id, 'azerty');
	assert.deepEqual(request.options.zones, {});
	assert.equal(kept(page).start, 'azerty');
});

test('undoing the first change leaves the saved start', () => {
	const page = visit({ start: 'editor_mine' }, [mine()]);
	change(page.$('lo-seed'), '7');
	assert.match(page.$('lo-undo').getAttribute('aria-label'), /step=edit_history\.step\.search/);
	page.$('lo-undo').click();
	assert.equal(page.$('lo-seed').value, '1');
	assert.equal(page.$('lo-start').value, 'editor_mine');
});

test('the layout handed over is on the board; the start in use keeps its fixed keys', () => {
	const choices = { start: 'editor_mine', pinnedCodes: ['KeyQ'] };
	const again = visit(choices, [mine({ KeyQ: 'ø' })], { [keys.handOff]: 'editor_mine' });
	assert.equal(shown(again, 'KeyQ'), 'ø');
	assert.deepEqual(kept(again).pinnedCodes, ['KeyQ']);
	const other = visit({ ...choices, start: 'colemak' }, [mine({ KeyQ: 'ø' })], {
		[keys.handOff]: 'editor_mine'
	});
	assert.equal(shown(other, 'KeyQ'), 'ø');
	assert.deepEqual(kept(other).pinnedCodes, []);
});

test('the board and the score follow the layout as the editor changes and closes it', async () => {
	const page = visit({ start: 'editor_mine' }, [mine()]);
	const figure = () => page.root.querySelector('.answer-figure').textContent;
	await page.clock.advance(1000);
	const before = figure();
	publish(page, [mine({ KeyE: 'z', KeyZ: 'e' })]);
	assert.equal(shown(page, 'KeyE'), 'z');
	await page.clock.advance(1000);
	assert.notEqual(figure(), before);
	publish(page, []);
	assert.equal(page.$('lo-start').value, 'azerty');
	assert.equal(shown(page, 'KeyQ'), 'a');
});

test('the zones of a listed start go when it has no such character', () => {
	const zones = { e: ['KeyD'], ø: ['KeyF'] };
	const page = visit({ start: 'editor_mine', zones }, [mine()]);
	assert.deepEqual(kept(page).zones, { e: ['KeyD'] });
});

test('a saved start the editor closes then opens again is chosen again, a run between or not', async () => {
	for (const searched of [false, true]) {
		const page = openPage({
			local: {
				[keys.choices]: JSON.stringify({ start: 'editor_mine' }),
				[keys.editorLayouts]: JSON.stringify([mine()])
			},
			workers: true
		});
		if (searched) {
			page.$('lo-run').click();
			await page.clock.advance(0);
			assert.equal(page.workers[0].sent[0].request.start.id, 'editor_mine');
		}
		publish(page, []);
		assert.equal(page.$('lo-start').value, 'azerty');
		publish(page, [mine()]);
		assert.equal(page.$('lo-start').value, 'editor_mine', `searched: ${searched}`);
	}
});

test('the starts have a group of the editor only while it holds a layout', () => {
	const groups = (page) =>
		page
			.$('lo-start')
			.querySelectorAll('optgroup')
			.map((group) => group.label);
	const library = said('layout_optimizer.start.library_group');
	const page = visit({});
	assert.deepEqual(groups(page), [library]);
	publish(page, [mine()]);
	assert.deepEqual(groups(page), [said('layout_optimizer.start.editor_group'), library]);
	publish(page, []);
	assert.deepEqual(groups(page), [library]);
});

test('opening on a layout of the editor draws the board once', () => {
	const drawn = [];
	openPage({
		local: {
			[keys.choices]: JSON.stringify({ start: 'editor_mine' }),
			[keys.editorLayouts]: JSON.stringify([mine()])
		},
		before(window) {
			const { draw } = window.LAYOUT_KEYVIZ;
			window.LAYOUT_KEYVIZ = {
				...window.LAYOUT_KEYVIZ,
				draw(box, ...rest) {
					drawn.push(box.id);
					return draw(box, ...rest);
				}
			};
		}
	});
	assert.deepEqual(drawn, [PINS]);
});
