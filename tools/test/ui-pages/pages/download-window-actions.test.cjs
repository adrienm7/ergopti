// tools/test/ui-pages/pages/download-window-actions.test.cjs

/**
 * ==============================================================================
 * MODULE: Download Window Operations Behaviour
 * DESCRIPTION:
 * Runs the real window script: ready signal, host operations, the bootstrap
 * lines, the bridge actions, the reset and the final state.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadPage } = require('../support/mutation-download-window-page.cjs');

const KINDS = {
	mlx_install: ['bootstrap', 'download_window.kind_mlx_install'],
	ollama_install: ['bootstrap', 'download_window.kind_ollama_install'],
	mlx_model: ['download', 'download_window.kind_mlx_model'],
	ollama_model: ['download', 'download_window.kind_ollama_model'],
	app_update: ['download', 'download_window.kind_app_update'],
	karabiner_install: ['bootstrap', 'download_window.kind_karabiner_install'],
	remap_runtime_install: ['bootstrap', 'karabiner.install_progress.window_title'],
	python_install: ['bootstrap', 'download_window.kind_python_install']
};

/** A catalogue answering every key with a text that names it. */
const STRINGS = Object.fromEntries(
	[
		...Object.values(KINDS).map(([, key]) => key),
		'download_window.title',
		'download_window.error_unknown',
		'download_window.cancelling',
		'download_window.btn_cancel',
		'download_window.done_success',
		'download_window.done_failed'
	].map((key) => [key, 'T:' + key])
);

let passed = 0;
/** Runs one case on a fresh page. */
function test(name, run, options) {
	try {
		const page = loadPage({ strings: { ...STRINGS }, ...options });
		run(page);
	} catch (error) {
		console.error('FAILED: ' + name);
		throw error;
	}
	passed++;
}

/** Forgets the ready signal. */
const drain = (page) => page.messages.splice(0);

test('a loaded page announces itself once', (page) => {
	assert.deepEqual(page.messages, ['ready']);
});

test(
	'a loading page announces itself after DOMContentLoaded',
	(page) => {
		assert.deepEqual(page.messages, []);
		page.emit('DOMContentLoaded');
		assert.deepEqual(page.messages, ['ready']);
	},
	{ readyState: 'loading' }
);

test('each kind sets its layout, accent and title and drops the former ones', (page) => {
	const stale = [
		'mode-download',
		'mode-bootstrap',
		...Object.keys(KINDS).map((kind) => 'kind-' + kind),
		'is-error'
	];
	for (const [kind, [mode, key]] of Object.entries(KINDS)) {
		page.document.body.classList.add('other', ...stale);
		page.context.setKind(kind, null, null);
		assert.deepEqual(page.bodyClasses(), ['kind-' + kind, 'mode-' + mode, 'other'].sort());
		assert.equal(page.byId('title').textContent, 'T:' + key);
		assert.equal(page.byId('subtitle').textContent, '');
	}
});

test('a caller title and subtitle win over the defaults', (page) => {
	page.context.setKind('mlx_model', 'Model X', 'sub');
	assert.equal(page.byId('title').textContent, 'Model X');
	assert.equal(page.byId('subtitle').textContent, 'sub');
});

test('without a catalogue the title is the kind itself', (page) => {
	page.context._i18n_strings = undefined;
	page.context.setKind('app_update', null, null);
	assert.equal(page.byId('title').textContent, 'app_update');
	page.context._i18n_strings = {};
	page.context.setKind('mlx_model', null, null);
	assert.equal(page.byId('title').textContent, 'mlx_model');
});

test('an unknown or empty kind changes nothing', (page) => {
	page.context.setKind('mlx_model', 'Kept', 'sub', 4);
	page.context.done(false, 'm');
	for (const kind of ['nope', '', null, undefined]) {
		page.context.setKind(kind, 'Other', 'other', 9);
		assert.deepEqual(page.bodyClasses(), ['kind-mlx_model', 'mode-download']);
		assert.equal(page.byId('title').textContent, 'Kept');
		assert.equal(page.byId('subtitle').textContent, 'sub');
		assert.equal(page.read('globalDoneState'), true);
		assert.equal(page.read('bridgeSession'), 4);
	}
});

test('an explicit session must be a positive safe integer', (page) => {
	for (const session of [0, -1, 1.5, '1', null, undefined, 2 ** 53]) {
		assert.throws(() => page.context.setKind('mlx_model', 't', '', session), {
			name: 'TypeError',
			message: 'Download bridge session must be a positive safe integer'
		});
	}
	drain(page);
	page.context.setKind('mlx_model', 't', '', 1);
	page.context.doTerm();
	assert.deepEqual(drain(page), [{ action: 'terminal', session: 1 }]);
	page.context.setKind('mlx_model', 't', '');
	page.context.doTerm();
	assert.deepEqual(drain(page), ['terminal']);
});

