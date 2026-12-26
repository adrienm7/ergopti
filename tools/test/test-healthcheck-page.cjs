// tools/test/test-healthcheck-page.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Behaviour
 * DESCRIPTION:
 * Runs the shared diagnostics page (_shared/ui/healthcheck/) over a minimal
 * DOM, with the scripts in the order index.html loads them, and drives it as
 * the three hosts do:
 * 1. the page asks for its first snapshot with "ready", and renders nothing
 *    actionable before the host's init message;
 * 2. the preview shows exactly the text the Copy, Save and Report buttons
 *    send, redacted with the host's rules and context;
 * 3. buttons send action names and ids only; Report carries the file name and
 *    the prefilled issue fields, redacted too;
 * 4. unticking "Include details" drops the opt-in values before any export;
 * 5. a probe answer fills its fields; an action result reaches the status
 *    line; the Linux bridge response is routed to the same entry point;
 * 6. the Windows host without WebView2 writes the approved report to a
 *    self-contained HTML file and opens it in the browser.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue, fillText } = require('../lib/product/products.cjs');

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
// The application's folder names (manifest/products.json via app_dirs).
const { folderName } = require('./lib/app-dirs.cjs');
const XDG_FOLDER = folderName('linux');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', '_shared');
const PAGE = path.join(SHARED, 'ui', 'healthcheck');

const failures = [];
const fail = (message) => failures.push(message);

// The published receipt domains must follow the native ABI owner.
const collectionContract = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'diagnostics', 'data', 'collection.json'), 'utf8')
);
const nativeHeader = fs.readFileSync(
	path.join(ROOT, 'apps', 'ergoptia', 'src', 'windows', 'platform', 'native', 'nav_event_owner.h'),
	'utf8'
);
for (const [key, name] of [
	['statuses', 'ErgoptiNav_Status'],
	['capture_phases', 'ErgoptiNav_TerminalPhase'],
	['release_kinds', 'ErgoptiNav_TerminalReleaseKind']
]) {
	const declaration = nativeHeader.split('typedef enum ' + name + ' {')[1]?.split('} ' + name)[0];
	if (!declaration) fail('Missing native ABI enum: ' + name);
	else if (
		JSON.stringify([...declaration.matchAll(/= (\d+)/g)].map((match) => Number(match[1]))) !==
		JSON.stringify(collectionContract.resident_native_abi[key])
	)
		fail('Resident observation ABI domain drift: ' + key);
}
const captureCapacity = nativeHeader.match(/#define ERGOPTI_NAV_TERMINAL_CAPTURE_CAPACITY (\d+)u/);
if (
	!captureCapacity ||
	Number(captureCapacity[1]) !== collectionContract.resident_native_abi.capture_capacity
)
	fail('Resident observation capture capacity drift');

// =============================
// =============================
// ======= 1/ A Tiny DOM =======
// =============================
// =============================

/** One element: the few properties and methods the page touches. */
function element(id, tag) {
	return {
		id,
		tagName: (tag || 'div').toUpperCase(),
		innerHTML: '',
		textContent: '',
		className: '',
		checked: false,
		disabled: false,
		open: false,
		focused: false,
		listeners: {},
		attributes: {},
		addEventListener(type, handler) {
			(this.listeners[type] = this.listeners[type] || []).push(handler);
		},
		dispatch(type, event) {
			for (const handler of this.listeners[type] || [])
				handler(Object.assign({ target: this }, event || {}));
		},
		getAttribute(name) {
			return this.attributes[name];
		},
		focus() {
			this.focused = true;
		},
		closest() {
			return null;
		}
	};
}

/** Builds the document of index.html, element ids read from the real file. */
function makeDocument() {
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const elements = {};
	for (const match of html.matchAll(/<(\w+)[^>]*\bid="([^"]+)"/g))
		elements[match[2]] = element(match[2], match[1]);
	const toolbarButtons = Object.values(elements).filter((el) => el.tagName === 'BUTTON');
	return {
		elements,
		// a11y_prefs.js writes the reading preferences on the root (none here).
		documentElement: { setAttribute() {}, removeAttribute() {}, getAttribute: () => null },
		readyState: 'complete',
		addEventListener() {},
		getElementById(id) {
			return elements[id] || null;
		},
		querySelectorAll(selector) {
			if (selector === '.toolbar button') return toolbarButtons;
			return [];
		}
	};
}

/** Loads the page into a sandbox and returns what the host sees of it. */
function loadPage() {
	const posted = [];
	const document = makeDocument();
	const scheduled = new Map();
	let timerId = 0;
	const sandbox = {
		document,
		console,
		posted,
		setTimeout(fn) {
			scheduled.set(++timerId, fn);
			return timerId;
		},
		clearTimeout(id) {
			scheduled.delete(id);
		}
	};
	sandbox.window = sandbox;
	// a11y_prefs.js listens for a storage change made by another document.
	sandbox.addEventListener = () => {};
	sandbox.window.webkit = {
		messageHandlers: { healthcheck: { postMessage: (payload) => posted.push(payload) } }
	};
	// The locale base the hosts inject before the page's scripts run
	sandbox.__i18n_base = 'https://ergopti.healthcheck/data/locales/';
	sandbox._i18n_locale = 'en';
	sandbox.atob = (text) => Buffer.from(text, 'base64').toString('binary');
	sandbox.TextDecoder = TextDecoder;
	// i18n.js fetches the locale; the test serves en.json, as the virtual host does
	const en = fillCatalogue(
		JSON.parse(
			fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
		)
	);
	sandbox.fetch = () => Promise.resolve({ ok: true, json: () => Promise.resolve(en) });
	vm.createContext(sandbox);
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const scripts = [...html.matchAll(/<script src="([^"]+)"><\/script>/g)].map((m) => m[1]);
	for (const rel of scripts) {
		const file = path.join(PAGE, rel);
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
	}
	// The strings the hosts inject; en.json is the canonical catalogue
	sandbox.window.i18n_apply(
		fillCatalogue(
			JSON.parse(
				fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
			)
		)
	);
	return { sandbox, document, posted, scheduled, elements: document.elements };
}

// ==================================
// ==================================
// ======= 2/ Host Messages =========
// ==================================
// ==================================

const schema = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'diagnostics', 'data', 'schema.json'), 'utf8')
);
schema.export_strings = fillCatalogue(
	JSON.parse(fs.readFileSync(path.join(SHARED, 'core/i18n/data/locales/en.json'), 'utf8'))
);
const redaction = JSON.parse(
	fs.readFileSync(path.join(SHARED, 'diagnostics', 'data', 'redaction.json'), 'utf8')
);
const context = { home: '/home/jdoe', user: 'jdoe', case_insensitive: false };
// The host capability of every page the tests open that does not exercise collection.
const NO_COLLECTION = { diagnostic_collection: false };

