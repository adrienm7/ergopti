// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-tools-score.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Score Chip
 * DESCRIPTION:
 * The score shown by the board: what it says for a result of the analysis, how
 * a change is marked and named, the board's heat colors, a fingering change as
 * a step of the history, and the toolbar height the chip is placed under.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { layer } = require('../lib/mutation-layout-editor-tools.cjs');

// The page mounted again with the analysis panel's listeners kept at hand.
const CAPTURE = `
	window.__panel = {};
	const create = LAYOUT_ANALYSIS_PANEL.create;
	LAYOUT_ANALYSIS_PANEL.create = (options) => {
		const panel = create(options);
		window.__panel.onSwap = options.onSwap;
		for (const name of ['onResult', 'onHeat']) {
			const listen = panel[name].bind(panel);
			panel[name] = (listener) => { window.__panel[name] = listener; listen(listener); };
		}
		panel.reveal = () => { window.__panel.revealed = true; };
		return panel;
	};
	const onEdit = LAYOUT_ANALYSIS_FINGERING.onEdit;
	LAYOUT_ANALYSIS_FINGERING.onEdit = (listener) => {
		window.__panel.onEdit = listener;
		return onEdit(listener);
	};
	LAYOUT_ANALYSIS_FINGERING.restore = (value) => { window.__panel.restored = value; };
	const root = document.getElementById('layout-editor');
	root.replaceChildren();
	window.__editor = LayoutEditorPage.mount(root, { initial: window.__initial });
`;

const SOURCE = [
	'format = "ergopti-layout"\nversion = 1\n',
	'[layout]\nid = "bench"\nname = "Bench"\n[physical]\nbase = "iso"\n',
	layer('base', [], 'KeyA = { text = "a" }, KeyS = { text = "s" }')
].join('');

async function mounted() {
	const page = await boot();
	page.window.__initial = SOURCE;
	page.run(CAPTURE);
	await page.settle();
	return page;
}

function result(page, value) {
	page.window.__value = value;
	page.run('__panel.onResult(__value && JSON.parse(JSON.stringify(__value)))');
}

const chip = (page) => ({
	score: page.text('.le-score-value'),
	rank: page.text('.le-score-rank'),
	change: page.text('.le-score-change'),
	kind: page.get('.le-score-change').getAttribute('class'),
	spoken: page.text('#le-score-live'),
	name: page.get('#le-score-open').getAttribute('aria-label')
});
const OPEN = 'Show the layout analysis';

test('without a result the chip says how to get one', async () => {
	const page = await mounted();
	result(page, null);
	const none = 'Open the analysis to see the score';
	assert.deepEqual(chip(page), {
		score: '—',
		rank: none,
		change: '',
		kind: 'le-score-change',
		spoken: none,
		name: `Score — · ${none}. ${OPEN}`
	});
	assert.equal(page.text('.le-score-label'), 'Score');
	assert.equal(page.get('#le-score-open').title, OPEN);
	assert.equal(page.get('#le-score-open').getAttribute('aria-controls'), 'la-live-panel');
});

test('a result shows its score to one decimal and its rank', async () => {
	const page = await mounted();
	result(page, { score: 27.44, rank: 3, count: 40, change: null });
	const rank = page.t('layout_editor.score_chip.rank', { rank: 3, count: 40 });
	const spoken = page.t('layout_analysis.panel.score', { score: '27.4', rank: 3, count: 40 });
	assert.deepEqual(chip(page), {
		score: '27.4',
		rank,
		change: '',
		kind: 'le-score-change',
		spoken,
		name: `Score 27.4 · ${rank}. ${OPEN}`
	});
});

for (const [change, verdict, mark, signed] of [
	[1.25, 'better', '▲', '+1.3'],
	[-2, 'worse', '▼', '−2.0'],
	[0, 'same', '=', null]
]) {
	test(`a change of ${change} is marked ${verdict} by a sign and in words`, async () => {
		const page = await mounted();
		result(page, { score: 30, rank: 1, count: 2, change });
		const said = chip(page);
		assert.equal(said.kind, `le-score-change le-score-${verdict}`);
		const words = page.t(`layout_analysis.details.verdict_${verdict}`);
		const text =
			signed === null
				? page.t('layout_editor.score_chip.unchanged')
				: page.t('layout_editor.score_chip.change', { change: signed });
		const shown = signed === null ? text : `${text} · ${words}`;
		assert.equal(said.change, `${mark}${shown}`);
		assert.equal(page.get('.le-score-mark').getAttribute('aria-hidden'), 'true');
		assert.ok(
			said.spoken.endsWith(`. ${signed === null ? text : `${text} (${words})`}`),
			said.spoken
		);
		assert.ok(said.name.endsWith(` · ${shown}. ${OPEN}`), said.name);
	});
}

