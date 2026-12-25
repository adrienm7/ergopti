// packages/analysis/optimizer/tests/web/unit/page_saved.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Saved Choices Tests
 * DESCRIPTION:
 * What the Optimiser keeps in this browser and what it opens on at the next
 * visit: every saved field put back, each value it cannot use skipped alone, the
 * same page without storage. page_saved_history.test.js covers Undo and Redo.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { TEXT, change, openPage, said } = require('./support/optimizer_page.js');
const { storedKeys } = require('./support/stored_keys.js');

// The names of what the page and the Studio store, read from a page that writes them.
let keys;
test.before(async () => {
	keys = await storedKeys();
});

const SWITCHES_OFF = {
	moveDigits: false,
	digitsOutsideNumberRow: false,
	lettersOnNumberRow: false,
	movePunctuation: false,
	moveSymbols: false,
	altgr: false,
	deadKeyLayer: false,
	thumbKeys: false
};
// What a first visit keeps, on a machine of three threads.
const FIRST_VISIT = {
	corpus: 'fr_swann',
	start: 'azerty',
	startMode: 'layout',
	keyboard: 'iso',
	switches: SWITCHES_OFF,
	pinnedCodes: [],
	qwertyPins: [],
	shortcutMode: 'letter',
	placeTab: 'pins',
	zones: {},
	seconds: '30',
	iterations: '4000',
	restarts: '2',
	seed: '1',
	accuracy: 'full',
	method: 'late_acceptance',
	changeWeight: '0',
	changeLimit: false,
	changeMax: '6',
	plusTyping: false,
	plusSections: [],
	exportFormat: 'toml'
};
// Every choice away from its first value.
const EVERY_CHOICE = {
	corpus: 'custom',
	start: 'bepo',
	startMode: 'random',
	keyboard: 'corne',
	switches: Object.fromEntries(Object.keys(SWITCHES_OFF).map((id) => [id, true])),
	pinnedCodes: ['KeyQ', 'KeyW'],
	qwertyPins: ['c', 'z'],
	shortcutMode: 'shortcut',
	placeTab: 'zones',
	zones: { a: ['KeyD', 'KeyS'], e: ['KeyK'] },
	seconds: '45',
	iterations: '250',
	restarts: '12',
	seed: '77',
	accuracy: 'fast',
	method: 'tabu',
	changeWeight: '2.5',
	changeLimit: true,
	changeMax: '14',
	plusTyping: true,
	plusSections: ['rolls.hc', 'rolls.sx'],
	exportFormat: 'klc'
};

/** A page opened on the choices kept by an earlier visit. */
const visit = (choices, options) =>
	openPage(
		Object.assign({}, options, {
			local: Object.assign({ [keys.choices]: JSON.stringify(choices) }, options && options.local)
		})
	);

/** The radio button ticked under a name. */
const ticked = (page, name) => {
	const button = page.root.querySelector(`input[name="${name}"]:checked`);
	return button && button.value;
};

// ====================================
// ======= 1/ What is kept ============
// ====================================

test('a first visit keeps the choices it opens on', () => {
	const page = openPage();
	assert.deepEqual(page.local.json(keys.choices), FIRST_VISIT);
	assert.deepEqual([...page.local.entries.keys()], [keys.choices]);
	// Another version of either name would lose what the readers have kept.
	assert.match(keys.choices, /\.layout_optimizer\.v1$/);
	assert.match(keys.text, /\.layout_optimizer\.text\.v1$/);
});

test('the restarts offered follow the threads of the machine, from one to eight', () => {
	const restarts = (threads) => openPage({ threads }).$('lo-restarts').value;
	assert.equal(restarts(16), '8');
	assert.equal(restarts(1), '1');
	// A browser that hides its threads counts as two, one of them for the page.
	assert.equal(restarts(0), '1');
});

test('opening writes the choices once, all back in place', () => {
	const written = [];
	visit(EVERY_CHOICE, {
		before({ localStorage }) {
			const { setItem } = localStorage;
			localStorage.setItem = function (key, value) {
				if (key === keys.choices) written.push(JSON.parse(value));
				return setItem.call(this, key, value);
			};
		}
	});
	// A tab closed half way would otherwise keep the defaults of what was not back yet.
	assert.deepEqual(written, [EVERY_CHOICE]);
});

test('a text cleared from its box is forgotten', async () => {
	const page = openPage();
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-text'), `${TEXT}\n`);
	await page.clock.advance(400);
	assert.deepEqual(page.local.json(keys.text), { text: TEXT });
	change(page.$('lo-text'), '');
	await page.clock.advance(400);
	assert.equal(page.local.entries.has(keys.text), false);
});

test('a browser that refuses its storage gives the same page and forgets it', async () => {
	const page = openPage({ blocked: true });
	assert.equal(page.$('lo-start').value, 'azerty');
	change(page.$('lo-seconds'), '12');
	change(page.$('lo-text'), TEXT);
	await page.clock.advance(400);
	assert.equal(page.$('lo-seconds').value, '12');
	assert.equal(
		page.$('lo-text-status').textContent,
		said('layout_optimizer.corpus.text_ready', { chars: TEXT.length })
	);
	assert.equal(page.local.entries.size, 0);
});

// ====================================
// ======= 2/ What is put back ========
// ====================================