/** Models the actual host's closed transfer, retaining the asserted probe observations. */
function hostSnapshot(value, request, page) {
	value.page_check_observations = page.sandbox.ErgoptiDiagnostics.pageCheckObservations(
		request.page_checks,
		schema
	);
	return value;
}

function snapshot(detailed) {
	return {
		schema_version: 2,
		export_revision: 1,
		driver: 'linux',
		generated_at: '2026-09-24T10:00:00Z',
		detailed,
		sections: {
			paths: {
				logs_dir: `${context.home}/.local/state/${XDG_FOLDER}/logs`,
				diagnostics_dir: `${context.home}/x/diagnostics`
			},
			versions: { ergopti_version: '2.1.0', commit: 'f4d0bfd63 (git)' },
			system: { os: 'Fedora Linux 41', uptime: 60, elevated: false },
			input: { paused: false },
			network: {},
			peripherals: {
				items: [
					{
						bus: 'usb',
						kind: 'keyboard',
						vendor_id: '046d',
						product_id: 'c52b',
						name: 'Secret Keyboard'
					}
				]
			},
			issues: { warn_count: 1, err_count: 0, last_error: 'token=abcdef123456 at /home/jdoe/x' },
			developer: { modules_failed: [] }
		},
		probes: {
			github_api: { state: 'pending' },
			ai_health: { state: 'pending' },
			system_details: { state: 'pending' }
		}
	};
}

function init(page, detailed) {
	page.sandbox.window.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: snapshot(detailed)
	});
}

// =============================
// =============================
// ======= 3/ The Checks =======
// =============================
// =============================

