// tools/test/analyzer-formats/analysis_panel.gaps.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Edge Tests
 * DESCRIPTION:
 * What the panel promises when a run is overtaken, fails or repeats, and the
 * settings and names its figures are read with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio, wired, opened } = require('./analysis_panel.page.cjs');

const NGRAMS_TEXT = 'frfrfrfrfr ededededed';

/** An analysis repeated on a published ranking keeps that ranking. */
async function publishedTwice() {
	const ui = opened();
	const { page, show, panel, $ } = ui;
	const size = page.E.libraryLayouts().length;
	const ids = [...page.module().PANEL_METRICS];
	page.context.LAYOUT_ANALYSIS_PUBLISHED_RANKING = {
		publishedFor: async () =>
			Array.from({ length: size }, () => ({
				incomplete: false,
				score: { total: 1e9 },
				metrics: Object.fromEntries(ids.map((id) => [id, 1]))
			}))
	};
	const doc = page.documentOf();
	await show(doc);
	const first = $('.la-panel-score').textContent;
	// Another key colour draws again from the same ranking.
	await ui.choose('heat', 'presses');
	assert.equal(page.logs.error.length, 0, String(page.logs.error));
	assert.equal($('.la-panel-score').textContent, first);
	assert.ok(panel.node.querySelector('.la-panel-score').className === 'la-panel-score');
}

/** A document that cannot be read empties the typing line of the last one. */
async function errorEmptiesTyping() {
	const text =
		'as sad dad see deed seas ease sassed, dead eel sees a lass; adds. were crew wcw scrawl cedar ' +
		'decree rare race crawl rewards';
	const ui = opened({ texts: { alpha: text } });
	const { page, show, panel } = ui;
	const doc = page.documentOf();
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
	const caption = page.strings['layout_analysis.details.typing_caption'].split('{')[0];
	const line = () =>
		panel.node
			.querySelectorAll('.la-panel-column p.la-panel-note')
			.find((p) => p.textContent.startsWith(caption));
	const typing = line();
	assert.ok(typing, 'the typing line is shown');
	await show({ layout: { id: 'broken' } });
	assert.equal(typing.textContent, '');
}

/** A run overtaken while its corpus loads draws nothing. */
async function overtakenRun() {
	const page = studio();
	const files = page.context.LAYOUT_ANALYSIS_FILES;
	const waiting = [];
	page.context.LAYOUT_ANALYSIS_FILES = {
		...files,
		builtinTables: (corpus) =>
			new Promise((resolve) => waiting.push(() => resolve(files.builtinTables(corpus))))
	};
	const ui = wired(page, page.create());
	ui.panel.update(page.documentOf('qwerty'), 'a');
	while (waiting.length < 1) await page.step();
	ui.panel.update(page.documentOf('azerty'), 'b');
	while (waiting.length < 2) await page.step();
	for (const load of waiting) load();
	await page.settle();
	assert.equal(ui.told.results.length, 1);
	assert.equal(ui.told.heats.filter(Boolean).length, 1);
}

/** A panel whose reader chose a fingering of their own for one keyboard. */
function fingered(keyboard) {
	const ui = opened();
	const profile = { id: 'custom', name: '', fingers: { KeyT: 'ri' }, home: {} };
	ui.page
		.get('LAYOUT_ANALYSIS_FINGERING')
		.restore({ version: 2, profiles: { [keyboard]: profile } });
	return ui;
}

/** A fingering of the reader's own is said under the score's weights. */
async function customFingeringSaid() {
	const { page, show, panel } = fingered('iso');
	await show(page.documentOf());
	const said = `${page.strings['layout_analysis.panel.weights_note']} ${page.strings['layout_analysis.fingering.custom']}`;
	const notes = panel.node.querySelectorAll('p.la-panel-note').map((p) => p.textContent);
	assert.ok(notes.includes(said), notes.join(' | '));
}

/** New typing tables stop the ranking of the old ones at once. */
async function newTypingStopsRanking() {
	const page = studio();
	let clock = 0;
	page.context.performance = { now: () => (clock += 100) };
	let ranked = 0;
	const ranking = page.context.LAYOUT_ANALYSIS_RANKING;
	page.context.LAYOUT_ANALYSIS_RANKING = {
		...ranking,
		scoreOf: (...args) => {
			ranked++;
			return ranking.scoreOf(...args);
		}
	};
	const ui = wired(page, page.create());
	const send = () =>
		page.document.dispatchEvent({
			type: 'studio-ngrams',
			detail: page.E.ngramsFromText(NGRAMS_TEXT)
		});
	send();
	ui.panel.update(page.documentOf(), 'a');
	while (ranked === 0) assert.ok(await page.step());
	send();
	const before = ranked;
	// The waiting slices run before the pause of the new run ends.
	while (page.tasks.length) await page.step();
	assert.equal(ranked, before);
}

/** The tap-hold figures are asked with the reader's keyboard, weights and fingering. */
async function tapHoldSettings() {
	const { page, show, choose } = fingered('ansi');
	const asked = [];
	const real = page.E.tapHoldReport;
	page.E.tapHoldReport = (layout, prepared, options) => {
		asked.push(options);
		return real(layout, prepared, options);
	};
	await choose('keyboard', 'ansi');
	await show(page.documentOf());
	const settings = page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions('ansi');
	const options = asked.at(-1);
	assert.equal(options.keyboard, 'ansi');
	assert.deepEqual(options.weights, settings.weights);
	assert.ok(options.profile, 'the custom fingering');
	assert.deepEqual(options.profile, settings.profile);
}