test('the next visit opens on every choice kept, shown as it was left', () => {
	// The end of line was not written by the page: a visit leaves the entry alone.
	const kept = JSON.stringify({ text: `${TEXT}\n` });
	const page = visit(EVERY_CHOICE, { local: { [keys.text]: kept } });
	assert.deepEqual(page.local.json(keys.choices), EVERY_CHOICE);
	assert.equal(page.local.entries.get(keys.text), kept);

	assert.equal(page.$('lo-corpus').value, 'custom');
	assert.equal(page.$('lo-custom').hidden, false);
	assert.equal(page.$('lo-text').value, `${TEXT}\n`);
	assert.equal(
		page.$('lo-text-status').textContent,
		said('layout_optimizer.corpus.text_ready', { chars: TEXT.length })
	);
	assert.equal(ticked(page, 'lo-start-mode'), 'random');
	assert.equal(ticked(page, 'lo-shortcut-mode'), 'shortcut');
	assert.equal(page.$('lo-tab-zones').getAttribute('aria-selected'), 'true');
	assert.equal(
		page.$('lo-zones-summary').textContent,
		[
			said('layout_optimizer.zones.summary', { char: 'a', count: 2 }),
			said('layout_optimizer.zones.summary', { char: 'e', count: 1 })
		].join(' · ')
	);
	assert.equal(page.$('lo-change-max').disabled, false);
	assert.equal(page.$('lo-shortcuts').checked, true);
	assert.equal(page.$('lo-switch-thumbKeys').disabled, false);
});

test('a layout of the editor kept as the start is chosen once the editor lists it', () => {
	const page = visit({ start: 'editor_mine' });
	assert.equal(page.$('lo-start').value, 'azerty');
	const mine = { ...page.E.libraryLayouts()[0], id: 'editor_mine', name: 'Mine' };
	page.window.LAYOUT_ANALYSIS_FILES.publishEditorLayouts([mine]);
	assert.equal(page.$('lo-start').value, 'editor_mine');
});

test('the sections ticked here win over those of the Comparer, which serve until then', () => {
	const local = {
		[keys.scoreSettings]: JSON.stringify({ plusSections: ['rolls.cx'] })
	};
	const sections = (choices) => visit(choices, { local }).local.json(keys.choices).plusSections;
	assert.deepEqual(sections({}), ['rolls.cx']);
	assert.deepEqual(sections({ plusSections: [] }), []);
});

// ====================================
// ======= 3/ What is skipped =========
// ====================================

test('each kept value the page cannot use is skipped, and only that one', () => {
	const page = visit({
		corpus: 'gone',
		start: 'gone',
		startMode: 'sideways',
		keyboard: 'gone',
		switches: { altgr: 'yes', moveSymbols: true },
		pinnedCodes: [4, 'KeyQ', null],
		qwertyPins: 'zxcv',
		shortcutMode: 'gone',
		placeTab: 'gone',
		zones: { a: 'KeyQ', e: [], r: [4], t: ['KeyT', 4] },
		seconds: '12s',
		iterations: 'x12',
		restarts: 12,
		seed: '99',
		accuracy: 'gone',
		method: 'gone',
		changeWeight: 'a lot',
		changeLimit: 'yes',
		changeMax: '12x',
		plusTyping: 'yes',
		plusSections: ['gone', 'rolls.hc'],
		exportFormat: 'nav'
	});
	assert.deepEqual(page.local.json(keys.choices), {
		...FIRST_VISIT,
		switches: { ...SWITCHES_OFF, moveSymbols: true },
		pinnedCodes: ['KeyQ'],
		zones: { t: ['KeyT'] },
		seed: '99',
		plusSections: ['rolls.hc']
	});
	assert.equal(ticked(page, 'lo-start-mode'), 'layout');
	assert.equal(ticked(page, 'lo-shortcut-mode'), 'letter');
});

test('a change cost or a limit that is no text of digits in its range is skipped', () => {
	/** What is kept of a cost and a limit where the page starts from a cost of 1. */
	const kept = (changeWeight, changeMax) => {
		const page = visit(
			{ changeWeight, changeMax, startMode: '', shortcutMode: '' },
			{
				before(window) {
					const { LAYOUT_ANALYSIS_DATA: data } = window;
					data.change_penalty = { ...data.change_penalty, default_preset: 'balanced' };
				}
			}
		);
		const saved = page.local.json(keys.choices);
		return [saved.changeWeight, saved.changeMax];
	};
	// Both ends of the range are costs the slider can hold.
	assert.deepEqual(kept('0', '0'), ['0', '0']);
	assert.deepEqual(kept('5', '120'), ['5', '120']);
	assert.deepEqual(kept('-1', 'x12'), ['1', '6']);
	assert.deepEqual(kept('5.1', 12), ['1', '6']);
	assert.deepEqual(kept(3, undefined), ['1', '6']);
});

test('what cannot be read is as on a first visit, and the text kept beside it stays', () => {
	const text = JSON.stringify({ text: TEXT });
	const opened = (choices, own) => {
		const page = openPage({ local: { [keys.choices]: choices, [keys.text]: own } });
		assert.deepEqual(page.local.json(keys.choices), FIRST_VISIT);
		return page.$('lo-text').value;
	};
	assert.equal(opened('{"seed":', text), TEXT);
	assert.equal(opened('5', text), TEXT);
	assert.equal(opened('{}', '{"text":5}'), '');
});