{
	const page = loadPage();
	if (page.posted[0] !== 'ready')
		fail(`the page's first message is ${JSON.stringify(page.posted[0])}, not "ready"`);
	if (!page.elements['btn-copy'].disabled)
		fail('Copy is enabled before the host sent anything to copy');
	// The window's own close button closes it: the toolbar once repeated it
	// with a « Fermer » button, and « Actualiser » takes its place on the
	// right (diagnostics-no-close-button).
	const markup = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const toolbarIds = [...markup.matchAll(/<button[^>]*\bid="(btn-[a-z-]+)"/g)].map((m) => m[1]);
	if (toolbarIds.includes('btn-close') || page.elements['btn-close'])
		fail('the page still draws a Close button');
	if (/healthcheck\.toolbar\.close/.test(markup)) fail('the page still names the Close label');
	if (toolbarIds[0] !== 'btn-open-logs')
		fail(`the first toolbar button is ${toolbarIds[0]}, not Open logs`);
	if (toolbarIds[toolbarIds.length - 1] !== 'btn-refresh')
		fail(`the last toolbar button is ${toolbarIds[toolbarIds.length - 1]}, not Refresh`);
	for (const [area, expected] of [
		['left', ['btn-open-logs']],
		['center', ['btn-copy', 'btn-save', 'btn-report']],
		['right', ['btn-cancel', 'btn-refresh']]
	]) {
		const group = new RegExp(`<li class="toolbar-${area}">([\\s\\S]*?)</li>`).exec(markup);
		const ids = group ? [...group[1].matchAll(/\bid="(btn-[a-z-]+)"/g)].map((m) => m[1]) : [];
		if (ids.join(',') !== expected.join(','))
			fail(`the ${area} toolbar area contains ${ids.join(',')}, expected ${expected.join(',')}`);
	}
	const styles = fs
		.readFileSync(path.join(PAGE, 'style.css'), 'utf8')
		.replace(/\/\*[\s\S]*?\*\//g, '');
	if (
		!/\.toolbar \.buttons\s*\{[^}]*grid-template-columns:\s*minmax\(0, 1fr\) auto minmax\(0, 1fr\)/.test(
			styles
		)
	)
		fail('the centered toolbar actions do not have equal side columns');
	if (!/\.toolbar-center\s*\{[^}]*justify-content:\s*center/.test(styles))
		fail('Copy, Save and Report are not centered together');
	if (!/\.toolbar-right\s*\{[^}]*justify-content:\s*flex-end/.test(styles))
		fail('Refresh is not aligned to the right of its toolbar area');
	if (!/@media[^}]*\{[\s\S]*?\.toolbar-center\s*\{[^}]*grid-column:\s*1 \/ -1/.test(styles))
		fail('narrow windows do not give the central actions their own row');
	if (!page.elements['btn-refresh'].disabled)
		fail('Refresh is enabled before the host sent its first snapshot');

	init(page, true);
	if (page.elements['btn-copy'].disabled) fail('Copy stays disabled after the init message');
	const preview = page.elements['preview-text'].textContent;
	if (!preview.includes(fillText('# {@app}'))) fail('the preview is not the Markdown report');
	if (preview.includes('/home/jdoe') || preview.includes('abcdef123456'))
		fail('the preview is not redacted');
	if (preview.includes(`~/.local/state/${XDG_FOLDER}/logs`))
		fail('the share preview leaked even a redacted path');
	if (!page.elements.content.innerHTML.includes('<h2>')) fail('the page rendered no section');

	page.elements['btn-copy'].dispatch('click');
	{
		const request = page.posted.at(-1);
		if (request.action !== 'export_snapshot')
			fail('copy bypassed the actual cleanup snapshot fence');
		page.sandbox.receiveDiagnostics({
			type: 'action',
			action: 'export_snapshot',
			ok: true,
			export_sequence: request.export_sequence,
			snapshot: hostSnapshot(snapshot(true), request, page),
			share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
				hostSnapshot(snapshot(true), request, page),
				schema,
				(key) => page.sandbox._i18n_strings[key] || key
			)
		});
	}
	const copy = page.posted[page.posted.length - 1];
	if (!copy || copy.action !== 'copy') fail('Copy did not post a copy action');
	else if (copy.text !== preview) fail('Copy sends a text other than the preview');

	page.elements['btn-report'].dispatch('click');
	{
		const request = page.posted.at(-1);
		if (request.action !== 'export_snapshot')
			fail('report bypassed the actual cleanup snapshot fence');
		page.sandbox.receiveDiagnostics({
			type: 'action',
			action: 'export_snapshot',
			ok: true,
			export_sequence: request.export_sequence,
			snapshot: hostSnapshot(snapshot(true), request, page),
			share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
				hostSnapshot(snapshot(true), request, page),
				schema,
				(key) => page.sandbox._i18n_strings[key] || key
			)
		});
	}
	const report = page.posted[page.posted.length - 1];
	if (!report || report.action !== 'report') fail('Report did not post a report action');
	else {
		// The host prefills the preview itself as the form's report field:
		// a report names no file, since nothing is saved
		if (report.text !== preview) fail('Report sends a text other than the preview');
		if (Object.keys(report).sort().join(',') !== 'action,fields,text') {
			fail(`Report sends ${Object.keys(report).sort().join(',')}, not only its text and fields`);
		}
		if (Object.keys(report.fields).sort().join(',') !== 'driver,os,version') {
			fail(
				`Report prefills ${Object.keys(report.fields).sort().join(',')}, not only the identity fields`
			);
		}
		if (JSON.stringify(report.fields).includes('/home/jdoe'))
			fail('the prefilled fields are not redacted');
	}

	page.elements['btn-save'].dispatch('click');
	{
		const request = page.posted.at(-1);
		if (request.action !== 'export_snapshot')
			fail('save bypassed the actual cleanup snapshot fence');
		page.sandbox.receiveDiagnostics({
			type: 'action',
			action: 'export_snapshot',
			ok: true,
			export_sequence: request.export_sequence,
			snapshot: hostSnapshot(snapshot(true), request, page),
			share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
				hostSnapshot(snapshot(true), request, page),
				schema,
				(key) => page.sandbox._i18n_strings[key] || key
			)
		});
	}
	const save = page.posted[page.posted.length - 1];
	if (!save || save.action !== 'save' || save.text !== preview)
		fail('Save does not send the preview');
	else if (!/^ergopti-diagnostics-linux-2\.1\.0-20260924T100000Z\.md$/.test(save.name))
		fail(`bad saved report name ${save.name}`);

	page.elements['btn-open-logs'].dispatch('click');
	const logs = page.posted[page.posted.length - 1];
	if (!logs || logs.action !== 'open_path' || logs.id !== 'logs_dir')
		fail('Open logs does not open the logs folder by id');
	if (logs && Object.keys(logs).some((key) => !['action', 'id'].includes(key)))
		fail('Open logs sends more than an id');

	// A row button carries its action and id; the page sends nothing else
	const row = element('row', 'button');
	row.attributes = { 'data-action': 'open_settings', 'data-id': 'input_devices' };
	page.elements.content.dispatch('click', { target: { closest: () => row } });
	const settings = page.posted[page.posted.length - 1];
	if (!settings || settings.action !== 'open_settings' || settings.id !== 'input_devices')
		fail('a row button did not post its action');

	// Details: unticking drops the opt-in values at once, then asks the host
	if (preview.includes('Secret Keyboard'))
		fail('the detailed share preview leaked the device name');
	if (!page.elements.content.innerHTML.includes('Secret Keyboard'))
		fail('the local detailed view lost its independently collected device name');
	page.elements['chk-details'].checked = false;
	page.elements['chk-details'].dispatch('change', { target: page.elements['chk-details'] });
	if (page.elements['preview-text'].textContent.includes('Secret Keyboard'))
		fail('unticking details kept a device name in the preview');
	const refresh = page.posted[page.posted.length - 1];
	if (
		!refresh ||
		refresh.action !== 'refresh' ||
		refresh.detailed !== false ||
		refresh.extensive !== false
	)
		fail('unticking details did not ask for a plain snapshot');

	// A probe answer fills its field
	page.sandbox.window.receiveDiagnostics({
		type: 'probe',
		id: 'github_api',
		result: { state: 'ok', ms: 42 },
		sections: { network: { github_api: 'HTTP 200, 59/60' } }
	});
	if (!page.elements.content.innerHTML.includes('HTTP 200, 59/60 (42 ms)'))
		fail('a probe answer did not reach its field');

	// Action results reach the status line; AHK sends 1 for true
	page.sandbox.window.receiveDiagnostics({
		type: 'action',
		action: 'save',
		ok: 1,
		path: '/tmp/r.md'
	});
	if (!page.elements.status.textContent.includes('/tmp/r.md'))
		fail('a saved report does not say where it went');
	{
		// A report opened the prefilled form: the status says so, not where a
		// file went
		const en = fillCatalogue(
			JSON.parse(
				fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
			)
		);
		page.sandbox.window.receiveDiagnostics({ type: 'action', action: 'report', ok: true });
		if (page.elements.status.textContent !== en['notify.report_bug_body']) {
			fail(`a sent report reads "${page.elements.status.textContent}"`);
		}
	}
	page.sandbox.window.receiveDiagnostics({ type: 'action', action: 'copy', ok: false });
	if (!/fail/.test(page.elements.status.className))
		fail('a failed action is not shown as a failure');
	// Today's errors file does not exist before the day's first warning: no
	// failure, and the page says why nothing opened (open-missing-file)
	{
		const en = fillCatalogue(
			JSON.parse(
				fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
			)
		);
		page.sandbox.window.receiveDiagnostics({
			type: 'action',
			action: 'open_path',
			ok: 0,
			missing: 1
		});
		if (typeof en['healthcheck.status.missing'] !== 'string')
			fail('no healthcheck.status.missing label');
		else if (page.elements.status.textContent !== en['healthcheck.status.missing']) {
			fail(`a file not created yet reads "${page.elements.status.textContent}"`);
		}
		if (/fail/.test(page.elements.status.className))
			fail('a file not created yet is shown as a failure');
	}

	if (page.posted.some((message) => message && message.action === 'close'))
		fail('the page asked the host to close: only the window itself closes it');
}

