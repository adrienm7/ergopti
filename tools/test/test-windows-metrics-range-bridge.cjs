// tools/test/test-windows-metrics-range-bridge.cjs

/**
 * ==============================================================================
 * MODULE: Windows Metrics Selected-Range Bridge Test
 * DESCRIPTION:
 * Static cross-layer regression gate for the WebView2 request/response contract
 * used when a typing-dashboard date or application filter changes.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const { PATH_READERS } = require('./lib/planted-paths.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');

const root = repoPaths.REPO_ROOT;
const read = (relative) => fs.readFileSync(path.join(root, relative), 'utf8');

const data = read(repoPaths.rel('lab.ui', 'metrics_typing/data.js'));
const html = read(repoPaths.rel('lab.ui', 'metrics_typing/index.html'));
const state = read(repoPaths.rel('lab.ui', 'metrics_typing/state.js'));
const host = read(repoPaths.expand('{ergoptia.windows}/metrics/engine/view/webview.ahk'));
const worker = read(repoPaths.expand('{ergoptia.windows}/metrics/engine/journal/prefetch.ahk'));
const macos = read(repoPaths.expand('{ergoptia.macos}/metrics/ui/metrics_typing/init.lua'));
const linux = read(repoPaths.expand('{ergoptia.linux}/metrics/ui/metrics_typing/bridge.lua'));

assert.match(
	data,
	/window\.chrome\?\.webview/,
	'Windows must detect the native WebView2 bridge before falling back to macOS polling'
);
assert.match(
	data,
	/postMessage\(JSON\.stringify\(\{ action: 'range', \.\.\.req \}\)\)/,
	'Windows must send the selected date/app range to the native host'
);
assert.match(
	data,
	/const req = \{\s*request_id,/,
	'every native range backend must receive the monotonic UI request owner'
);
assert.match(host, /case "range"/, 'Windows host must receive the selected-range action');
assert.match(
	host,
	/KLPF_RequestRange\(which, entry\["metrics_dir"\], query, Epoch,/,
	'Windows must dispatch range projection with the captured store of the requesting window'
);
assert.match(
	host,
	/KLWV_OnRangeBuildTerminal\.Bind\(which, Epoch, request_id\)/,
	'Windows range terminal must bind both the dashboard epoch and UI request owner'
);
assert.match(
	host,
	/KLWV_OnRangeBuildTerminal\(which, Epoch, request_id, status, stage := ""\)/,
	'Windows must consume the typed worker terminal in the bound-argument order'
);
assert.match(
	host,
	/WebView_RunScriptAsync\(entry\["webview"\], js,/,
	'Windows must let WebView read and decode the staged range payload off the keyboard thread'
);
assert.match(
	host,
	/envelope\["type"\] := "range_terminal"/,
	'Windows failure/cancel responses must use the namespaced typed terminal envelope'
);
assert.match(
	host,
	/envelope\["request_id"\] := request_id/,
	'Windows failure/cancel responses must echo the current request owner'
);
assert.match(
	host,
	/envelope\["status"\] := status/,
	'Windows failure/cancel responses must echo the current terminal status'
);
assert.match(
	worker,
	/KLPF_CompleteJob\(which, generation, status, stage\)/,
	'worker completion must route every status through the exact-once job owner'
);
assert.match(
	html,
	/payload\.type === 'range_terminal'/,
	'WebView2 frontend must recognise failure/cancel terminal envelopes'
);
assert.match(
	html,
	/window\.complete_range_request\(payload\.request_id, payload\.status\)/,
	'WebView2 terminal envelopes must release only their owning request'
);
// A top-level function of a classic script is a property of window: the page
// must keep loading that file as one, and the function must stay unwrapped.
assert.match(
	data,
	/^function complete_range_request\(/m,
	'the native WebView script must be able to reach the shared terminal function'
);
assert.match(
	html,
	/<script src="data\.js"><\/script>/,
	'the file of the shared terminal function must stay a classic script'
);
assert.match(
	macos,
	/window\.receive_range_data\(%s,%d\).*request_id/s,
	'macOS must echo the shared request owner through its existing evaluateJavaScript response'
);
assert.match(
	linux,
	/range_request_id = payload\.request_id/,
	'Linux must echo the shared request owner through its existing bridge envelope'
);

const timeoutMatch = state.match(/const RANGE_REQUEST_WATCHDOG_MS = ([\d_]+);/);
assert.ok(timeoutMatch, 'shared state must define one finite named range watchdog');
const watchdogMs = Number(timeoutMatch[1].replaceAll('_', ''));
assert.ok(
	Number.isFinite(watchdogMs) && watchdogMs > 0,
	'range watchdog must be finite and positive'
);
const APP_SELECTION_MODE = Object.freeze({
	UNINITIALIZED: 'uninitialized',
	ALL: 'all',
	NONE: 'none',
	SUBSET: 'subset'
});
assert.match(
	state,
	/app_selection_mode:\s*APP_SELECTION_MODE\.UNINITIALIZED/,
	'app selection must start explicitly uninitialized instead of overloading an empty Set'
);

const timers = new Map();
let nextTimerId = 1;
const posted = [];
let applyCount = 0;
const tableBody = { innerHTML: '<tr><td>last-good</td></tr>' };
const elements = {
	date_start: { value: '2026-08-01' },
	date_end: { value: '2026-08-08' },
	metrics_table_body: tableBody
};
const appState = {
	available_apps: ['editor.exe'],
	selected_apps: new Set(['editor.exe']),
	app_selection_mode: APP_SELECTION_MODE.ALL,
	loading_data: false,
	range_request_sequence: 0,
	active_range_request_id: 0,
	range_request_watchdog: null,
	range_request_show_loader: false,
	range_request_previous_table_html: null,
	historical_cache: { marker: 'old-historical' },
	today_live_data: { marker: 'old-today' }
};
const page = {
	_lua_request: null,
	chrome: {
		webview: {
			postMessage(message) {
				posted.push(JSON.parse(message));
			}
		}
	}
};
const context = {
	app_state: appState,
	window: page,
	document: { getElementById: (id) => elements[id] || null },
	apply_local_filters: () => {
		applyCount++;
	},
	setTimeout(callback, delay) {
		const id = nextTimerId++;
		timers.set(id, { callback, delay });
		return id;
	},
	clearTimeout(id) {
		timers.delete(id);
	},
	APP_SELECTION_MODE,
	// The page's i18n helper lives in state.js, which this bridge test does not load.
	_t: (key) => key,
	console
};
vm.createContext(context);
vm.runInContext(read(repoPaths.rel('lab.ui', 'metrics_manifest_keys.js')), context);
vm.runInContext(`const RANGE_REQUEST_WATCHDOG_MS = ${watchdogMs};\n` + data, context, {
	filename: 'metrics-range-latch.js'
});
context.apply_local_filters = () => {
	applyCount++;
};

function fireTimer(delay) {
	const match = [...timers.entries()].find(([, timer]) => timer.delay === delay);
	assert.ok(match, `expected active timer with delay ${delay}`);
	const [id, timer] = match;
	timers.delete(id);
	timer.callback();
}

context.request_range_data();
const firstId = appState.active_range_request_id;
assert.strictEqual(firstId, 1);
assert.strictEqual(appState.loading_data, true);
fireTimer(50);
assert.strictEqual(posted.length, 1);
assert.strictEqual(
	posted[0].request_id,
	firstId,
	'WebView2 request must carry its monotonic owner'
);
assert.deepStrictEqual(
	posted[0].apps,
	['editor.exe'],
	'all-app mode must serialize every available named application'
);
assert.strictEqual(context.complete_range_request(firstId, 'failed'), true);
assert.strictEqual(
	appState.loading_data,
	false,
	'a current failure terminal must release the latch'
);
assert.strictEqual(
	tableBody.innerHTML,
	'<tr><td>last-good</td></tr>',
	'a failed request must restore the last-good table instead of leaving its spinner'
);

context.request_range_data(false);
const secondId = appState.active_range_request_id;
assert.strictEqual(secondId, 2);
fireTimer(50);
assert.strictEqual(
	context.complete_range_request(firstId, 'failed'),
	false,
	'a duplicate/late terminal must not release a newer request'
);
assert.strictEqual(appState.loading_data, true);
assert.strictEqual(
	context.receive_range_data({ historical: { marker: 'stale' }, today: {} }, firstId),
	false,
	'a late payload must not overwrite the newer request'
);
assert.strictEqual(appState.historical_cache.marker, 'old-historical');
assert.strictEqual(
	context.receive_range_data(
		{ historical: { marker: 'current' }, today: { marker: 'current-today' } },
		secondId
	),
	true
);
assert.strictEqual(appState.loading_data, false);
assert.strictEqual(appState.historical_cache.marker, 'current');
assert.strictEqual(applyCount, 1);
assert.strictEqual(
	context.complete_range_request(secondId, 'ok'),
	false,
	'a duplicate success terminal must be idempotent'
);

context.request_range_data();
const timedOutId = appState.active_range_request_id;
fireTimer(50);
fireTimer(watchdogMs);
assert.strictEqual(
	appState.loading_data,
	false,
	'the finite watchdog must recover when the native host disappears'
);
assert.strictEqual(
	context.receive_range_data({ historical: { marker: 'too-late' }, today: {} }, timedOutId),
	false,
	'a payload arriving after watchdog recovery must be stale'
);
assert.strictEqual(
	appState.historical_cache.marker,
	'current',
	'watchdog recovery must preserve the last-good payload'
);

page.chrome.webview.postMessage = () => {
	throw new Error('bridge closed');
};
context.request_range_data();
const bridgeFailureId = appState.active_range_request_id;
fireTimer(50);
assert.ok(bridgeFailureId > timedOutId);
assert.strictEqual(
	appState.loading_data,
	false,
	'a synchronous WebView2 post failure must release its latch immediately'
);
assert.strictEqual(
	page._lua_request,
	null,
	'a failed Windows bridge must not fall through to the macOS-only polling slot'
);

appState.app_selection_mode = APP_SELECTION_MODE.NONE;
appState.selected_apps = new Set(['stale.exe']);
assert.deepStrictEqual(
	Array.from(context.get_app_selection_request_apps()),
	[],
	'explicit none must serialize as empty even if a stale Set entry survives'
);
appState.app_selection_mode = APP_SELECTION_MODE.ALL;
appState.selected_apps = new Set();
assert.deepStrictEqual(
	Array.from(context.get_app_selection_request_apps()),
	['editor.exe'],
	'all mode must not depend on a stale selected-app Set'
);
appState.app_selection_mode = APP_SELECTION_MODE.SUBSET;
appState.selected_apps.add('editor.exe');
assert.deepStrictEqual(
	Array.from(context.get_app_selection_request_apps()),
	['editor.exe'],
	'subset mode must serialize only its explicit selection'
);

const manifestState = {
	available_apps: ['editor.exe', 'terminal.exe'],
	selected_apps: new Set(),
	app_selection_mode: APP_SELECTION_MODE.NONE,
	did_apply_initial_reset: true,
	manifest_dates_sorted: []
};
const manifestPage = {
	metrics_manifest: {
		'2026-08-08': {
			'editor.exe': {},
			'terminal.exe': {},
			'new.exe': {},
			Unknown: {}
		}
	}
};
let manifestRefreshes = 0;
const manifestContext = {
	app_state: manifestState,
	window: manifestPage,
	document: {
		getElementById(id) {
			if (id === 'date_start' || id === 'date_end') return { value: '2026-08-08' };
			return null;
		}
	},
	APP_SELECTION_MODE,
	apply_default_date_range() {},
	reset_filters() {},
	update_app_btn_text() {},
	compute_manifest_metrics() {},
	request_range_data() {
		manifestRefreshes++;
	},
	ensure_live_refresh() {},
	console
};
vm.createContext(manifestContext);
vm.runInContext(read(repoPaths.rel('lab.ui', 'metrics_manifest_keys.js')), manifestContext);
vm.runInContext(data, manifestContext, { filename: 'metrics-app-selection-refresh.js' });
manifestContext.compute_manifest_metrics = () => {};
manifestContext.request_range_data = () => {
	manifestRefreshes++;
};
manifestContext.ensure_live_refresh = () => {};

manifestContext.process_manifest();
assert.strictEqual(manifestState.app_selection_mode, APP_SELECTION_MODE.NONE);
assert.strictEqual(
	manifestState.selected_apps.size,
	0,
	'an explicit empty selection must survive a manifest refresh'
);

manifestState.available_apps = ['editor.exe', 'terminal.exe'];
manifestState.selected_apps = new Set(['editor.exe', 'terminal.exe']);
manifestState.app_selection_mode = APP_SELECTION_MODE.ALL;
manifestContext.process_manifest();
assert.deepStrictEqual(
	[...manifestState.selected_apps].sort(),
	['editor.exe', 'new.exe', 'terminal.exe'],
	'all mode must absorb applications first seen by a refreshed manifest'
);

manifestState.available_apps = ['editor.exe', 'terminal.exe'];
manifestState.selected_apps = new Set(['editor.exe']);
manifestState.app_selection_mode = APP_SELECTION_MODE.SUBSET;
manifestContext.process_manifest();
assert.deepStrictEqual(
	[...manifestState.selected_apps],
	['editor.exe'],
	'a subset must neither collapse into all nor auto-select a newly seen app'
);
assert.strictEqual(
	manifestRefreshes,
	3,
	'each manifest refresh must request data for the preserved selection state'
);

require('./support/typing-prefetch-history-cases.cjs')(html);

// Exercise both real message handlers: native queues can cross a controller's navigation.
for (const pageName of ['metrics_typing', 'metrics_apps']) {
	const pageHtml = read(repoPaths.rel('lab.ui', `${pageName}/index.html`));
	const handlers = [
		...pageHtml.matchAll(
			/window\.chrome\.webview\.addEventListener\('message', \(e\) => \{([\s\S]*?)\n\t{5}\}\);/g
		)
	];
	assert.strictEqual(handlers.length, 1, `${pageName}: exactly one actual WebView message handler`);
	for (const search of ['?epoch=73', '']) {
		const accepted = [];
		const messageContext = vm.createContext({
			window: {
				location: { search },
				receive_range_data: (value) => accepted.push(value),
				complete_range_request: (id) => accepted.push(id),
				request_cache_reset: () => accepted.push('reset'),
				metrics_rebuild: { show_progress: (value) => accepted.push(value) }
			},
			URLSearchParams,
			apply_prefetch: (value) => accepted.push(value),
			push_count: 0,
			processed_count: 0,
			console: {
				log() {},
				error() {
					throw new Error('Unexpected message parsing failure');
				}
			}
		});
		vm.runInContext(`receive = (e) => {${handlers[0][1]}\n};`, messageContext);
		for (const type of [
			'prefetch',
			'rebuild_progress',
			...(pageName === 'metrics_typing' ? ['range_data', 'range_terminal', 'history_deleted'] : [])
		]) {
			const envelope = {
				type,
				blob: 'current',
				progress: 'current',
				payload: 'current',
				request_id: 9
			};
			const before = accepted.length;
			messageContext.receive({ data: JSON.stringify({ ...envelope, host_epoch: 72 }) });
			messageContext.receive({ data: JSON.stringify(envelope) });
			assert.strictEqual(
				accepted.length,
				before + (search ? 0 : 2),
				`${pageName}/${type}: obsolete and untagged envelopes cannot enter an owned document`
			);
			messageContext.receive({ data: JSON.stringify({ ...envelope, host_epoch: 73 }) });
			assert.strictEqual(
				accepted.length,
				before + (search ? 1 : 3),
				`${pageName}/${type}: current document and existing hosts retain delivery`
			);
		}
	}
}

// Exercise the exact snapshot caller with process/file observation ports only.
const reopenSource = read(
	repoPaths.expand('{tools.test}/support/typing-snapshot-reopen-runtime.cjs')
);
const nativeStart = reopenSource.indexOf('function nativeSnapshots() {');
const nativeEnd = reopenSource.indexOf('\nmodule.exports =', nativeStart);
assert.ok(nativeStart >= 0 && nativeEnd > nativeStart);
function snapshotReceiptCustody(existing, mutation) {
	const sentinel = Buffer.from('existing checkout evidence');
	let legacy = existing ? sentinel : null;
	let starts = 0;
	let removals = 0;
	const isLegacy = (name) => name.endsWith('test_results.txt');
	const context = vm.createContext({
		...PATH_READERS,
		assert,
		path,
		HANG_BOUND_MS,
		__dirname: repoPaths.abs('tools.test', 'support'),
		process: { env: { OWNED: 'retained' } },
		os: { tmpdir: () => '/owned-temp' },
		fs: {
			existsSync: (name) => (isLegacy(name) ? legacy !== null : name.includes('AutoHotkey')),
			readFileSync: (name) => (isLegacy(name) ? Buffer.from(legacy) : 'owned canonical result'),
			mkdtempSync(prefix) {
				assert.match(prefix, /ergopti-typing-reopen-$/);
				return '/owned-temp/exclusive';
			},
			rmSync(name, options) {
				assert.strictEqual(name, '/owned-temp/exclusive');
				assert.strictEqual(options.recursive, true);
				removals++;
			}
		},
		spawnSync(executable, args, options) {
			starts++;
			assert.match(executable, /AutoHotkey/);
			assert.ok(args.includes('--only=metrics-history-reopen'));
			assert.strictEqual(
				options.env.ERGOPTI_AHK_RESULTS_FILE,
				path.join('/owned-temp/exclusive', 'results.txt')
			);
			if (mutation === 'overwrite') legacy = Buffer.from('changed checkout evidence');
			if (mutation === 'delete') legacy = null;
			if (mutation === 'create') legacy = Buffer.from('unexpected checkout evidence');
			return {
				status: 0,
				stdout: ['live', 'manifest', 'live-cleared', 'manifest-cleared']
					.map((mode) => `# history_snapshot ${mode} {}`)
					.join('\n'),
				stderr: ''
			};
		},
		validateAhkSuiteManifest(text) {
			assert.strictEqual(text, 'owned canonical result');
			return { complete: true, failed: 0, executed_count: 4, errors: [] };
		}
	});
	vm.runInContext(
		reopenSource.slice(nativeStart, nativeEnd) + '\nthis.snapshots = nativeSnapshots;',
		context
	);
	const rows = context.snapshots();
	assert.strictEqual(rows.length, 4);
	assert.strictEqual(starts, 1);
	assert.strictEqual(removals, 1);
}
snapshotReceiptCustody(true);
snapshotReceiptCustody(false);
for (const [existing, mutation] of [
	[true, 'overwrite'],
	[true, 'delete'],
	[false, 'create']
])
	assert.throws(() => snapshotReceiptCustody(existing, mutation), /snapshot receiving preserves/);

require('./support/typing-snapshot-reopen-runtime.cjs')(html)
	.then(() => {
		console.log('Windows metrics selected-range bridge contract: OK');
	})
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
