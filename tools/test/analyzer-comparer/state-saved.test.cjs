// tools/test/analyzer-comparer/state-saved.test.cjs

/**
 * ==============================================================================
 * MODULE: What the Comparer Reads Back From a Visit
 * DESCRIPTION:
 * Mounts the Comparer over the conveniences of an earlier visit and saves them
 * again: readable ones come back whole, unreadable ones give way to defaults.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const {
	value,
	shownView,
	ticked,
	boxOf,
	resave,
	ownLayout,
	IDLE,
	twins
} = require('./state-helpers.cjs');

/** A visit's conveniences, every one set away from its default. */
function fullSave() {
	const E = read('LAYOUT_ANALYSIS');
	const sections = read('window.LAYOUT_HOTSTRING_CATALOGUE')
		.sections.filter((s) => !s.driver_rule)
		.slice(0, 2)
		.map((s) => s.id);
	const blendParts = [
		{ id: 'custom', weight: 0 },
		{ id: 'sample', weight: 2 },
		{ id: 'fr_swann', weight: 1 }
	];
	const userMetrics = Array.from({ length: E.WINDOW_MAX_METRICS + 2 }, (_, i) => ({
		id: `u${i}`,
		name: `Metric ${i}`,
		window: E.WINDOW_KINDS[i % E.WINDOW_KINDS.length],
		query: 'same_finger'
	}));
	userMetrics[0].example = 'pinky_sfb';
	userMetrics[1].example = 'no_such_example';
	const custom = { hash: 'h', tables: E.ngramsFromText('abc abc'), words: { abc: 2 } };
	custom.tables.analysers = {};
	const saved = {
		corpus: 'custom',
		keyboard: 'ansi',
		selected: ['qwerty', 'mine_1', 'gone'],
		custom,
		textMode: 'final',
		plus: ['qwerty'],
		plusTyping: true,
		plusSections: [sections[1], 'no.section', sections[0]],
		imported: [ownLayout('mine_1', 'My own board'), { id: 'broken' }],
		table: {
			columns: ['lsb', 'no_metric', 'sfb'],
			name: 'qw',
			family: twins()[0].family,
			origin: 'registry',
			language: 'fr',
			complete: 'no',
			min: 1,
			max: 200,
			query: 'sfb < 9',
			relative: true,
			fold: true,
			pins: ['qwerty', 'qwerty', 7, 'bepo']
		},
		heat: 'sfb',
		heatLevel: 'altgr',
		heatDiff: true,
		matrixBy: 'points',
		tab: 'table',
		heats: { metric: 'lsb', count: 4, shared: false, level: 'altgr' },
		pick: { origin: 'registry', language: 'fr' },
		pareto: { x: 'mark', y: 'sfs', frontOnly: true },
		blend: blendParts.map((part) => ({ ...part, extra: 1 })),
		traceText: 'abc',
		userMetrics,
		presets: [
			{ name: 'Kept', config: { a: 1 } },
			null,
			{ name: 3, config: {} },
			{ name: '  ', config: {} },
			{ name: 'No config' }
		]
	};
	return { saved, sections, userMetrics, blendParts, custom };
}

/** The ticks, the corpus and the text choices of that visit. */
function keptChoices(now, saved, sections) {
	assert.deepEqual(now.selected, ['qwerty', 'mine_1'], 'a layout that is gone is not ticked');
	assert.equal(now.selectionChosen, true);
	assert.equal(now.corpus, 'custom');
	assert.equal(now.keyboard, 'ansi');
	assert.equal(now.textMode, 'final');
	assert.deepEqual(now.plus, ['qwerty']);
	assert.equal(now.plusTyping, true);
	assert.deepEqual(now.plusSections, sections, 'in the catalogue order, the unknown dropped');
	assert.deepEqual(
		now.imported.map((l) => l.id),
		['mine_1'],
		'a saved value that is no layout is dropped'
	);
}

/** A full or refused storage saves nothing, and the page goes on, its undo too. */
async function refusedStorage() {
	const p = await mount({ saved: { ...IDLE, keyboard: 'iso' } });
	const before = JSON.stringify(p.saved());
	const { setItem } = p.localStorage;
	p.localStorage.setItem = () => {
		throw new Error('QuotaExceededError');
	};
	await p.choose('la-keyboard', 'ansi');
	assert.equal(value(p, 'la-keyboard'), 'ansi');
	assert.equal(JSON.stringify(p.saved()), before);
	await p.press('la-undo');
	assert.equal(value(p, 'la-keyboard'), 'iso', 'the change was still a step');
	p.localStorage.setItem = setItem;
	await p.choose('la-keyboard', 'ansi');
	assert.equal(p.saved().keyboard, 'ansi');
}