/** A tap-hold key that types nothing is named by its code. */
async function tapHoldWithoutRow() {
	const ui = opened();
	const { page, show, panel } = ui;
	const real = page.E.tapHoldReport;
	page.E.tapHoldReport = (...args) => {
		const report = real(...args);
		for (const key of report.keys) key.code = 'CapsLock';
		return report;
	};
	const doc = page.documentOf();
	doc.tap_holds = [{ key: 'Space', hold_layer: 'shift', tap: { text: ' ' }, threshold_ms: 180 }];
	await show(doc);
	assert.equal(panel.node.querySelector('#la-panel-tap-holds th[scope="row"]'), null);
	const row = panel.node.querySelector('#la-panel-tap-holds tbody').children[0];
	assert.equal(row.children[0].textContent, 'CapsLock (CapsLock)');
}

/** Each other analyser names its direction apart and scores with its own fingering. */
async function analyserRows() {
	const page = studio();
	const scores = page.context.LAYOUT_ANALYSER_SCORES;
	const asked = [];
	page.context.LAYOUT_ANALYSER_SCORES = {
		...scores,
		score: (...args) => {
			asked.push(args);
			return scores.score(...args);
		}
	};
	const { show, choose, panel } = wired(page, page.create());
	await choose('keyboard', 'ansi');
	await show(page.documentOf());
	const official = asked.map((args) => args.at(-1)).filter((o) => o.fingering === 'official');
	assert.ok(official.length > 0);
	for (const options of official) assert.equal(options.keyboard, 'ansi');
	assert.equal(official.length * 2, asked.length);
	const small = panel.node.querySelector('th[role="rowheader"] small');
	const parts = small.parentNode.childNodes;
	assert.equal(parts[parts.indexOf(small) - 1].textContent, ' ');
}

/** The global score's tooltip names the three largest paid parts, largest first. */
async function costliestParts() {
	const ui = opened();
	const { page, show } = ui;
	const E = page.E;
	const ids = [...E.KEY_COST_METRICS];
	const zero = () => Object.fromEntries(ids.map((id) => [id, 0]));
	const cost = (given) => ({ ...zero(), ...given });
	const keys = {
		KeyA: {
			presses: 1,
			cost: cost({ [ids[0]]: 1, [ids[1]]: 2, [ids[2]]: 3, [ids[3]]: 4 }),
			worst: {}
		},
		KeyQ: { presses: 1, cost: cost({ [ids[1]]: 5 }), worst: {} }
	};
	const real = E.analyse;
	E.analyse = (layout, tables, options) => {
		const result = real(layout, tables, options);
		if (options.keyGroups) result.keys = keys;
		return result;
	};
	E.defaultWeights = () => Object.fromEntries(ids.map((id) => [id, 1]));
	const scored = page.context.LAYOUT_ANALYSIS_SCORE_SETTINGS;
	page.context.LAYOUT_ANALYSIS_SCORE_SETTINGS = {
		...scored,
		analysisOptions: (keyboard) => ({ ...scored.analysisOptions(keyboard), weights: {} })
	};
	E.keyScoreCost = () => ({ KeyA: 10, KeyQ: 5 });
	await show(page.documentOf());
	const { titles } = ui.told.heats.at(-1);
	const named = (id) => page.strings[`layout_analysis.metric.${id}`];
	const order = [ids[3], ids[2], ids[1]].map((id) => titles.KeyA.indexOf(named(id)));
	assert.ok(
		order.every((at) => at >= 0),
		titles.KeyA
	);
	assert.deepEqual(
		order,
		[...order].sort((a, b) => a - b),
		titles.KeyA
	);
	assert.ok(!titles.KeyA.includes(named(ids[0])), 'only three');
	assert.ok(!titles.KeyQ.includes(named(ids[0])), 'a part that costs nothing is not named');
}

/** A key is named by the first character it types, an empty one aside. */
async function namedByFirstCharacter() {
	const ui = opened();
	const { page, show } = ui;
	const E = page.E;
	const make = E.layoutFromRows;
	E.layoutFromRows = (value) => {
		const layout = make(value);
		const row = layout.rows.KeyA && [...layout.rows.KeyA];
		if (row) layout.rows = { ...layout.rows, KeyA: ['', 'Ω', ...row.slice(2)] };
		return layout;
	};
	const real = E.analyse;
	E.analyse = (layout, tables, options) => {
		const result = real(layout, tables, options);
		if (options.keyGroups)
			for (const key of Object.values(result.keys)) key.worst = { sfb: [[['KeyA'], 1]] };
		return result;
	};
	await ui.choose('heat', 'sfb');
	await show(page.documentOf());
	const { titles } = ui.told.heats.at(-1);
	assert.ok(titles.KeyQ.includes('q Ω'), titles.KeyQ);
}

/** The reader's own typing is listed without a tooltip of its own. */
async function typingEntryUntitled() {
	const ui = opened();
	const { page, panel } = ui;
	page.document.dispatchEvent({
		type: 'studio-ngrams',
		detail: page.E.ngramsFromText(NGRAMS_TEXT)
	});
	await page.settle();
	const option = panel.node
		.querySelectorAll('#la-panel-corpus option')
		.find((o) => o.value === 'my_typing');
	assert.equal(option.getAttribute('title'), null);
}

module.exports = async () => {
	await publishedTwice();
	await errorEmptiesTyping();
	await overtakenRun();
	await customFingeringSaid();
	await newTypingStopsRanking();
	await tapHoldSettings();
	await tapHoldWithoutRow();
	await analyserRows();
	await costliestParts();
	await namedByFirstCharacter();
	await typingEntryUntitled();
};