{
	// Linux answers through the bridge response hook, base64-encoded
	const page = loadPage();
	const message = {
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: snapshot(false)
	};
	page.sandbox.window.__hostBridgeResponse(
		'healthcheck',
		true,
		Buffer.from(JSON.stringify(message)).toString('base64')
	);
	if (page.elements['btn-copy'].disabled)
		fail('the Linux bridge response did not initialise the page');
	if (page.elements['preview-text'].textContent.includes('Secret Keyboard'))
		fail('a snapshot without details shows a device name');
}

{
	// The window opens wide enough for the paths it lists: at 860 pixels the
	// value column held about 75 characters and most paths were cut in two
	// (diagnostics-wide-enough). The estimate reads the page's own layout:
	// the label column's share, the side paddings, and an average character
	// of the 13 px interface font.
	const PATH_CHARACTERS = 95;
	const CHARACTER_PX = 6.5;
	const CHROME_PX = 16 * 2 + 17;
	const styles = fs
		.readFileSync(path.join(PAGE, 'style.css'), 'utf8')
		.replace(/\/\*[\s\S]*?\*\//g, '');
	const labels = /table\.fields th\s*\{[^}]*width:\s*(\d+)%/.exec(styles);
	const manifest = JSON.parse(
		fs.readFileSync(path.join(SHARED, 'ui', 'apps.manifest.json'), 'utf8')
	);
	const geometry = Object.values(manifest).find((group) => group && group.healthcheck);
	if (!labels || !geometry) {
		fail('the diagnostics layout or its window geometry is no longer where this test reads it');
	} else {
		const valuePx = (geometry.healthcheck.width - CHROME_PX) * (1 - Number(labels[1]) / 100);
		const characters = Math.floor(valuePx / CHARACTER_PX);
		if (characters < PATH_CHARACTERS)
			fail(
				`the window opens ${geometry.healthcheck.width} px wide: its value column holds about ` +
					`${characters} characters, and a path needs ${PATH_CHARACTERS} to stay on one line`
			);
	}
}

{
	const host = fs.readFileSync(
		path.join(SHARED, '..', 'windows', 'diagnostics', 'ui', 'healthcheck', 'core.ahk'),
		'utf8'
	);
	// No native view stands in for the page (maintainer decision 2026-11-21).
	if (/\bWebView_ShouldUseNativeFallback\s*\(/.test(host))
		fail('diagnostics must not be gated on free memory');
	if (host.includes('_HC_ShowNativeSnapshot') || host.includes('"TreeView"'))
		fail('a WebView2 failure must refuse, not build a native diagnostics view');
	if (!/Unavailable := WebView_UnavailableReason\(\)/.test(host))
		fail('the diagnostics window must admit through the shared WebView owner');
	// Without WebView2 the diagnostics depend on nothing they diagnose: the
	// approved report goes to a self-contained HTML file opened in the
	// browser (maintainer decision 2026-11-25, as on Linux), and only a
	// report that cannot be written ends in the shared refusal message.
	const code = host
		.split('\n')
		.filter((line) => !/^\s*;/.test(line))
		.join('\n');
	if ((code.match(/_HC_DeliverWithoutWindow\((?:Unavailable|Err\.Message)\)/g) || []).length !== 2)
		fail('both WebView2 refusals must deliver the report as a file');
	if (/\bWebView_RequireAvailable\("diagnostics window"\)/.test(code))
		fail('a missing WebView2 must not end the diagnostics in a refusal alone');
	if (
		!/_HC_DeliverWithoutWindow\(Reason\) \{[\s\S]*?HealthCheck_DeliverWithoutWindow\(Reason, _HC_WindowlessEffects\)[\s\S]*?WebView_RefuseUnavailable\("diagnostics window", Reason\)/.test(
			code
		)
	)
		fail('only a report that cannot be delivered may end in the shared refusal');
	// The plain-text formatter had no caller and published unredacted paths.
	if (/HealthCheck_FormatPlain|_HealthCheck_PlainValue/.test(host))
		fail('the unredacted plain-text report must stay retired');
	const report = fs.readFileSync(
		path.join(SHARED, '..', 'windows', 'diagnostics', 'ui', 'healthcheck', 'report.ahk'),
		'utf8'
	);
	const deliver = report.slice(report.indexOf('\nHealthCheck_DeliverWithoutWindow('));
	const render = report.slice(
		report.indexOf('\nHealthCheck_RenderHtml('),
		report.indexOf('\nHealthCheck_DeliverWithoutWindow(')
	);
	if (!render || /<script|src=|href=/i.test(render))
		fail('the report file must be self-contained: no script, asset or link');
	if (
		!/HealthCheck_ShareDocument\(Snapshot, Schema\)/.test(deliver) ||
		!/\. "\.html"/.test(deliver) ||
		!/Effects\["save"\]\.Call\(Paths\["diagnostics_dir"\]/.test(deliver) ||
		!/LoggerStart\("HealthCheckReport"/.test(deliver) ||
		!/LoggerSuccess\("HealthCheckReport", "Diagnostics report written to \{1\}\."/.test(deliver) ||
		!/Effects\["open"\]\.Call\(Path\)/.test(deliver) ||
		!deliver.includes('"healthcheck.file_fallback.notice"') ||
		!deliver.includes('"healthcheck.file_fallback.unopened"')
	)
		fail(
			'the windowless report must be the approved document, saved as HTML in the diagnostics folder, logged, opened and named to the user'
		);
}

{
	const page = loadPage();
	const quick = snapshot(true);
	quick.extensive = false;
	for (const id of Object.keys(quick.probes))
		quick.probes[id] = { state: 'not_run', reason: 'opt_in_required' };
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: quick
	});
	if (page.elements['chk-extensive'].checked || page.scheduled.size !== 0)
		fail('quick diagnostics ran controls or selected extensive tests implicitly');
	if (!page.elements['chk-details'].checked)
		fail('extensive selection overwrote the independent privacy opt-in');
	page.elements['chk-extensive'].checked = true;
	page.elements['chk-extensive'].dispatch('change');
	const request = page.posted.at(-1);
	if (request.extensive !== true || request.detailed !== true)
		fail('explicit extensive selection lost its independent privacy flag');
	const deep = snapshot(false);
	deep.extensive = true;
	page.sandbox.receiveDiagnostics({ type: 'snapshot', snapshot: deep });
	if (page.scheduled.size !== 1 || page.elements['btn-cancel'].disabled)
		fail('extensive diagnostics have no live progress/cancel owner');
	page.elements['btn-cancel'].dispatch('click');
	if (page.posted.at(-1).action !== 'cancel' || page.scheduled.size !== 0)
		fail('Cancel did not stop the model queue and request actual host cancellation');
	const text = page.elements['preview-text'].textContent;
	if (
		!text.includes('cancelled') ||
		!text.includes('"source":"installed_page_reported","qualification":"unqualified"')
	)
		fail('cancelled partial exports lose their precise outcomes');
}

{
	const page = loadPage();
	const current = snapshot(false);
	current.extensive = false;
	current.probes.github_api = { state: 'timeout', cleanup: 'pending' };
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: current
	});
	page.elements['btn-copy'].dispatch('click');
	const request = page.posted.at(-1);
	if (
		request.action !== 'export_snapshot' ||
		page.posted.some((row) => row && row.action === 'copy')
	)
		fail('an export bypassed the pre-format cleanup snapshot receipt');
	const fresh = snapshot(false);
	fresh.extensive = false;
	hostSnapshot(fresh, request, page);
	fresh.probes.github_api = {
		state: 'timeout',
		cleanup: 'settled',
		native_status: -1712,
		runtime_pid: 4321,
		detail: 'native_timeout',
		sender_context: 'driver_spawned_osascript',
		qualification_scope: 'local_runtime_nonce'
	};
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence + 1,
		snapshot: fresh,
		share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
			fresh,
			schema,
			(key) => page.sandbox._i18n_strings[key] || key
		)
	});
	if (page.posted.some((row) => row && row.action === 'copy'))
		fail('a foreign export sequence was accepted');
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence,
		snapshot: fresh,
		share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
			fresh,
			schema,
			(key) => page.sandbox._i18n_strings[key] || key
		)
	});
	const copy = page.posted.at(-1);
	if (
		copy.action !== 'copy' ||
		!copy.text.includes('"state":"timeout"') ||
		!copy.text.includes('"native_status":-1712') ||
		!copy.text.includes('"runtime_pid":4321') ||
		!copy.text.includes('"cleanup":"settled"') ||
		!copy.text.includes('"qualification_scope":"local_runtime_nonce"')
	)
		fail('the fresh precise owner receipt was not exported');
	if (copy.text.includes('Resource cleanup is pending'))
		fail('the export used text from before genuine cleanup observation');
	page.elements['btn-copy'].dispatch('click');
	const stale = page.posted.at(-1);
	page.elements['btn-refresh'].dispatch('click');
	const before = page.posted.length;
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: stale.export_sequence,
		snapshot: fresh,
		share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
			fresh,
			schema,
			(key) => page.sandbox._i18n_strings[key] || key
		)
	});
	if (page.posted.length !== before) fail('an obsolete export survived a new snapshot request');
}