/** Everything a visit saved is read back and saved again as it was. */
async function savedKept() {
	await mount({ saved: IDLE });
	const E = read('LAYOUT_ANALYSIS');
	const { saved, sections, userMetrics, blendParts, custom } = fullSave();
	const p = await mount({ saved });
	await resave(p);
	const now = p.saved();
	keptChoices(now, saved, sections);
	assert.deepEqual(now.custom, custom);
	assert.deepEqual(now.table, {
		...saved.table,
		columns: ['lsb', 'sfb'],
		pins: ['qwerty', 'bepo']
	});
	assert.equal(now.heat, 'sfb');
	assert.equal(now.heatLevel, 'altgr');
	assert.equal(now.heatDiff, true);
	assert.equal(now.matrixBy, 'points');
	assert.equal(now.tab, 'table');
	assert.deepEqual(shownView(p), ['table'], 'the view left last time comes back');
	assert.deepEqual(now.heats, saved.heats);
	assert.deepEqual(now.pick, saved.pick);
	assert.deepEqual(now.pareto, saved.pareto);
	assert.deepEqual(now.blend, blendParts, 'a recipe may mix the own texts still listed');
	assert.equal(now.traceText, 'abc');
	assert.deepEqual(
		now.userMetrics,
		userMetrics.slice(0, E.WINDOW_MAX_METRICS).map((m, i) => {
			const { example, ...plain } = m;
			return i === 0 ? m : plain;
		}),
		'at most the engine’s count, an example name only when the page has it'
	);
	assert.deepEqual(now.presets, [{ name: 'Kept', config: { a: 1 } }]);
	await p.choose('la-pick-origin', '');
	await p.choose('la-pick-language', '');
	assert.equal(
		boxOf(p, 'My own board').closest('.la-layout-item').classList.contains('la-own'),
		true,
		'an imported layout is the visitor’s to rename or remove'
	);
	assert.equal(value(p, 'la-keyboard'), 'ansi');
}

/** A saved value of each kind the page cannot read. */
function unreadable() {
	return {
		...IDLE,
		keyboard: 'typewriter',
		custom: { hash: 'h' },
		textMode: 'loud',
		plus: 'qwerty',
		plusTyping: 'yes',
		plusSections: 'all',
		imported: 'layouts',
		table: {
			columns: 'sfb',
			name: 1,
			family: 2,
			origin: 3,
			language: 4,
			complete: 'maybe',
			min: '1',
			max: null,
			query: 5,
			relative: 'yes',
			fold: 1,
			pins: 'qwerty'
		},
		heat: 'colour',
		heatLevel: 3,
		heatDiff: 'yes',
		matrixBy: 'size',
		tab: 'help',
		heats: { metric: 'colour', count: 5, shared: 0, level: 2 },
		pick: { origin: 1, language: 2 },
		pareto: { x: 'lsb', y: 'lsb', frontOnly: 'yes' },
		blend: [],
		traceText: 5,
		userMetrics: [
			null,
			{ id: 1, name: 'n', window: 'bigram', query: 'q' },
			{ id: 'a', name: 'A', window: 'bigram', query: 'q' },
			{ id: 'a', name: 'twice', window: 'bigram', query: 'q' },
			{ id: 'b', name: 2, window: 'bigram', query: 'q' },
			{ id: 'c', name: 'C', window: 'bigram', query: 3 },
			{ id: 'd', name: 'D', window: 'quadgram', query: 'q' }
		],
		presets: { name: 'x' }
	};
}

/** An unreadable ranking table gives the default columns and no filter. */
function refusedTable(shown) {
	const defaults = [
		'sfb',
		'sfs',
		'lsb',
		'scissors',
		'roll_in',
		'roll_out',
		'alternation',
		'redirect',
		'redirect_bad',
		'home_row',
		'distance',
		'unsupported',
		'distinct_chars',
		'coverage_bonus',
		'simplicity'
	];
	assert.deepEqual(shown, {
		columns: defaults,
		name: '',
		family: '',
		origin: '',
		language: '',
		complete: 'all',
		min: null,
		max: null,
		query: '',
		relative: false,
		fold: false,
		pins: []
	});
}

/** Values the page cannot read give way to their defaults. */
async function savedRefused() {
	const p = await mount({ saved: unreadable() });
	await resave(p);
	const now = p.saved();
	assert.equal(now.keyboard, 'iso');
	assert.equal(now.custom, null);
	assert.equal(now.textMode, 'typed');
	assert.deepEqual(now.plus, []);
	assert.equal(now.plusTyping, false);
	assert.deepEqual(now.plusSections, []);
	assert.deepEqual(now.imported, []);
	refusedTable(now.table);
	assert.equal(now.heat, 'presses');
	assert.equal(now.heatLevel, 'base');
	assert.equal(now.heatDiff, false);
	assert.equal(now.matrixBy, 'count');
	assert.equal(now.tab, 'overview');
	assert.deepEqual(shownView(p), ['overview']);
	assert.deepEqual(now.heats, { metric: 'presses', count: 6, shared: true, level: 'base' });
	assert.deepEqual(now.pick, { origin: '', language: '' });
	assert.deepEqual(now.pareto, { x: 'lsb', y: 'mark', frontOnly: false });
	assert.equal(now.blend, null);
	assert.equal(now.traceText, null);
	assert.deepEqual(now.userMetrics, [{ id: 'a', name: 'A', window: 'bigram', query: 'q' }]);
	assert.deepEqual(now.presets, []);
}

async function main() {
	await savedKept();
	await refusedStorage();
	await savedRefused();
	console.log('[OK] the Comparer’s saved conveniences');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