test('a new operation forgets the former end state and its failure actions', (page) => {
	let cleared = 0;
	page.context.done(false, 'x');
	page.context.clearNetworkFailure = () => cleared++;
	page.context.setKind('mlx_model', 't', '');
	assert.equal(cleared, 1);
	page.context.update(12);
	assert.equal(page.byId('pct').textContent, '12 %');
});

test(
	'the window works without the failure renderer and without its headings',
	(page) => {
		page.remove('title', 'subtitle', 'step-line', 'detail-line', 'bootstrap-bar-fill');
		page.context.setKind('mlx_model', 't', 's');
		page.context.setStep('x');
		page.context.setDetail('x');
		page.context.setProgress(1);
		page.context.setError('x');
		page.context.resetUI();
		page.context.done(false, 'm');
		assert.deepEqual(page.bodyClasses(), ['is-error', 'kind-mlx_model', 'mode-download']);
	},
	{ scripts: ['host_bridge.js', 'download_window/script.js'] }
);

test('a step clears the error state and writes its label', (page) => {
	const line = page.byId('step-line');
	page.document.body.classList.add('is-error', 'kept');
	page.context.setStep('Étape');
	assert.deepEqual(page.bodyClasses(), ['kept']);
	assert.equal(line.textContent, 'Étape');
	page.context.setStep(undefined);
	assert.equal(line.textContent, '');
});

test('an error marks the page and falls back to the unknown message', (page) => {
	page.context.setError('Raté');
	assert.deepEqual(page.bodyClasses(), ['is-error']);
	assert.equal(page.byId('step-line').textContent, 'Raté');
	page.context.setError('');
	assert.equal(page.byId('step-line').textContent, 'T:download_window.error_unknown');
});

test('the detail line shows output without ANSI sequences', (page) => {
	const line = page.byId('detail-line');
	for (const [raw, clean] of [
		['\x1b[1;32mok\x1b[0m done\x1b[2K\x1b[10a', 'ok done'],
		['[1m plain 12;', '[1m plain 12;'],
		[42, '42'],
		[null, ''],
		[undefined, '']
	]) {
		page.context.setDetail(raw);
		assert.equal(line.textContent, clean);
	}
});

test('the bootstrap bar is clamped to 0..100 and empty when unknown', (page) => {
	const fill = page.byId('bootstrap-bar-fill');
	for (const [pct, value] of [
		[50, 50],
		[-5, 0],
		[150, 100],
		[100, 100],
		['42', 42],
		['abc', 0],
		[null, 0],
		[undefined, 0]
	]) {
		fill.value = 7;
		page.context.setProgress(pct);
		assert.equal(fill.value, value, String(pct));
	}
});

test('Cancel disables its button, says so and tells the host', (page) => {
	drain(page);
	page.context.doCancel();
	const button = page.byId('btn-cancel');
	assert.equal(button.disabled, true);
	assert.equal(button.textContent, 'T:download_window.cancelling');
	assert.deepEqual(drain(page), ['cancel']);
	page.remove('btn-cancel');
	page.context.doCancel();
	assert.deepEqual(drain(page), ['cancel']);
});

test('Retry asks to resolve only a gated failure', (page) => {
	drain(page);
	page.context.doRetry();
	page.context.done(false, 'm', 'gated');
	page.context.doRetry();
	page.context.done(false, 'm', 'network');
	page.context.doRetry();
	page.context.done(false, 'm', 'gated');
	page.context.resetUI();
	page.context.doRetry();
	page.context.done(false, 'm');
	assert.equal(page.read('globalErrorKind'), null);
	assert.deepEqual(drain(page), ['retry', 'resolve', 'retry', 'retry']);
});

test('showing the log expands the window', (page) => {
	drain(page);
	page.byId('log-area').style.display = 'none';
	page.context.showLog();
	assert.equal(page.byId('log-area').style.display, 'block');
	assert.deepEqual(drain(page), ['expand']);
});

test('the model name is shown', (page) => {
	page.context.setModel('llama');
	assert.equal(page.byId('model').textContent, 'llama');
});

/** Every element the reset owns, left dirty. */
function dirty(page) {
	const byId = page.byId;
	byId('bar-fill').value = 80;
	byId('bar-fill').classList.add('error', 'bar-fill');
	byId('pct').textContent = '80 %';
	byId('pct').classList.add('error', 'pct');
	byId('done-msg').textContent = 'old';
	byId('done-msg').classList.add('ok', 'error', 'done-msg');
	for (const id of ['file-count', 'stats-details', 'eta-container', 'btn-retry']) {
		byId(id).style.display = 'block';
	}
	byId('file-count').textContent = '1/2';
	byId('stats-fallback').style.display = 'none';
	byId('btn-cancel').style.display = 'none';
	byId('btn-cancel').disabled = true;
	byId('btn-cancel').textContent = 'old';
}