test('a change too small to count is said unchanged, one at the threshold is not', async () => {
	const page = await mounted();
	const epsilon = page.run('LAYOUT_ANALYSIS_PANEL.DELTA_EPSILON');
	result(page, { score: 30, rank: 1, count: 2, change: epsilon / 2 });
	assert.equal(chip(page).kind, 'le-score-change le-score-same');
	result(page, { score: 30, rank: 1, count: 2, change: epsilon });
	assert.equal(chip(page).kind, 'le-score-change le-score-better');
});

test('the change is named after the edit that made the analyzed document', async () => {
	const page = await mounted();
	page.click('[data-tool="details"]');
	page.type('#le-name', 'Renamed');
	// A rename carries no short name: the change is not named.
	result(page, { score: 30, rank: 1, count: 2, change: 1 });
	assert.ok(
		chip(page).change.includes(page.t('layout_editor.score_chip.change', { change: '+1.0' }))
	);
});

test('a swap of two keys is named in the change, moved or not', async () => {
	const page = await mounted();
	const typed = (code) => page.run(`__editor.current().layers[0].keys.${code}.text`);
	const edit = `${typed('KeyA')} ↔ ${typed('KeyS')}`;
	page.run("__panel.onSwap(['KeyA', 'KeyS'])");
	result(page, { score: 30, rank: 1, count: 2, change: 1 });
	const better = page.t('layout_analysis.details.verdict_better');
	const moved = page.t('layout_editor.score_chip.change_named', { change: '+1.0', edit });
	assert.equal(chip(page).change, `▲${moved} · ${better}`);
	result(page, { score: 30, rank: 1, count: 2, change: 0 });
	const same = page.t('layout_editor.score_chip.unchanged_named', { edit });
	assert.equal(chip(page).change, `=${same}`);
});

test('a swap made for one system is named by the keys of that system', async () => {
	const page = await mounted();
	await page.selectKey('KeyA');
	page.choose('#le-scope', 'macos');
	page.type('#le-text', 'é');
	page.click('#le-apply');
	page.run("__panel.onSwap(['KeyA', 'KeyS'])");
	result(page, { score: 30, rank: 1, count: 2, change: 0 });
	const edit = `é ↔ ${page.run('__editor.current().layers[0].keys.KeyS.text')}`;
	assert.equal(
		chip(page).change,
		`=${page.t('layout_editor.score_chip.unchanged_named', { edit })}`
	);
});

test('the chip asks the panel to show itself', async () => {
	const page = await mounted();
	page.click('#le-score-open');
	assert.equal(page.run('__panel.revealed'), true);
});

test('heat colors the board keys and says their cost in their name', async () => {
	const page = await mounted();
	const button = () => page.get('#le-board [data-code="KeyA"] .keyviz-button');
	const plain = button().getAttribute('aria-label');
	page.run("__panel.onHeat({ max: 2, values: { KeyA: 2 }, titles: { KeyA: 'costs most' } })");
	assert.equal(button().getAttribute('aria-label'), `${plain}. costs most`);
	page.run('__panel.onHeat(null)');
	assert.equal(button().getAttribute('aria-label'), plain);
});

test('a fingering change is a step of the history that Undo and Redo play back', async () => {
	const page = await mounted();
	const source = () => page.run('LayoutSourceIO.serialize(__editor.current())');
	const before = source();
	page.run("__panel.onEdit({ before: 'old', after: 'new' })");
	assert.equal(page.get('#le-undo').disabled, false);
	assert.match(page.get('#le-undo').title, /fingering/i);
	page.click('#le-undo');
	assert.equal(page.run('__panel.restored'), 'old');
	assert.equal(source(), before);
	page.click('#le-redo');
	assert.equal(page.run('__panel.restored'), 'new');
});

test('a fingering change made while the editor is hidden is not its step', async () => {
	const page = await mounted();
	page.get('#layout-editor').hidden = true;
	page.run("__panel.onEdit({ before: 'old', after: 'new' })");
	page.get('#layout-editor').hidden = false;
	assert.equal(page.get('#le-undo').disabled, true);
});

test('the toolbar height the chip hangs under follows renders and width changes', async () => {
	const page = await boot();
	let height = 57;
	Object.defineProperty(page.window.Element.prototype, 'offsetHeight', {
		configurable: true,
		get: () => height
	});
	const used = () => page.get('#layout-editor').style.getPropertyValue('--le-toolbar-height');
	page.editor.render();
	assert.equal(used(), '0px', 'a render never waits for a layout');
	await page.advance(20);
	assert.equal(used(), '57px');
	const observer = page.env.observers.find(
		(entry) => entry.kind === 'resize' && entry.targets.has(page.get('#layout-editor'))
	);
	const resized = async (width) => {
		observer.callback([{ contentRect: { width } }]);
		await page.advance(20);
	};
	height = 60;
	await resized(800.2);
	assert.equal(used(), '60px');
	// The same width, to the pixel, places nothing again.
	height = 70;
	await resized(799.8);
	assert.equal(used(), '60px');
	await resized(640);
	assert.equal(used(), '70px');
});
