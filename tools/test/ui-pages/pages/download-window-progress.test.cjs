// tools/test/ui-pages/pages/download-window-progress.test.cjs

/**
 * ==============================================================================
 * MODULE: Download Window Progress Behaviour
 * DESCRIPTION:
 * Runs the real window script with the real transfer meter: the figures, the
 * percentage limits, the install lines and the two logs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-download-window-page.cjs');

const STRINGS = {
	'download_window.file_count': 'Files %s',
	'download_window.size_label': 'Size: ',
	'download_window.speed_label': 'Speed: ',
	'download_window.eta_label': 'Left:'
};
/** The em space, em dash, em space between two figures. */
const GAP = '\u2003\u2014\u2003';

let passed = 0;
/** Runs one case on a fresh page. */
function test(name, run) {
	try {
		run(loadPage({ strings: { ...STRINGS } }));
	} catch (error) {
		console.error('FAILED: ' + name);
		throw error;
	}
	passed++;
}

const shown = (page, id) => page.byId(id).style.display;
const text = (page, id) => page.byId(id).textContent;

test('the percentage is capped between 0 and 99', (page) => {
	for (const [raw, value] of [
		[50, 50],
		['42.9', 42],
		[-5, 0],
		[99, 99],
		[100, 99],
		[150, 99],
		['abc', 0]
	]) {
		page.context.update(raw);
		assert.equal(page.byId('bar-fill').value, value, String(raw));
		assert.equal(text(page, 'pct'), value + ' %');
	}
});

test('every figure is shown with its label', (page) => {
	page.context.update(1, '1 MB', '2 MB/s', '3s', '4/5');
	assert.equal(text(page, 'file-count'), 'Files 4/5');
	assert.equal(shown(page, 'file-count'), 'block');
	assert.equal(
		page.byId('stats-details').innerHTML,
		'Size: <b>1 MB</b>' + GAP + 'Speed: <b>2 MB/s</b>'
	);
	assert.equal(shown(page, 'stats-details'), 'block');
	assert.equal(shown(page, 'stats-fallback'), 'none');
	assert.equal(text(page, 'eta'), '3s');
	assert.equal(shown(page, 'eta-container'), 'block');
});

test('one figure stands alone', (page) => {
	page.context.update(1, '1 MB', '', '', '');
	assert.equal(page.byId('stats-details').innerHTML, 'Size: <b>1 MB</b>');
	page.context.update(1, '', '2 MB/s', '', '');
	assert.equal(page.byId('stats-details').innerHTML, 'Speed: <b>2 MB/s</b>');
	assert.equal(shown(page, 'stats-details'), 'block');
	assert.equal(shown(page, 'stats-fallback'), 'none');
});

test('absent figures are hidden without looking their labels up', (page) => {
	page.context.update(1, '1 MB', '2 MB/s', '3s', '4/5');
	page.context._i18n_strings = {};
	page.context.update(2);
	assert.equal(shown(page, 'file-count'), 'none');
	assert.equal(shown(page, 'stats-details'), 'none');
	assert.equal(shown(page, 'stats-fallback'), 'block');
	assert.equal(shown(page, 'eta-container'), 'none');
	assert.deepEqual(page.errors, []);
});

test('a figure without a label is hidden and reported', (page) => {
	page.context._i18n_strings = {};
	page.context.update(1, '1 MB', '2 MB/s', '', '4/5');
	assert.equal(shown(page, 'file-count'), 'none');
	assert.equal(shown(page, 'stats-details'), 'none');
	assert.deepEqual(page.errors, [
		'Missing i18n key: download_window.file_count',
		'Missing i18n key: download_window.size_label',
		'Missing i18n key: download_window.speed_label'
	]);
});

test('a finished window ignores progress and transfers', (page) => {
	page.context.done(true, 'ok');
	page.context.update(5, '1 MB', '', '3s');
	page.context.updateTransfer(5000, 10000);
	assert.equal(text(page, 'pct'), '100 %');
	assert.equal(page.byId('bar-fill').value, 100);
	assert.equal(shown(page, 'stats-details'), 'none');
	page.context.document.body.classList.add('mode-bootstrap');
	page.byId('detail-line').textContent = 'kept';
	page.context.updateTransfer(5000, 10000);
	assert.equal(text(page, 'detail-line'), 'kept');
});

test('a download shows percent, size, speed and time left from byte counts', (page) => {
	page.context.updateTransfer(1000000, 4000000);
	assert.equal(text(page, 'pct'), '25 %');
	assert.equal(page.byId('stats-details').innerHTML, 'Size: <b>1 MB / 4 MB</b>');
	assert.equal(shown(page, 'eta-container'), 'none');
	page.clock.now += 1000;
	page.context.updateTransfer(2000000, 4000000, 1, 4);
	assert.equal(text(page, 'pct'), '50 %');
	assert.equal(
		page.byId('stats-details').innerHTML,
		'Size: <b>2 MB / 4 MB</b>' + GAP + 'Speed: <b>1 MB/s</b>'
	);
	assert.equal(text(page, 'eta'), '2s');
	assert.equal(text(page, 'file-count'), 'Files 1/4');
});