{
	for (const location of ['current', 'retired', 'model', 'unknown']) {
		const page = loadPage();
		const value = snapshot(false);
		value.extensive = false;
		for (const id of Object.keys(value.probes))
			value.probes[id] = { state: 'not_run', reason: 'opt_in_required' };
		const debt = {
			state: 'timeout',
			cleanup: location === 'unknown' ? 'unknown' : 'pending',
			ms: 17
		};
		if (location === 'retired') value.retired_probes = [{ probes: { github_api: debt } }];
		else value.probes.github_api = debt;
		page.sandbox.receiveDiagnostics({
			type: 'init',
			config: { schema, redaction, context, capabilities: NO_COLLECTION },
			snapshot: value
		});
		if (location === 'model') {
			delete value.probes.github_api.cleanup;
			value.diagnostic_checks.schema_fields = debt;
			debt.cleanup = 'pending';
			page.sandbox.receiveDiagnostics({ type: 'probe', id: 'github_api', result: { state: 'ok' } });
		}
		if (page.elements['btn-cancel'].disabled)
			fail(location + ' terminal business result hid an unsettled cleanup owner');
		const originalState = debt.state;
		page.elements['btn-cancel'].dispatch('click');
		if (page.posted.at(-1).action !== 'cancel')
			fail(location + ' cleanup cancellation was not requested');
		if (debt.state !== originalState || debt.cleanup === 'settled')
			fail(location + ' page cancellation fabricated a result or a cleanup acknowledgement');
		if (page.elements['btn-cancel'].disabled)
			fail(location + ' cleanup retry became inaccessible before a host acknowledgement');
		const settled = JSON.parse(JSON.stringify(value));
		if (location === 'retired') settled.retired_probes[0].probes.github_api.cleanup = 'settled';
		else if (location === 'model') {
			// The action handler deliberately retains the current model results.
			// Their owner has no native resources; this control records its exact ACK.
			value.diagnostic_checks.schema_fields.cleanup = 'settled';
		} else settled.probes.github_api.cleanup = 'settled';
		page.sandbox.receiveDiagnostics({
			type: 'action',
			action: 'cancel',
			ok: true,
			snapshot: settled
		});
		if (!page.elements['btn-cancel'].disabled)
			fail(location + ' settled acknowledgement left idle cancellation enabled');
		if (debt.state !== originalState)
			fail(location + ' host cleanup observation changed a sticky business result');
	}
	const idle = loadPage();
	const value = snapshot(false);
	value.extensive = false;
	for (const id of Object.keys(value.probes))
		value.probes[id] = { state: 'not_run', reason: 'opt_in_required' };
	idle.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: value
	});
	if (!idle.elements['btn-cancel'].disabled)
		fail('a quick idle snapshot enabled cancellation without work or cleanup debt');
}

