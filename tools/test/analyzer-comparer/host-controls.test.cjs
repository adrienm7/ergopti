// tools/test/analyzer-comparer/host-controls.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Controls
 * DESCRIPTION:
 * Drives every control of the Comparer as a reader does (lists, fields, boxes,
 * buttons) and reads what the page then shows, saves, copies or downloads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open, words, strings, read, corpusOf, SAMPLE, dom } = require('./host-helpers.cjs');

const S = strings('en');
const tr = (key, values) => words(S, key, values);
const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';

const rejections = [];
process.on('unhandledRejection', (error) => rejections.push(error));

const values = (select) => select.options.map((option) => option.value);
const labels = (select) => select.options.map((option) => option.textContent);
const names = (page) => page.all('.la-layout-name').map((node) => node.textContent);
const ticked = (page) =>
	page
		.all('.la-layout-item')
		.filter((item) => item.querySelector('.la-layout input').checked)
		.map((item) => item.querySelector('.la-layout-name').textContent)
		.sort();
const rowNames = (page) =>
	page
		.all('#la-table tbody tr')
		.map((row) => row.querySelector('.la-name-col'))
		.filter(Boolean)
		.map((cell) => cell.textContent);
const input = async (page, id, value) => {
	page.$(id).value = value;
	await page.fire(id, 'input');
};
const tick = async (page, id, on) => {
	page.$(id).checked = on;
	await page.fire(id, 'change');
};
/** Counts the comparisons and keeps the last one. */
function watch(page) {
	const seen = { count: 0 };
	page.api.onResults((results, tables, context) => {
		seen.count++;
		Object.assign(seen, { results, tables, context });
	});
	return seen;
}

/** A « My typing » of two texts, the final one shorter. */
function typingCorpus() {
	const keys = corpusOf('my_typing', SAMPLE.repeat(3));
	keys.tables.final = corpusOf('final', SAMPLE).tables;
	keys.title = 'Typed';
	return keys;
}

