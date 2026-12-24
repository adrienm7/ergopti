// tools/test/test-transfer-progress.cjs

/**
 * ==============================================================================
 * MODULE: Shared Transfer Progress Test
 * DESCRIPTION:
 * Runs the shared transfer meter (_shared/ui/transfer_progress.js) and the
 * download window's updateTransfer() against a recording DOM.
 *
 * ROOT CAUSE ENCODED:
 * The download window only drew what each host had already worded: Linux sent
 * update(p, null, null, null, null), so its app update and model pull showed a
 * bare percentage, and the installs (Ergopti's remap engine, Ergopti's Python, the
 * Linux Ollama runtime) had no live counter at all. Every host now sends raw
 * byte counts and this one page module words them.
 *
 * FEATURES & RATIONALE:
 * 1. Size, speed and time left come from the bytes and the clock alone, in the
 *    page's language (« Mo » in French, « MB » in English).
 * 2. A late frame never lowers the bytes shown; a frame without a total keeps
 *    the announced one.
 * 3. A download kind fills the size, speed and time-left lines; an install
 *    kind fills its bar and its detail line.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const UI = path.resolve(__dirname, '../../apps/ergoptia/src/_shared/ui');
const EN = fillCatalogue(
	JSON.parse(fs.readFileSync(path.resolve(UI, '../core/i18n/data/locales/en.json'), 'utf8'))
);

/** A page context with the meter loaded and the given <html lang>. */
function pageContext(lang) {
	const elements = new Map();
	const classes = new Set();
	// The page's global object is its window, as in a webview.
	const sandbox = {
		console,
		Intl,
		Date,
		_i18n_strings: EN,
		webkit: { messageHandlers: { dl_bridge: { postMessage() {} } } },
		document: {
			readyState: 'complete',
			documentElement: { lang },
			body: {
				classList: {
					add: (...names) => names.forEach((name) => classes.add(name)),
					remove: (...names) => names.forEach((name) => classes.delete(name)),
					contains: (name) => classes.has(name)
				}
			},
			getElementById(id) {
				if (!elements.has(id))
					elements.set(id, { style: {}, classList: { add() {}, remove() {} } });
				return elements.get(id);
			}
		}
	};
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	require('./support/theme-tokens.cjs').installThemeTokens(context);
	vm.runInContext(fs.readFileSync(path.join(UI, 'transfer_progress.js'), 'utf8'), context);
	return { context, elements };
}

// ==========================================
// ==========================================
// ======= 1/ The Meter =====================
// ==========================================
// ==========================================

{
	const { context } = pageContext('en');
	const meter = vm.runInContext('TransferProgress.create()', context);
	let frame = meter.sample(0, 46000000, 0);
	assert.equal(frame.percent, 0);
	assert.equal(frame.size, '0 kB / 46 MB');
	assert.equal(frame.speed, null, 'no speed before a second of samples');
	frame = meter.sample(6000000, 46000000, 2000);
	assert.equal(frame.percent, 13);
	assert.equal(frame.size, '6 MB / 46 MB');
	assert.equal(frame.speed, '3 MB/s', 'speed is the bytes over the elapsed time');
	assert.equal(frame.eta, '13s', 'time left is the remaining bytes over the speed');
	frame = meter.sample(100, null, 3000);
	assert.equal(frame.size, '6 MB / 46 MB', 'a late frame keeps the bytes and the total shown');
	frame = meter.sample(46000000, undefined, 20000);
	assert.equal(frame.percent, 100);
	assert.equal(frame.eta, null, 'a complete transfer has no time left');
	assert.throws(() => meter.sample(NaN, 1, 1), /count/, 'an invalid count fails fast');
	assert.equal(vm.runInContext('TransferProgress.formatBytes(1500000000)', context), '1.5 GB');
}
{
	const { context } = pageContext('fr');
	const meter = vm.runInContext('TransferProgress.create()', context);
	const frame = meter.sample(12000000, 46000000, 0);
	assert.match(frame.size, /^12\sMo \/ 46\sMo$/, `French units (got ${frame.size})`);
}

// ==========================================
// ==========================================
// ======= 2/ The Download Window ===========
// ==========================================
// ==========================================

/** The download window page with its real script, on the given kind. */
function downloadWindow(kind) {
	const page = pageContext('en');
	vm.runInContext(fs.readFileSync(path.join(UI, 'host_bridge.js'), 'utf8'), page.context);
	vm.runInContext(
		fs.readFileSync(path.join(UI, 'download_window/script.js'), 'utf8'),
		page.context
	);
	vm.runInContext(`setKind('${kind}', null, null, 1)`, page.context);
	return page;
}

{
	const { context, elements } = downloadWindow('app_update');
	vm.runInContext('updateTransfer(23000000, 46000000)', context);
	assert.equal(elements.get('pct').textContent, '50 %');
	assert.match(
		elements.get('stats-details').innerHTML,
		/<b>23 MB \/ 46 MB<\/b>/,
		'a download kind shows the size line'
	);
	vm.runInContext('updateTransfer(2, 4, 3, 10)', context);
	assert.equal(
		elements.get('file-count').textContent,
		EN['download_window.file_count'].replace('%s', '3/10'),
		'a multi-file download shows its files'
	);
}
for (const kind of ['remap_runtime_install', 'python_install', 'ollama_install']) {
	const { context, elements } = downloadWindow(kind);
	vm.runInContext('updateTransfer(15000000, 30000000)', context);
	assert.equal(
		elements.get('bootstrap-bar-fill').value,
		50,
		`${kind}: the install bar follows the bytes`
	);
	assert.equal(
		elements.get('detail-line').textContent,
		EN['download_window.size_label'] + '15 MB / 30 MB',
		`${kind}: the detail line shows the size`
	);
	const titleKey = vm.runInContext(`KIND_TITLE_KEYS[${JSON.stringify(kind)}]`, context);
	assert.ok(EN[titleKey], `${kind}: the kind has its title`);
}

console.log('[OK] Shared transfer progress words raw byte counts the same way on every page.');