{
	const page = loadPage();
	const current = snapshot(false);
	current.extensive = true;
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: current
	});
	while (page.scheduled.size) {
		const [id, fn] = page.scheduled.entries().next().value;
		page.scheduled.delete(id);
		fn();
	}
	page.elements['btn-copy'].dispatch('click');
	const request = page.posted.at(-1);
	if (
		request.action !== 'export_snapshot' ||
		request.snapshot_revision !== current.export_revision ||
		request.page_checks.schema_fields.ms === undefined ||
		request.page_checks.driver_suites.state !== 'not_run'
	)
		fail('Actual page results did not reach the closed export request');
	const fresh = JSON.parse(JSON.stringify(current));
	fresh.page_check_observations = page.sandbox.ErgoptiDiagnostics.pageCheckObservations(
		request.page_checks,
		schema
	);
	const document = page.sandbox.ErgoptiDiagnostics.formatShareable(
		fresh,
		schema,
		() => 'PRIVATE_LOCALE'
	);
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence,
		snapshot: fresh,
		share_text: document
	});
	if (
		page.posted.at(-1).action !== 'copy' ||
		page.posted.at(-1).text !== document ||
		!document.includes('"source":"installed_page_reported","qualification":"unqualified"') ||
		!/\npage\.redaction: \w+ \(ms=\d+\)\n/.test(document)
	)
		fail('The exact retained page observations did not reach English copy');
}

{
	const page = loadPage();
	const current = snapshot(false);
	current.extensive = true;
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: current
	});
	page.elements['btn-copy'].dispatch('click');
	const request = page.posted.at(-1);
	const fresh = hostSnapshot(JSON.parse(JSON.stringify(current)), request, page);
	const [id, step] = page.scheduled.entries().next().value;
	page.scheduled.delete(id);
	step();
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence,
		snapshot: fresh,
		share_text: page.sandbox.ErgoptiDiagnostics.formatShareable(
			fresh,
			schema,
			() => 'PRIVATE_LOCALE'
		)
	});
	if (page.posted.some((row) => row.action === 'copy'))
		fail('A changed page result survived its export capture');
	page.elements['btn-copy'].dispatch('click');
	const next = page.posted.at(-1),
		ready = hostSnapshot(JSON.parse(JSON.stringify(current)), next, page);
	const text = page.sandbox.ErgoptiDiagnostics.formatShareable(
		ready,
		schema,
		() => 'PRIVATE_LOCALE'
	);
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: next.export_sequence,
		snapshot: ready,
		share_text: text
	});
	while (page.scheduled.size) {
		const [pending, fn] = page.scheduled.entries().next().value;
		page.scheduled.delete(pending);
		fn();
	}
	page.elements['btn-copy'].dispatch('click');
	if (page.posted.at(-1).page_checks.redaction.state === 'pending')
		fail('Export replacement abandoned the actual remaining check callbacks');
}

/** Reproduces Lua encoder ordering without altering any record value. */
function reversedObjectKeys(value) {
	if (Array.isArray(value)) return value.map(reversedObjectKeys);
	if (!value || typeof value !== 'object') return value;
	const result = {};
	for (const key of Object.keys(value).reverse()) result[key] = reversedObjectKeys(value[key]);
	return result;
}
for (const mutation of [
	'reordered',
	'changed_value',
	'forged_scope',
	'forged_source',
	'stale_revision'
]) {
	const page = loadPage(),
		current = snapshot(false);
	current.extensive = false;
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: NO_COLLECTION },
		snapshot: current
	});
	page.elements['btn-copy'].dispatch('click');
	const request = page.posted.at(-1),
		host = hostSnapshot(JSON.parse(JSON.stringify(current)), request, page);
	const original = JSON.stringify(host.page_check_observations);
	host.page_check_observations = reversedObjectKeys(host.page_check_observations);
	if (JSON.stringify(host.page_check_observations) === original)
		fail('The encoder-order regression did not reorder its real record');
	if (mutation === 'changed_value') {
		host.page_check_observations.results.schema_fields.state = 'cancelled';
		delete host.page_check_observations.results.schema_fields.reason;
	}
	if (mutation === 'forged_scope')
		host.page_check_observations.results.schema_fields.scope = 'native-driver';
	if (mutation === 'forged_source') host.page_check_observations.source = 'native-qualified';
	if (mutation === 'stale_revision') host.export_revision += 1;
	const text = page.sandbox.ErgoptiDiagnostics.formatShareable(
		host,
		schema,
		() => 'PRIVATE_LOCALE'
	);
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence,
		snapshot: host,
		share_text: text
	});
	const copies = page.posted.filter((row) => row.action === 'copy');
	if (mutation === 'reordered') {
		if (copies.length !== 1 || copies[0].text !== text)
			fail('Equivalent recursively reordered host results refused their exact document');
	} else if (copies.length !== 0) fail('An altered host observation was accepted: ' + mutation);
}