async function corpusAndTextMode() {
	const page = await open({
		host: { corpora: [corpusOf('sample'), corpusOf('second', SAMPLE), typingCorpus()] }
	});
	const seen = watch(page);
	const chars = () => seen.tables.totalChars;
	const whole = chars();

	await page.choose('la-corpus', 'second');
	assert.equal(page.saved().corpus, 'second');
	assert.ok(chars() < whole, 'the second corpus is compared');
	assert.equal(page.$('la-custom').hidden, true);
	assert.equal(page.$('la-text-mode-field').hidden, true);
	assert.equal(page.all('.la-plus').length, 0);

	// « My typing » brings its mode control; its boxes « + » come with the mixed mode.
	await page.choose('la-corpus', 'my_typing');
	assert.equal(page.$('la-text-mode-field').hidden, false);
	const keysTyped = chars();
	await page.choose('la-text-mode', 'mixed');
	assert.equal(page.saved().textMode, 'mixed');
	assert.equal(page.all('.la-plus').length, 5);
	assert.ok(chars() < keysTyped, 'the mixed mode types the final text');

	// Leaving « My typing » drops the boxes, coming back lists them again.
	await page.choose('la-corpus', 'sample');
	assert.equal(page.all('.la-plus').length, 0);
	await page.choose('la-corpus', 'my_typing');
	assert.equal(page.all('.la-plus').length, 5);

	await page.choose('la-text-mode', 'typed');
	assert.equal(page.saved().textMode, 'typed');
	assert.equal(page.all('.la-plus').length, 0);
	assert.equal(chars(), keysTyped);

	// The pasted text shows its field, and compares nothing while it is empty.
	await page.choose('la-corpus', 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(page.text('la-corpus-info'), tr('layout_analysis.corpus.local'));
	assert.equal(page.text('la-status'), tr('layout_analysis.status.empty'));
}

async function keyboardAndFormat() {
	const page = await open({
		saved: { selectionChosen: false, keyboard: 'iso' },
		before: (p) => p.localStorage.setItem(FORMAT_KEY, '75')
	});
	const DATA = read('LAYOUT_ANALYSIS_DATA');
	const E = read('LAYOUT_ANALYSIS');
	const keyboards = Object.keys(DATA.model.keyboards);
	assert.deepEqual(values(page.$('la-keyboard')), keyboards);
	assert.deepEqual(
		labels(page.$('la-keyboard')),
		keyboards.map((id) => tr(`layout_analysis.keyboard.${id}`))
	);
	assert.equal(page.$('la-keyboard').value, 'iso');
	const formats = E.keyboardFormats().map((entry) => entry.id);
	assert.deepEqual(values(page.$('la-format')), formats);
	assert.deepEqual(
		labels(page.$('la-format')),
		formats.map((id) => tr(`layout_analysis.format.${id}`))
	);
	assert.equal(page.$('la-format').value, '75');

	// An untouched selection follows the board: Ergopti's twin of the other one.
	assert.deepEqual(ticked(page), ['Ergo-L', 'Ergopti', 'QWERTY (US)', 'bépo']);
	const seen = watch(page);
	const drawn = page.$('la-fingering').innerHTML;
	await page.choose('la-keyboard', 'ansi');
	assert.equal(page.saved().keyboard, 'ansi');
	assert.equal(seen.context.keyboard, 'ansi');
	assert.deepEqual(ticked(page), ['Ergo-L', 'Ergopti ANSI', 'QWERTY (US)', 'bépo']);
	assert.notEqual(page.$('la-fingering').innerHTML, drawn, 'the fingering follows the board');

	const before = seen.count;
	await page.choose('la-format', '60');
	assert.equal(page.localStorage.getItem(FORMAT_KEY), '60');
	assert.equal(seen.count, before + 1);

	// A selection the visitor made stays theirs on another board.
	await page.press('la-clear');
	page.all('.la-layout input')[0].click();
	await page.settle();
	const chosen = ticked(page);
	await page.choose('la-keyboard', 'iso');
	assert.deepEqual(ticked(page), chosen);
}

/** Timers the test fires itself, to read a debounce. */
function fakeTimers() {
	const real = [global.setTimeout, global.clearTimeout];
	const timers = new Map();
	let next = 1;
	global.setTimeout = (run, delay) => {
		timers.set(next, { run, delay });
		return next++;
	};
	global.clearTimeout = (id) => timers.delete(id);
	return {
		timers,
		restore: () => ([global.setTimeout, global.clearTimeout] = real)
	};
}

async function pastedTextAndFiles() {
	const page = await open({ saved: { corpus: 'custom' } });
	const FILES = read('LAYOUT_ANALYSIS_FILES');

	// Only the text left after the reader stops typing is read.
	const clock = fakeTimers();
	try {
		await input(page, 'la-text', 'first words');
		await input(page, 'la-text', 'other words here');
		assert.equal(clock.timers.size, 1, 'the earlier read is cancelled');
		const [timer] = clock.timers.values();
		assert.equal(timer.delay, FILES.TEXT_DEBOUNCE_MS);
		assert.equal(page.saved().custom, undefined);
		timer.run();
	} finally {
		clock.restore();
	}
	await page.settle();
	const E = read('LAYOUT_ANALYSIS');
	assert.equal(page.saved().custom.hash, E.hashText('other words here'));

	assert.equal(page.$('la-file').accept, FILES.FILE_EXTENSIONS.map((e) => `.${e}`).join(','));
	const file = (name, text) => ({ name, text: () => Promise.resolve(text) });
	const pick = async (files) => {
		page.$('la-file').files = files;
		await page.fire('la-file', 'change');
	};

	await page.choose('la-corpus', 'sample');
	await pick([file('mine.txt', 'the text of a file')]);
	assert.equal(page.text('la-file-name'), 'mine.txt');
	assert.equal(page.$('la-file-error').hidden, true);
	assert.equal(page.$('la-text').value, 'the text of a file');
	assert.equal(page.$('la-corpus').value, 'custom');
	assert.equal(page.$('la-custom').hidden, false);
	assert.equal(page.saved().corpus, 'custom');
	assert.equal(page.saved().custom.hash, E.hashText('the text of a file'));

	// A second file on the pasted text replaces its text.
	await pick([file('again.md', 'another text')]);
	assert.equal(page.saved().custom.hash, E.hashText('another text'));

	// Each refusal in words.
	const real = FILES.readText;
	const refusals = [
		['pdf_encrypted', 'layout_analysis.corpus.pdf_encrypted'],
		['pdf_no_text', 'layout_analysis.corpus.pdf_no_text'],
		['other', 'layout_analysis.corpus.file_unreadable']
	];
	try {
		for (const [code, key] of refusals) {
			FILES.readText = () => Promise.reject(Object.assign(new Error(code), { code }));
			await pick([file('a.pdf', '')]);
			assert.equal(page.$('la-file-error').hidden, false, code);
			assert.equal(page.text('la-file-error'), tr(key), code);
		}
	} finally {
		FILES.readText = real;
	}
	await pick([file('a.zzz', '')]);
	assert.equal(page.text('la-file-error'), tr('layout_analysis.corpus.file_unsupported'));
	assert.equal(page.saved().custom.hash, E.hashText('another text'));

	// A cancelled choice: no name, no error, the text kept.
	for (const none of [[], undefined]) {
		page.$('la-file-name').textContent = 'stale';
		page.$('la-file-error').hidden = false;
		await pick(none);
		assert.equal(page.text('la-file-name'), '');
		assert.equal(page.$('la-file-error').hidden, true);
	}
	assert.equal(page.$('la-text').value, 'another text');

	// The layouts' import takes the files the readers open.
	assert.equal(
		page.$('la-import').accept,
		read('window.LAYOUT_FORMATS.EXTENSIONS')
			.map((e) => `.${e}`)
			.join(',')
	);
}

async function layoutList() {
	const page = await open({ saved: { selected: ['ergol'] } });
	const seen = watch(page);
	const all = names(page);
	await input(page, 'la-filter', 'ergopti');
	assert.deepEqual(names(page), ['Ergopti', 'Ergopti ANSI']);

	// « Select » and « Deselect all shown » follow the search.
	await page.press('la-all');
	assert.deepEqual(page.saved().selected.sort(), ['ergol', 'ergopti', 'ergopti_ansi']);
	assert.deepEqual(ticked(page), ['Ergopti', 'Ergopti ANSI']);
	assert.equal(seen.results.length, 3);
	await input(page, 'la-filter', 'ergo-l');
	await page.press('la-none');
	assert.deepEqual(page.saved().selected.sort(), ['ergopti', 'ergopti_ansi']);
	assert.equal(seen.results.length, 2);
	assert.deepEqual(ticked(page), []);

	// « Every » and « Clear » take the whole list, whatever the search shows.
	await page.press('la-every');
	assert.equal(page.saved().selected.length, 5);
	assert.equal(seen.results.length, 5);
	assert.deepEqual(ticked(page), ['Ergo-L']);
	await page.press('la-clear');
	assert.deepEqual(page.saved().selected, []);
	assert.equal(page.text('la-status'), tr('layout_analysis.status.empty'));
	assert.deepEqual(ticked(page), []);
	await input(page, 'la-filter', '');
	assert.deepEqual(names(page), all);

	await page.choose('la-pick-origin', 'reference');
	assert.deepEqual(page.saved().pick, { origin: 'reference', language: '' });
	assert.deepEqual(names(page), ['QWERTY (US)']);
	await page.choose('la-pick-origin', '');
	await page.choose('la-pick-language', 'fr');
	assert.deepEqual(page.saved().pick, { origin: '', language: 'fr' });
	assert.deepEqual(
		names(page),
		all.filter((name) => name !== 'QWERTY (US)')
	);

	// A first choice by any of these buttons makes the selection the visitor's.
	for (const id of ['la-every', 'la-clear', 'la-all', 'la-none']) {
		const fresh = await open({ saved: { selectionChosen: false } });
		await fresh.press(id);
		assert.equal(fresh.saved().selectionChosen, true, id);
	}
}

async function tableControls() {
	const page = await open({ saved: { selected: ['bepo', 'ergol', 'ergopti', 'qwerty'] } });
	await page.openView('table');
	const seen = watch(page);
	const count = () => page.text('la-table-count');
	const shown = (n) => tr('layout_analysis.table.count', { shown: n, total: 4 });
	assert.equal(count(), shown(4));

	await input(page, 'la-row-name', 'ergo');
	assert.equal(page.saved().table.name, 'ergo');
	assert.equal(count(), shown(2));
	assert.deepEqual(rowNames(page).length, 2);
	await input(page, 'la-row-name', '');

	const mark = (id) => seen.results.find((r) => r.layout.id === id).score.mark;
	const middle = (mark('qwerty') + Math.max(mark('ergopti'), mark('ergol'))) / 2;
	const above = seen.results.filter((r) => r.score.mark >= middle).length;
	await input(page, 'la-row-min', String(middle));
	assert.equal(page.saved().table.min, middle);
	assert.equal(count(), shown(above));
	await input(page, 'la-row-min', '');
	assert.equal(page.saved().table.min, null);
	assert.equal(count(), shown(4));
	await input(page, 'la-row-max', String(middle));
	assert.equal(page.saved().table.max, middle);
	assert.equal(count(), shown(4 - above));
	// An unreadable bound filters nothing; 0 is a bound.
	await input(page, 'la-row-max', 'abc');
	assert.equal(page.saved().table.max, null);
	assert.equal(count(), shown(4));
	await input(page, 'la-row-max', '0');
	assert.equal(page.saved().table.max, 0);
	assert.equal(count(), shown(0));
	await input(page, 'la-row-max', '');

	await input(page, 'la-row-query', 'nonsense <');
	assert.equal(page.saved().table.query, 'nonsense <');
	assert.notEqual(page.text('la-row-query-status'), '');
	await input(page, 'la-row-query', 'sfb >= 0');
	assert.equal(page.text('la-row-query-status'), '');

	for (const [id, key] of [
		['la-row-family', 'family'],
		['la-row-origin', 'origin'],
		['la-row-language', 'language'],
		['la-row-complete', 'complete']
	]) {
		const select = page.$(id);
		const before = select.value;
		const other = values(select).find((value) => value !== before && value !== 'yes');
		await page.choose(select, other);
		assert.equal(page.saved().table[key], other, id);
		await page.choose(select, before);
		assert.equal(page.saved().table[key], before, id);
	}
	await page.choose('la-row-family', 'ergopti');
	assert.equal(count(), shown(1));

	const absolute = page.$('la-table').textContent;
	await tick(page, 'la-table-relative', true);
	assert.equal(page.saved().table.relative, true);
	assert.notEqual(page.$('la-table').textContent, absolute, 'the table shows differences');
	await tick(page, 'la-table-relative', false);
	assert.equal(page.$('la-table').textContent, absolute);
	await tick(page, 'la-table-fold', true);
	assert.equal(page.saved().table.fold, true);
	page.all('#la-table button[data-pin]')[0].click();
	const pins = page.saved().table.pins;
	assert.equal(pins.length, 1);

	await page.press('la-table-csv');
	assert.equal(page.blobs.length, 1);
	const csv = await page.blobs[0].text();
	assert.ok(csv.includes('Ergopti'), 'the CSV holds the rows');

	// « Reset » clears the filters and keeps the view: folding and pins.
	await input(page, 'la-row-name', 'x');
	await page.press('la-table-reset');
	const table = page.saved().table;
	assert.equal(table.name, '');
	assert.equal(table.family, '');
	assert.equal(table.fold, true);
	assert.deepEqual(table.pins, pins);
	assert.equal(page.$('la-row-name').value, '');
	assert.equal(page.$('la-row-family').value, '');
	assert.equal(count(), shown(4));
}

async function viewsAndChoices() {
	const page = await open();
	const seen = watch(page);
	const view = (id) => page.$(`view_${id}`).innerHTML;
	const redrawn = async (id, act, label) => {
		const before = view(id);
		await act();
		assert.notEqual(view(id), before, `${label} redraws the view`);
	};
	const [first, second, third] = seen.results.map((r) => r.layout.id);

	await page.openView('details');
	await page.choose('la-frame-main', second);
	assert.equal(page.$('la-frame-main').value, second);
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-comp', third);
	assert.equal(page.$('la-frame-comp').value, third);
	// Choosing the compared layout as the principal drops the comparison.
	await redrawn('details', () => page.choose('la-frame-main', third), 'the principal');
	assert.equal(page.$('la-frame-main').value, third);
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-main', '');
	await page.press('la-tab-load');
	await page.press('la-tab-details');
	assert.equal(page.$('la-frame-main').value, third, 'an empty choice changes nothing');
	await page.choose('la-frame-main', first);
	await redrawn('details', () => page.choose('la-frame-comp', second), 'the comparison');
	await redrawn('details', () => page.choose('la-frame-comp', ''), 'no comparison');
	assert.equal(page.$('la-frame-comp').value, '');
	await page.choose('la-frame-comp', second);

	await redrawn('details', () => page.choose('la-heat-metric', 'score'), 'the heat metric');
	assert.equal(page.saved().heat, 'score');
	await redrawn('details', () => tick(page, 'la-heat-diff', true), 'the difference');
	assert.equal(page.saved().heatDiff, true);
	await tick(page, 'la-heat-diff', false);
	assert.equal(page.saved().heatDiff, false);
	const level = values(page.$('la-heat-level')).find((value) => value !== 'base');
	await redrawn('details', () => page.choose('la-heat-level', level), 'the level');
	assert.equal(page.saved().heatLevel, level);

	await page.openView('chains');
	const event = values(page.$('la-worst-event'))[1];
	await redrawn('chains', () => page.choose('la-worst-event', event), 'the event');
	await redrawn('chains', () => page.choose('la-matrix-by', 'points'), 'the matrix colour');
	assert.equal(page.saved().matrixBy, 'points');

	await page.openView('pareto');
	await redrawn('pareto', () => page.choose('la-pareto-x', 'redirect'), 'the x value');
	assert.equal(page.saved().pareto.x, 'redirect');
	await redrawn('pareto', () => page.choose('la-pareto-y', 'sfs'), 'the y value');
	assert.deepEqual(page.saved().pareto, { x: 'redirect', y: 'sfs', frontOnly: false });
	// The same value on both axes moves the other one to the first other value.
	await page.choose('la-pareto-x', 'sfs');
	assert.deepEqual(page.saved().pareto, { x: 'sfs', y: 'mark', frontOnly: false });
	await page.choose('la-pareto-x', 'mark');
	const y = page.saved().pareto.y;
	const E = read('LAYOUT_ANALYSIS');
	assert.equal(
		y,
		Object.keys(E.METRICS).find((id) => E.METRICS[id].better !== 'none')
	);
	await redrawn('pareto', () => tick(page, 'la-pareto-front', true), 'the frontier');
	assert.equal(page.saved().pareto.frontOnly, true);

	await page.openView('trace');
	await redrawn('trace', () => input(page, 'la-trace-text', 'qzxw'), 'the trace text');
	assert.equal(page.saved().traceText, 'qzxw');

	await page.openView('heatmaps');
	await redrawn('heatmaps', () => page.choose('la-heats-metric', 'score'), 'the metric');
	await redrawn('heatmaps', () => page.choose('la-heats-count', '2'), 'the board count');
	await redrawn('heatmaps', () => tick(page, 'la-heats-shared', false), 'the shared scale');
	assert.deepEqual(page.saved().heats, {
		metric: 'score',
		count: 2,
		shared: false,
		level: 'base'
	});
	const other = values(page.$('la-heats-level')).find((value) => value !== 'base');
	await redrawn('heatmaps', () => page.choose('la-heats-level', other), 'the boards’ level');
	assert.equal(page.saved().heats.level, other);

	await page.press('la-share');
	assert.equal(page.clipboard.length, 1);
	assert.ok(page.clipboard[0].includes('layouts='), page.clipboard[0]);
}

async function userMetricsAndMovement() {
	const E = read('LAYOUT_ANALYSIS');
	const metric = (id) => ({ id, name: id, window: 'bigram', query: 'same_finger' });
	const page = await open({ saved: { userMetrics: [metric('m2')] } });
	await page.openView('custom');
	const queries = () => page.all('.la-user-metric-query');
	const stored = () => page.saved().userMetrics;

	// A new metric takes the first free number and the cursor.
	await page.press('la-user-metrics-add');
	assert.deepEqual(stored()[1], { id: 'm3', name: '', window: E.WINDOW_KINDS[0], query: '' });
	assert.equal(queries().length, 2);
	assert.equal(page.document.activeElement, queries()[1]);
	while (stored().length < E.WINDOW_MAX_METRICS) await page.press('la-user-metrics-add');
	await page.press('la-user-metrics-add');
	assert.equal(stored().length, E.WINDOW_MAX_METRICS);
	assert.equal(new Set(stored().map((m) => m.id)).size, E.WINDOW_MAX_METRICS);

	// A measure that fails says so, and the error still reaches the page's report.
	const failing = async (name, button, status) => {
		const real = E[name];
		const failure = new Error(`no ${name}`);
		E[name] = () => {
			throw failure;
		};
		rejections.length = 0;
		try {
			await page.press(button);
		} finally {
			E[name] = real;
		}
		assert.equal(
			page.text(status),
			tr('layout_analysis.movement.rank_failed', { reason: tr('common.reason.unexpected') })
		);
		assert.deepEqual(rejections, [failure]);
	};
	const many = await open({ saved: { userMetrics: [metric('m1')] } });
	await many.press('la-user-metrics-all');
	// One layout per turn of the timers, which settle() does not wait for.
	while (many.$('la-user-metrics-all').disabled) await new Promise((done) => setTimeout(done, 1));
	assert.equal(
		many.text('la-user-metrics-status'),
		tr('layout_analysis.user_metrics.all_done', { count: 3 })
	);
	const min = E.PERCENTILE_MIN_REFERENCES;
	E.PERCENTILE_MIN_REFERENCES = 1;
	try {
		const again = await open({ saved: { userMetrics: [metric('m1')] } });
		Object.assign(page, again);
		await failing('windowMetrics', 'la-user-metrics-all', 'la-user-metrics-status');
		await failing('movementTable', 'la-movement-rank', 'la-movement-rank-status');
	} finally {
		E.PERCENTILE_MIN_REFERENCES = min;
	}
}

async function restores() {
	const E = read('LAYOUT_ANALYSIS');
	const page = await open();
	const seen = watch(page);
	const step = (key) =>
		tr('edit_history.undo_step', {
			step: tr('edit_history.step.restore', { name: tr(key) })
		});
	const undoButton = (restore) =>
		page.$(restore).closest('section').querySelector('.la-undo-button');

	const cases = [
		{
			restore: 'la-shortcuts-restore',
			title: 'layout_analysis.shortcuts.title',
			saved: () => page.saved().shortcuts.letters.a,
			field: () => page.$('la-shortcut-letters').querySelector('input'),
			status: 'la-shortcuts-status'
		},
		{
			restore: 'la-forms-restore',
			title: 'layout_analysis.forms.title',
			saved: () => page.saved().formWeights['40'],
			field: () => page.$('la-form-list').querySelector('input'),
			status: 'la-forms-status'
		},
		{
			restore: 'la-ideal-restore',
			title: 'layout_analysis.ideal.title',
			saved: () => page.saved().idealLoad.lp,
			field: () => page.$('la-ideal-list').querySelector('input')
		},
		{
			restore: 'la-restore',
			title: 'layout_analysis.weights.title',
			saved: () => Object.values(page.saved().weights)[0],
			field: () => page.$('la-weight-list').querySelector('input')
		}
	];
	for (const { restore, title, saved, field, status } of cases) {
		const standard = field().value;
		// At the defaults there is nothing to take back.
		await page.press(restore);
		assert.equal(undoButton(restore), null, restore);
		// The ideal load stays at 100 %: what one finger takes, the next one gives.
		const mine = String(Number(standard) + 0.5);
		field().value = mine;
		await page.fire(field(), 'input');
		if (restore === 'la-ideal-restore') {
			const next = page.$('la-ideal-list').querySelectorAll('input')[1];
			next.value = String(Number(next.value) - 0.5);
			await page.fire(next, 'input');
		}
		assert.equal(String(saved()), mine, restore);
		if (status) page.$(status).textContent = 'stale';
		let before = seen.count;
		await page.press(restore);
		assert.equal(field().value, standard, restore);
		assert.equal(String(saved()), standard, restore);
		assert.ok(seen.count > before, `${restore} compares again`);
		if (status) assert.equal(page.text(status), '', restore);
		assert.equal(page.$('la-undo').getAttribute('aria-label'), step(title), restore);

		before = seen.count;
		await page.press(undoButton(restore));
		assert.equal(field().value, mine, `${restore} undone`);
		assert.equal(String(saved()), mine, `${restore} undone`);
		assert.ok(seen.count > before, `${restore} undone compares again`);
		// Back to the defaults for the next section; an earlier offer is dropped.
		await page.press(restore);
		assert.ok(undoButton(restore), restore);
		await page.press(restore);
		assert.equal(undoButton(restore), null, `${restore} has nothing left to undo`);
	}
}

async function blends() {
	const page = await open();
	const weights = [0, 1, 2].map((i) => page.$(`la-blend-weight-${i}`));
	weights[0].value = '0';
	weights[1].value = '0';
	weights[2].value = '0';
	await page.press('la-blend-use');
	assert.equal(page.text('la-blend-status'), tr('layout_analysis.blend.empty'));

	weights[0].value = '1';
	const corpus = read('LAYOUT_ANALYSIS_DATA').corpora.find(
		(c) => c.id === page.$('la-blend-corpus-0').value
	);
	page.failScripts.add(corpus.script.split('/').pop());
	delete (window.LAYOUT_ANALYSIS_CORPORA || {})[corpus.id];
	rejections.length = 0;
	await page.press('la-blend-use');
	assert.equal(page.text('la-blend-status'), tr('layout_analysis.blend.failed'));
	assert.equal(rejections.length, 1, 'the failure still reaches the page’s report');
}

async function main() {
	// The first mount loads the page's scripts, which the corpora are built with.
	await open();
	await corpusAndTextMode();
	await keyboardAndFormat();
	await pastedTextAndFiles();
	await layoutList();
	await tableControls();
	await viewsAndChoices();
	await userMetricsAndMovement();
	await restores();
	await blends();
	console.log('comparer controls: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