test('reset brings the window back to its first state', (page) => {
	let cleared = 0;
	page.context.addLog('before');
	page.context.showLog();
	page.context.done(false, 'm');
	dirty(page);
	page.context.clearNetworkFailure = () => cleared++;
	page.context.resetUI();
	const byId = page.byId;
	assert.equal(cleared, 1);
	assert.equal(byId('bar-fill').value, 0);
	assert.equal(byId('bar-fill').classList.value, 'bar-fill');
	assert.equal(byId('pct').textContent, '0 %');
	assert.equal(byId('pct').classList.value, 'pct');
	assert.equal(byId('done-msg').textContent, '');
	assert.equal(byId('done-msg').classList.value, 'done-msg');
	for (const id of ['file-count', 'stats-details', 'eta-container', 'btn-retry', 'log-area']) {
		assert.equal(byId(id).style.display, 'none', id);
	}
	assert.equal(byId('file-count').textContent, '');
	assert.equal(byId('stats-fallback').style.display, 'block');
	assert.equal(byId('log-area').textContent, '');
	assert.equal(byId('btn-cancel').style.display, 'inline-block');
	assert.equal(byId('btn-cancel').disabled, false);
	assert.equal(byId('btn-cancel').textContent, 'T:download_window.btn_cancel');
	assert.deepEqual(page.errors, []);
	page.context.addLog('after');
	assert.equal(byId('log-area').textContent, 'after');
	page.context.update(5);
	assert.equal(byId('pct').textContent, '5 %');
});

test('reset hides a Cancel button that has no label', (page) => {
	delete page.context._i18n_strings['download_window.btn_cancel'];
	page.context.resetUI();
	const button = page.byId('btn-cancel');
	assert.equal(button.style.display, 'none');
	assert.equal(button.disabled, true);
	assert.deepEqual(page.errors, ['Missing i18n key: download_window.btn_cancel']);
});

test('reset and done work without the two buttons', (page) => {
	page.remove('btn-cancel', 'btn-retry');
	page.context.resetUI();
	page.context.done(false, 'm');
	assert.deepEqual(page.errors, []);
	assert.equal(page.byId('done-msg').textContent, 'm');
});

/** The elements done() empties to make room for the message. */
const HIDDEN = ['file-count', 'eta-container', 'stats-details', 'stats-fallback'];

test('success fills the bar and hides Cancel and the figures', (page) => {
	let cleared = 0;
	dirty(page);
	page.byId('btn-cancel').style.display = 'inline-block';
	page.byId('btn-retry').style.display = 'none';
	HIDDEN.forEach((id) => (page.byId(id).style.display = 'block'));
	page.context.clearNetworkFailure = () => cleared++;
	page.context.done(true, '');
	assert.equal(cleared, 1);
	assert.equal(page.byId('btn-cancel').style.display, 'none');
	assert.equal(page.byId('bar-fill').value, 100);
	assert.equal(page.byId('bar-fill').classList.value, 'bar-fill');
	assert.equal(page.byId('pct').textContent, '100 %');
	assert.equal(page.byId('done-msg').textContent, 'T:download_window.done_success');
	assert.equal(page.byId('done-msg').classList.contains('ok'), true);
	assert.equal(page.byId('done-msg').classList.contains('error'), false);
	HIDDEN.forEach((id) => assert.equal(page.byId(id).style.display, 'none', id));
	assert.equal(page.byId('btn-retry').style.display, 'none');
	assert.equal(page.read('globalDoneSucceeded'), true);
});

test('failure marks the bar and the percentage and offers Retry', (page) => {
	page.byId('done-msg').classList.add('ok');
	page.context.done(false);
	assert.equal(page.byId('btn-cancel').style.display, 'none');
	assert.equal(page.byId('bar-fill').value, 100);
	assert.equal(page.byId('bar-fill').classList.value, 'error');
	assert.equal(page.byId('pct').textContent, '❌');
	assert.equal(page.byId('pct').classList.value, 'error');
	assert.equal(page.byId('done-msg').textContent, 'T:download_window.done_failed');
	assert.equal(page.byId('done-msg').classList.value, 'error');
	assert.equal(page.byId('btn-retry').style.display, 'inline-block');
	assert.equal(page.read('globalDoneSucceeded'), false);
	page.context.done(true, 'Fini');
	assert.equal(page.byId('done-msg').textContent, 'Fini');
	assert.equal(page.byId('bar-fill').classList.value, '');
});

test('only a true boolean counts as a success for the failure renderer', (page) => {
	page.context.done(1, 'm');
	assert.equal(page.read('globalDoneSucceeded'), false);
});

console.log(`Download window operations: ${passed} cases passed.`);
assert.equal(passed, 23);