// The host states whether it collects; a page without that capability refuses
// to guess it from the driver name.
{
	const page = loadPage();
	let refused = false;
	try {
		page.sandbox.receiveDiagnostics({
			type: 'init',
			config: { schema, redaction, context },
			snapshot: snapshot(false)
		});
	} catch (error) {
		refused = /diagnostic_collection/.test(error.message);
	}
	if (!refused) fail('an init without the collection capability was accepted');
}

// Collection messages carry state and action names, never a browser-supplied archive path.
// Availability follows the host capability alone, whatever the driver is named.
for (const [driver, collects] of [
	['linux', false],
	['macos', false],
	['windows', false],
	['linux', true],
	['windows', true]
]) {
	const page = loadPage();
	const value = snapshot(false);
	value.driver = driver;
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: { diagnostic_collection: collects } },
		snapshot: value
	});
	if (page.elements['btn-collect-windows'].disabled !== !collects)
		fail(driver + ' collection availability does not follow the host capability');
	if (!collects && !page.elements['collection-progress'].textContent)
		fail(driver + ' collection has no unavailable reason');
	if (!collects) continue;
	page.elements['btn-collect-windows'].dispatch('click');
	if (JSON.stringify(page.posted.at(-1)) !== JSON.stringify({ action: 'collect_windows' }))
		fail('collection did not request the closed host action');
	const collecting = {
		phase: 'guided',
		completed: 9,
		total: 12,
		results: [{ id: 'callbacks', status: 'UNRUN' }]
	};
	page.sandbox.receiveDiagnostics({ type: 'collection', collection: collecting });
	if (
		!page.elements['btn-collect-windows'].disabled ||
		page.elements['btn-collection-cancel'].hidden ||
		page.elements['btn-collection-guided'].hidden
	)
		fail('active collection lost its cancellation or guided action');
	for (const id of ['cancel', 'guided', 'skip']) {
		page.elements['btn-collection-' + id].dispatch('click');
		if (JSON.stringify(page.posted.at(-1)) !== JSON.stringify({ action: 'collection_' + id }))
			fail('collection ' + id + ' accepted unexpected fields');
	}
	if (collecting.results[0].status !== 'UNRUN')
		fail('collection page fabricated an execution result');
	const completed = {
		phase: 'completed',
		archive_created: true,
		results: [{ id: 'physical_text', status: 'SKIP' }]
	};
	page.sandbox.receiveDiagnostics({
		type: 'init',
		config: { schema, redaction, context, capabilities: { diagnostic_collection: collects } },
		snapshot: value,
		collection: completed
	});
	if (
		page.elements['btn-collect-windows'].disabled ||
		page.elements['btn-collection-open'].hidden ||
		!page.elements['btn-collection-cancel'].hidden
	)
		fail('reopened Diagnostics lost its terminal archive action');
	page.elements['btn-collection-open'].dispatch('click');
	if (JSON.stringify(page.posted.at(-1)) !== JSON.stringify({ action: 'collection_open' }))
		fail('opening the archive accepted a page-supplied path');
	page.sandbox.receiveDiagnostics({
		type: 'collection',
		collection: {
			phase: 'failed',
			archive_created: true,
			folder_available: true,
			owner_pending: false
		}
	});
	const strings = fillCatalogue(
		JSON.parse(
			fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
		)
	);
	if (
		page.elements['collection-progress'].textContent !== strings['healthcheck.collection.failed'] ||
		page.elements['btn-collection-open'].hidden ||
		page.elements['btn-collect-windows'].disabled ||
		!page.elements['btn-collection-cancel'].hidden
	)
		fail('a primary failure lost its honest caption, retained archive action or terminal custody');
	page.elements['btn-collection-open'].dispatch('click');
	if (JSON.stringify(page.posted.at(-1)) !== JSON.stringify({ action: 'collection_open' }))
		fail('a retained failure archive did not use the closed host action');

	page.sandbox.receiveDiagnostics({
		type: 'collection',
		collection: { phase: 'failed', archive_created: false }
	});
	if (
		page.elements['btn-collection-open'].hidden !== true ||
		page.elements['btn-collect-windows'].disabled
	)
		fail('failed collection cannot be retried or advertises a nonexistent archive');
	page.sandbox.receiveDiagnostics({
		type: 'collection',
		collection: { phase: 'failed', owner_pending: true, archive_created: false }
	});
	if (
		!page.elements['btn-collect-windows'].disabled ||
		page.elements['btn-collection-cancel'].hidden
	)
		fail('a failed worker with native cleanup pending enabled a replacement collection');
}

