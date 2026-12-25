// tools/test/analyzer-formats/analysis_panel.details.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Details Test
 * DESCRIPTION:
 * What the panel says key by key and n-gram by n-gram: the key colours and
 * their tooltips, the worst n-grams with their keys and corpus words, the
 * characters typed otherwise than their cheapest way, the tap-hold keys and the
 * best swaps.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio, opened } = require('./analysis_panel.page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));

// =======================================
// ======= 1/ The key colours ============
// =======================================

/** Each key's value and tooltip, from per-key figures the engine is given. */
async function keyColours() {
	const ui = opened();
	const { keys, points, asked } = givenFigures(ui.page);
	await globalScoreColours(ui, points, asked);
	await otherColours(ui, keys);
}

/** Per-key figures the engine is made to give, the weights it is asked with kept. */
function givenFigures(page) {
	const E = page.E;
	const zero = () => Object.fromEntries(E.KEY_COST_METRICS.map((id) => [id, 0]));
	const keys = {
		// Four paid metrics: the three largest are named, largest first.
		KeyA: {
			presses: 12.5,
			cost: { ...zero(), sfb: 2, sfs: 4, lsb: 1, scissors: 3 },
			worst: {
				sfb: [
					[['KeyQ'], 1.5],
					[['KeyB', 'KeyC'], 0.25]
				]
			}
		},
		KeyQ: { presses: 1, cost: { ...zero(), sfb: 0.5 }, worst: { sfb: [] } },
		// A key with no character on the layout is named by its code.
		KeyB: { presses: 0, cost: zero(), worst: {} },
		KeyC: { presses: 3, cost: zero(), worst: {} }
	};
	const points = { KeyA: 7.25, KeyQ: 0.5, KeyB: 0, KeyC: 0 };
	const real = E.analyse;
	E.analyse = (layout, tables, options) => {
		const result = real(layout, tables, options);
		if (options.keyGroups) result.keys = keys;
		return result;
	};
	const asked = [];
	E.keyScoreCost = (result, weights, floors, grades) => {
		asked.push({ weights, floors, grades });
		return points;
	};
	return { keys, points, asked };
}

/** The global score: the points lost and the three costliest metrics of each key. */
async function globalScoreColours(ui, points, asked) {
	const { page, told, show } = ui;
	const settings = page.get('LAYOUT_ANALYSIS_FILES').SETTINGS_KEY;
	// The scissors weigh nothing here: not named among what a key pays.
	page.storage.setItem(
		settings,
		JSON.stringify({ weights: { sfb: 10, sfs: 1, lsb: 1, scissors: 0 } })
	);
	const doc = page.documentOf('qwerty');
	for (const layer of doc.layers) {
		delete layer.keys.KeyB;
		// A dead key is not a character: the key is named by the next level's.
		if (layer.id === 'base') layer.keys.KeyC = { dead_key: 'mark' };
	}
	doc.dead_keys = [{ id: 'mark', terminator: '^', rules: [{ input: 'a', text: 'â' }] }];
	await show(doc);
	const metric = (id) => page.strings[`layout_analysis.metric.${id}`];
	let heat = told.heats.at(-1);
	assert.equal(heat.metric, 'score');
	assert.deepEqual(heat.values, points);
	assert.equal(heat.max, 7.25);
	assert.deepEqual(plain(asked.at(-1).weights.sfb), 10, 'the saved weights cost the keys');
	assert.ok(asked.at(-1).floors && asked.at(-1).grades);
	const lost = (value) =>
		page.get('LAYOUT_ANALYSIS_INFO').t('layout_analysis.panel.heat.points', { points: value });
	assert.deepEqual(heat.titles, {
		KeyA: `${lost('7.25')} (${metric('sfb')} 20.00 · ${metric('sfs')} 4.00 · ${metric('lsb')} 1.00)`,
		KeyQ: `${lost('0.50')} (${metric('sfb')} 5.00)`,
		KeyB: lost('0.00'),
		KeyC: lost('0.00')
	});
}

/** The presses, then one metric with its worst pairs and trigrams. */
async function otherColours(ui, keys) {
	const { page, told, choose } = ui;
	const metric = (id) => page.strings[`layout_analysis.metric.${id}`];
	await choose('heat', 'presses');
	let heat = told.heats.at(-1);
	assert.equal(heat.metric, 'presses');
	assert.deepEqual(heat.values, { KeyA: 12.5, KeyQ: 1, KeyB: 0, KeyC: 3 });
	assert.equal(heat.max, 12.5);
	assert.equal(heat.titles.KeyA, 'Key presses: 12.50%');
	await choose('heat', 'sfb');
	heat = told.heats.at(-1);
	assert.equal(heat.metric, 'sfb');
	assert.deepEqual(heat.values, { KeyA: 2, KeyQ: 0.5, KeyB: 0, KeyC: 0 });
	assert.equal(heat.max, 2);
	// The worst pairs and trigrams, each key by the first character it types.
	assert.equal(heat.titles.KeyA, `${metric('sfb')}: 2.00% — worst: a q 1.50%, a KeyB C 0.25%`);
	assert.equal(heat.titles.KeyQ, `${metric('sfb')}: 0.50%`, 'no worst group: none named');
	// A metric no n-gram explains: its share alone.
	await choose('heat', 'home_row');
	heat = told.heats.at(-1);
	assert.equal(
		heat.titles.KeyA,
		`${metric('home_row')}: ${page.get('LAYOUT_ANALYSIS_INFO').measure(keys.KeyA.cost.home_row, 2, '%')}`
	);
	// Nothing on any key: the scale starts at zero.
	keys.KeyA.cost.lsb = -1;
	for (const key of Object.values(keys)) key.cost.lsb = -1;
	await choose('heat', 'lsb');
	assert.equal(told.heats.at(-1).max, 0);
}

// ==============================================
// ======= 2/ Worst n-grams and words ===========
// ==============================================

async function worstGroups() {
	const words = [];
	for (let n = 1; n <= 14; n++) words.push([`${'a'.repeat(n)}z`, 100 - n]);
	const ui = opened({ texts: { alpha: 'az za az azaz', beta: 'az za az azaz' } });
	const { page, told, show, choose, $ } = ui;
	page.context.LAYOUT_ANALYSIS_CORPORA.alpha.words = words;
	const rows = () => ui.panel.node.querySelectorAll('button.la-ngram');
	await show(page.documentOf('qwerty'));
	assert.equal(told.highlights.at(-1), null, 'a new analysis outlines nothing');
	const row = rows().find((button) => button.getAttribute('aria-label').startsWith('a z'));
	assert.ok(row, 'qwerty types « az » with one finger');
	row.fire('mouseenter');
	assert.deepEqual(told.highlights.at(-1), ['KeyA', 'KeyZ']);
	const before = told.highlights.length;
	await show(page.documentOf('colemak_dh'));
	assert.ok(told.highlights.length > before);
	assert.equal(told.highlights.at(-1), null);

	// The corpus words typing the pair, the twelve most frequent first.
	await show(page.documentOf('qwerty'));
	const item = rows().find((button) =>
		button.getAttribute('aria-label').startsWith('a z')
	).parentNode;
	const more = item.querySelector('button.la-ngram-words');
	assert.ok(more, 'a corpus with a word table has « Corpus words »');
	more.click();
	const found = item.querySelector('.la-ngram-found').textContent;
	assert.ok(
		found.includes(
			words
				.slice(0, 12)
				.map(([word]) => word)
				.join(', ')
		),
		found
	);
	assert.ok(!found.includes(words[12][0]), found);
	const total = words.reduce((sum, [, count]) => sum + count, 0);
	assert.ok(found.includes(page.get('LAYOUT_ANALYSIS_INFO').format(total, 0)), found);

	// A corpus of counts only has no words to show.
	await choose('corpus', 'beta');
	assert.ok(rows().length > 0);
	assert.equal($('button.la-ngram-words'), null);
}

// ===============================================
// ======= 3/ Characters typed several ways ======
// ===============================================

async function typingLine() {
	const ui = opened({
		texts: {
			alpha:
				'as sad dad see deed seas ease sassed, dead eel sees a lass; adds. were crew wcw scrawl cedar decree rare race crawl rewards'
		}
	});
	const { page, show, panel } = ui;
	const doc = page.documentOf('qwerty');
	Object.assign(doc.layers[0].keys, {
		KeyK: { text: 'e' },
		KeyL: { text: 's' },
		KeyJ: { text: 'a' },
		Semicolon: { text: 'd' },
		KeyU: { text: 'w' },
		KeyI: { text: 'r' },
		KeyO: { text: 'c' }
	});
	await show(doc);
	const layout = page.module().layoutFromEditorDoc(doc);
	const settings = page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions('iso');
	const result = page.E.analyse(
		layout,
		page.E.prepareNgrams(page.context.LAYOUT_ANALYSIS_CORPORA.alpha),
		{ keyboard: 'iso', format: page.E.defaultKeyboardFormat(), ...settings, keyGroups: true }
	);
	const rows = page.E.typingRows(result, layout);
	assert.ok(rows.length >= 4, `four characters with a choice: ${rows.length}`);
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const listed = rows
		.slice(0, 3)
		.map(
			(row) =>
				`${row.char} ${row.ways.map((way) => `${way.keys} ${INFO.measure(way.share, 0, '%')}`).join(', ')}`
		)
		.join(' · ');
	const caption = INFO.t('layout_analysis.details.typing_caption', {
		share: INFO.format(result.typing.changed, 2),
		count: result.typing.alternatives
	});
	const line = panel.node
		.querySelectorAll('.la-panel-column p.la-panel-note')
		.find((p) => p.textContent.startsWith(caption));
	assert.ok(line);
	assert.equal(line.textContent, `${caption} ${listed}`);
}

// ================================
// ======= 4/ Tap-hold keys =======
// ================================

async function tapHolds() {
	const ui = opened({ texts: { alpha: 'As A Sea SEE a sad AZ QW # {a} [b] €€ @@ \\ fa fz' } });
	const { page, show, $, panel } = ui;
	const doc = page.documentOf('azerty');
	const hold = (key, tap) => ({ key, hold_layer: 'shift', tap, threshold_ms: 180 });
	doc.tap_holds = [
		hold('Space', { text: ' ' }),
		{ key: 'KeyF', hold_modifier: 'alt_right', tap: { text: 'f' }, threshold_ms: 180 },
		hold('BracketLeft', { key: 'BracketLeft' })
	];
	// Figures and a second level no short corpus gives are set on the report.
	const given = givenReport(page);
	await show(doc);
	assert.equal(page.logs.error.length, 0, String(page.logs.error));
	tapHoldBlock(ui, doc, given());

	// Without tap-holds the block empties and hides.
	await show(page.documentOf('azerty'));
	assert.equal($('.la-panel-tap-box').hidden, true);
	assert.equal(panel.node.querySelector('#la-panel-tap-holds').children.length, 0);
}

/** Sets figures on the engine's tap-hold report; returns a reader of the last one. */
function givenReport(page) {
	const real = page.E.tapHoldReport;
	let report;
	page.E.tapHoldReport = (...args) => {
		report = real(...args);
		if (report.keys.length === 0) return report;
		Object.assign(report.keys[1], { held: 3, holdShare: 60, sameHandHold: 33.25 });
		report.keys[0].holds.push('altgr');
		report.holdShare = 4.125;
		return report;
	};
	return () => report;
}

/** The block's notes, headers and one row per tap-hold key. */
function tapHoldBlock(ui, doc, report) {
	const { page, $ } = ui;
	const box = $('.la-panel-tap-box');
	assert.equal(box.hidden, false);
	assert.equal(box.getAttribute('aria-labelledby'), 'la-panel-tap-holds-title');
	const t = page.get('LAYOUT_ANALYSIS_INFO').t;
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	const layout = page.module().layoutFromEditorDoc(doc);
	const notes = box.querySelectorAll('p.la-panel-note').map((p) => p.textContent);
	assert.deepEqual(notes, [
		t('layout_analysis.tap_hold.note'),
		t('layout_analysis.tap_hold.summary', { share: INFO.measure(report.holdShare, 2, '%') })
	]);
	const table = $('section.la-panel-table-wrap table.la-panel-metrics.la-panel-tap-holds');
	assert.equal(table.id, 'la-panel-tap-holds');
	assert.equal(table.getAttribute('aria-labelledby'), 'la-panel-tap-holds-title');
	const wrap = table.parentNode;
	assert.equal(wrap.getAttribute('aria-labelledby'), 'la-panel-tap-holds-title');
	assert.equal(wrap.tabIndex, 0, 'its own scroll is reachable from the keyboard');
	const [thead, tbody] = table.children;
	assert.equal(thead.localName, 'thead');
	assert.equal(tbody.localName, 'tbody');
	assert.deepEqual(
		thead.querySelectorAll('th').map((th) => [th.textContent, th.scope]),
		['key', 'level', 'taps', 'holds', 'hold_share', 'roll', 'same_hand'].map((id) => [
			page.strings[`layout_analysis.tap_hold.col_${id}`],
			'col'
		])
	);
	const named = {
		Space: `${page.strings['layout_analysis.incomplete.space']} (Space)`,
		KeyF: 'f (KeyF)',
		// A dead key types no character: its code.
		BracketLeft: 'BracketLeft (BracketLeft)'
	};
	const pct = (value) => INFO.measure(value, 1, '%');
	const rows = tbody.children;
	assert.equal(rows.length, 3);
	report.keys.forEach((key, at) => {
		const row = rows[at];
		assert.equal(row.dataset.code, key.code);
		assert.equal(row.children[0].localName, 'th');
		assert.equal(row.children[0].scope, 'row');
		assert.deepEqual(
			row.children.map((cell) => cell.textContent),
			[
				named[key.code],
				key.holds.map((id) => layout.modifiers[id].label).join(', '),
				INFO.format(key.taps, 0),
				INFO.format(key.held, 0),
				pct(key.holdShare),
				pct(key.rollAfterTap),
				pct(key.sameHandHold)
			],
			key.code
		);
	});
	assert.ok(
		rows.some((row) => row.children[1].textContent.includes(', ')),
		'two levels held'
	);
}

// ================================
// ======= 5/ Best swaps ==========
// ================================

async function bestSwaps() {
	const applied = [];
	const page = studio();
	let mounted;
	let stales = 0;
	const real = page.context.LAYOUT_ANALYSIS_SWAPS;
	// The real block, with its context kept and its staleness counted.
	page.context.LAYOUT_ANALYSIS_SWAPS = {
		...real,
		mount(box, options) {
			mounted = { box, options };
			const block = real.mount(box, options);
			return {
				...block,
				stale() {
					stales++;
					block.stale();
				}
			};
		}
	};
	const onSwap = (keys) => applied.push(keys);
	const panel = page.create({ onSwap });
	const show = async (doc) => {
		panel.update(doc, 'a');
		await page.settle();
	};
	const box = panel.node.querySelector('section.la-panel-swaps');
	assert.equal(mounted.box, box);
	assert.equal(box.querySelector('.la-swaps-title').textContent, 'Best swaps', 'labelled at once');
	assert.equal(box.previousElementSibling.className, 'la-panel-note', 'under the score column');
	assert.equal(mounted.options.onApply, onSwap);
	assert.equal(mounted.options.context(), null);
	await show(page.documentOf('qwerty'));
	const context = mounted.options.context();
	assert.equal(context.layout.name, 'Mine');
	assert.ok(context.tables);
	const settings = page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions('iso');
	assert.deepEqual(plain(context.analysis), {
		...plain(settings),
		keyboard: 'iso',
		format: page.E.defaultKeyboardFormat()
	});
	const first = stales;
	assert.ok(first >= 1, 'a new analysis drops the swaps found');
	// The same keys drawn again (another key colour): the swaps found stay.
	panel.node.querySelector('#la-panel-heat').value = 'presses';
	panel.node.querySelector('#la-panel-heat').fire('change');
	await page.settle();
	assert.equal(stales, first);
	await show(page.documentOf('azerty'));
	assert.equal(stales, first + 1, 'other keys');
	await show({ layout: { id: 'broken' } });
	assert.equal(stales, first + 2, 'nothing to swap');
	assert.equal(mounted.options.context(), null);
}

module.exports = async () => {
	await keyColours();
	await worstGroups();
	await typingLine();
	await tapHolds();
	await bestSwaps();
};