test('without a total the file counts give the percentage', (page) => {
	page.context.updateTransfer(1000, null, 1, 3);
	assert.equal(text(page, 'pct'), '33 %');
	assert.equal(text(page, 'file-count'), 'Files 1/3');
	page.context.updateTransfer(1000, null, 3, 2);
	assert.equal(text(page, 'file-count'), 'Files 2/2');
	assert.equal(text(page, 'pct'), '99 %');
});

test('incomplete file counts are ignored', (page) => {
	for (const [done, total] of [
		[undefined, undefined],
		[1.5, 3],
		[1, 3.5],
		[1, undefined],
		[undefined, 3],
		[0, 0],
		[1, -1]
	]) {
		page.context.updateTransfer(1000, null, done, total);
		assert.equal(shown(page, 'file-count'), 'none', `${done}/${total}`);
		assert.equal(text(page, 'pct'), '0 %');
	}
});

test('a new operation and a reset start a fresh meter', (page) => {
	for (const restart of [
		() => page.context.setKind('mlx_model', 't', ''),
		() => page.context.resetUI()
	]) {
		page.context.updateTransfer(3000000, 4000000);
		restart();
		page.clock.now += 2000;
		page.context.updateTransfer(1000000, 4000000);
		assert.equal(page.byId('stats-details').innerHTML, 'Size: <b>1 MB / 4 MB</b>');
	}
});

test('an install fills its bar and its detail line', (page) => {
	page.context.setKind('python_install', 't', '');
	page.context.updateTransfer(1000000, 4000000);
	assert.equal(page.byId('bootstrap-bar-fill').value, 25);
	assert.equal(text(page, 'detail-line'), 'Size: 1 MB / 4 MB');
	page.clock.now += 1000;
	page.context.updateTransfer(2000000, 4000000);
	assert.equal(page.byId('bootstrap-bar-fill').value, 50);
	assert.equal(text(page, 'detail-line'), 'Size: 2 MB / 4 MB — Speed: 1 MB/s — Left: 2s');
	assert.equal(text(page, 'pct'), '', 'the download figures stay untouched');
});

test('an install with no percentage empties its bar', (page) => {
	page.context.setKind('python_install', 't', '');
	page.byId('bootstrap-bar-fill').value = 9;
	page.context.updateTransfer(1000, null);
	assert.equal(page.byId('bootstrap-bar-fill').value, 0);
	assert.equal(text(page, 'detail-line'), 'Size: 1 kB');
});

test('an install hides unlabelled figures', (page) => {
	page.context.setKind('python_install', 't', '');
	page.context.updateTransfer(1000000, 4000000);
	page.context._i18n_strings = {};
	page.clock.now += 1000;
	page.context.updateTransfer(2000000, 4000000);
	assert.equal(text(page, 'detail-line'), '');
});

test('the log keeps clean lines and drops transfer bars', (page) => {
	const area = page.byId('log-area');
	page.context.addLog('\x1b[1;32mfirst\x1b[0m\x1b[12K');
	for (const empty of ['', null, undefined]) page.context.addLog(empty);
	for (const noise of [
		'50%|#### | 3.1it/s',
		'%|it/s',
		'| 12 / 34 [',
		'|12/34[',
		'x |   12   /   34   [00:01'
	]) {
		page.context.addLog(noise);
	}
	const kept = ['it/s alone', '50%| done', '| 1 / 2 ', '| a / 2 [', '1 / 2 [', 42];
	kept.forEach((line) => page.context.addLog(line));
	assert.equal(area.textContent, ['first', ...kept].join('\n'));
	assert.equal(area.scrollTop, 640);
});

test('the log holds the last 200 lines', (page) => {
	for (let i = 0; i < 200; i++) page.context.addLog('line ' + i);
	let lines = text(page, 'log-area').split('\n');
	assert.equal(lines.length, 200);
	assert.equal(lines[0], 'line 0');
	page.context.addLog('line 200');
	lines = text(page, 'log-area').split('\n');
	assert.equal(lines.length, 200);
	assert.equal(lines[0], 'line 1');
	assert.equal(lines[199], 'line 200');
});

test('the step log replaces the area with one row per step', (page) => {
	const area = page.byId('log-area');
	area.style.display = 'none';
	page.context.addLog('old');
	page.context.setStepLog([
		['done', 'one'],
		['running', '<b>two</b>']
	]);
	page.context.setStepLog([
		['done', 'one'],
		['running', '<b>two</b>'],
		['error', 'three']
	]);
	assert.equal(area.textContent, '');
	assert.deepEqual(
		area.childNodes.map((row) => [row.tagName, row.className, row.textContent, row.attributes]),
		[
			['SPAN', 'step-line step-done', 'one', {}],
			['SPAN', 'step-line step-running', '<b>two</b>', { 'aria-current': 'step' }],
			['SPAN', 'step-line step-error', 'three', {}]
		]
	);
	assert.equal(area.style.display, 'block');
	assert.equal(area.scrollTop, 640);
});

console.log(`Download window progress: ${passed} cases passed.`);
assert.equal(passed, 16);