// The opt-in day log: unticked at every snapshot, previewed from the host's
// answer, carried back by Save and Report only, never by Copy.
{
	const page = loadPage();
	const box = page.elements['chk-day-log'];
	if (!box || box.checked || !box.disabled)
		fail('the day log box must exist, unticked and disabled before the host answered');
	init(page, false);
	if (box.disabled || box.checked) fail('the day log box must be enabled and unticked after init');
	const exportAs = (button, withLog) => {
		page.elements[button].dispatch('click');
		const request = page.posted.at(-1);
		if (request.action !== 'export_snapshot') {
			fail(`${button} did not ask for an export`);
			return null;
		}
		if ((request.day_log === true) !== withLog)
			fail(`${button} asked for an export with day_log=${request.day_log}, expected ${withLog}`);
		const host = hostSnapshot(snapshot(false), request, page);
		page.sandbox.receiveDiagnostics({
			type: 'action',
			action: 'export_snapshot',
			ok: true,
			export_sequence: request.export_sequence,
			snapshot: host,
			share_text: 'host text for ' + button
		});
		return page.posted.at(-1);
	};

	box.checked = true;
	box.dispatch('change');
	let ask = page.posted.at(-1);
	if (ask.action !== 'day_log' || ask.enabled !== true || Object.keys(ask).length !== 2)
		fail('ticking the box must post exactly {action: day_log, enabled: true}');
	// Before the host answered, nothing is attached
	if (exportAs('btn-save', false) === null) fail('the export before the answer failed');

	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'day_log',
		ok: true,
		state: 'ready',
		bytes: 2048,
		lines: 40,
		cap_bytes: 4194304,
		first_time: '2026-09-24 00:00:01',
		last_time: '2026-09-24 10:00:00',
		head: ['first line'],
		tail: ['last line']
	});
	const status = page.elements['day-log-status'].textContent;
	if (!status.includes('40') || !status.includes('2.0 KiB') || !status.includes('4.0 MiB'))
		fail(`the day log summary lacks the lines, size or limit: ${status}`);
	const shown = page.elements['day-log-preview-text'].textContent;
	if (
		page.elements['day-log-preview'].hidden ||
		shown.split('\n')[0] !== 'first line' ||
		shown.split('\n').at(-1) !== 'last line' ||
		shown.split('\n').length !== 3
	)
		fail(`the day log preview is not head, a gap line and tail: ${JSON.stringify(shown)}`);

	const copyAction = exportAs('btn-copy', false);
	if (!copyAction || copyAction.action !== 'copy' || 'day_log' in copyAction)
		fail('Copy must never carry the day log');
	const saved = exportAs('btn-save', true);
	if (
		!saved ||
		saved.action !== 'save' ||
		saved.day_log !== true ||
		saved.text !== 'host text for btn-save'
	)
		fail('Save must carry day_log=true and the host text');
	page.sandbox.receiveDiagnostics({ type: 'action', action: 'save', ok: true, path: '/x/y.md' });
	if (!page.elements.status.textContent.includes('redacted log'))
		fail('the status after a save with the log must say the log was saved');
	const reported = exportAs('btn-report', true);
	if (!reported || reported.action !== 'report' || reported.day_log !== true)
		fail('Report must carry day_log=true');

	box.checked = false;
	box.dispatch('change');
	ask = page.posted.at(-1);
	if (ask.action !== 'day_log' || ask.enabled !== false) fail('unticking must post enabled=false');
	if (!page.elements['day-log-preview'].hidden) fail('unticking must hide the preview');
	if (exportAs('btn-save', false) === null) fail('the export after unticking failed');
	// A late answer for a box the user has unticked is dropped
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'day_log',
		ok: true,
		state: 'ready',
		bytes: 1,
		lines: 1,
		cap_bytes: 2,
		head: ['late'],
		tail: []
	});
	if (
		!page.elements['day-log-preview'].hidden ||
		page.elements['day-log-status'].textContent !== ''
	)
		fail('a late day log answer revived an unticked box');

	// A refusal over the cap says so and attaches nothing
	box.checked = true;
	box.dispatch('change');
	page.sandbox.receiveDiagnostics({
		type: 'action',
		action: 'day_log',
		ok: true,
		state: 'too_large',
		bytes: 8388608,
		cap_bytes: 4194304
	});
	if (!page.elements['day-log-status'].textContent.includes('8.0 MiB'))
		fail('the over-the-cap refusal does not name the size');
	if (!page.elements['day-log-preview'].hidden) fail('a refused log must show no preview');
	if (exportAs('btn-save', false) === null) fail('the export after a refusal failed');

	// Every new snapshot starts unticked
	page.sandbox.receiveDiagnostics({ type: 'snapshot', snapshot: snapshot(false) });
	if (box.checked || page.elements['day-log-status'].textContent !== '')
		fail('a new snapshot must reset the day log box');

	// The notice must say what the product can and cannot do about the upload
	const en = fillCatalogue(
		JSON.parse(
			fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
		)
	);
	if (!/Ergoptia cannot remove it/.test(en['healthcheck.day_log.upload_notice']))
		fail('the upload notice must say Ergoptia cannot remove the attachment');
}

// The deep-test output sits in the fixed toolbar: it must scroll in a bounded box
// or it pushes the report tables out of view (issue #101).
const pageCss = fs.readFileSync(path.join(PAGE, 'style.css'), 'utf8');
const deepResultsRule = /\.deep-results\s*\{[^}]*\}/.exec(pageCss);
if (
	!deepResultsRule ||
	!/max-height:/.test(deepResultsRule[0]) ||
	!/overflow-y:\s*auto/.test(deepResultsRule[0])
)
	fail('.deep-results must have a max-height and scroll inside the toolbar');

// The toolbar is not part of the scrolling report, so everything it gained since
// (the day log section and its preview, issue #101 again) must stay bounded:
// the toolbar itself is capped, and every preformatted box it holds scrolls in
// its own bounded box.
const cssRule = (selector) =>
	new RegExp(`(?:^|\\n)${escapeRegExp(selector)}\\s*\\{([^}]*)\\}`).exec(pageCss);
const isBounded = (rule) =>
	Boolean(rule) && /max-height:/.test(rule[1]) && /overflow-y:\s*auto/.test(rule[1]);
if (!isBounded(cssRule('.toolbar')))
	fail('.toolbar must have a max-height and scroll on its own: it never scrolls with the report');
const pageHtml = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
const toolbarHtml = /<header class="toolbar">([\s\S]*?)<\/header>/.exec(pageHtml);
if (!toolbarHtml) fail('index.html must keep its <header class="toolbar">');
const toolbarPres = toolbarHtml ? [...toolbarHtml[1].matchAll(/<pre\b[^>]*\bid="([^"]+)"/g)] : [];
if (toolbarPres.length < 2) fail('the toolbar scan found fewer <pre> boxes than the page holds');
for (const [, id] of toolbarPres) {
	if (!isBounded(cssRule(`.${id}`)))
		fail(`#${id} sits in the fixed toolbar and must have a max-height and scroll on its own`);
}

if (failures.length > 0) {
	console.error(`[FAIL] diagnostics page behaviour: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}
console.log(
	'[OK] diagnostics page behaviour: ready, preview, buttons, details, probes and results.'
);
