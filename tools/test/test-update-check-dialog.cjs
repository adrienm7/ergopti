// tools/test/test-update-check-dialog.cjs

/**
 * ==============================================================================
 * MODULE: Update Check Page Behaviour
 * DESCRIPTION:
 * Runs the shared update-check window (_shared/ui/update_check/) over a
 * minimal DOM, with the scripts in the order index.html loads them, and
 * drives it as the three hosts do:
 * 1. the page asks for its state with "ready" and offers nothing but Close
 *    before the host's first state;
 * 2. each phase renders its two lines and its buttons: checking names the
 *    channel being checked, up to date names the version and the channel,
 *    a new release names itself and the installed version and offers Update
 *    and What's new, a channel without release says so, and a failure gives
 *    its reason, today's log and the Report button;
 * 3. every other channel the host lists gets one line and one switch button
 *    that posts that channel's id, and nothing else;
 * 4. buttons send action names only; action results reach the status line;
 *    the Linux bridge response reaches the same entry point;
 * 5. every label the page asks for exists in every locale with the English
 *    placeholders, and the French wording is the approved one;
 * 6. everything is centered: the text, the answer's column and the buttons;
 * 7. the hosts' phases, failure reasons and action rules agree with the page's.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');
// The application's folder names (manifest/products.json via app_dirs).
const { folderName } = require('./lib/app-dirs.cjs');
const XDG_FOLDER = folderName('linux');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', '_shared');
const PAGE = path.join(SHARED, 'ui', 'update_check');
const LOCALES = path.join(SHARED, 'core', 'i18n', 'data', 'locales');
const LOCALE_COUNT = 21;

// The reasons a host may give for a failed check; each is a locale key
const REASON_KEYS = [
	'updater.no_connection',
	'updater.parse_failed',
	'update_check.error_unexpected',
	'update_check.error_no_asset',
	'update_check.error_rate_limited',
	'update_check.offline',
	'update_check.unavailable'
];

// The managed-network causes a failed check names when its evidence proves one
// (UPD-06, check_result.failure_key and UpdateCheck_FailureKey)
const NETWORK_CAUSE_KEYS = [
	'network.failure.proxy',
	'network.failure.offline',
	'network.failure.certificate',
	'network.failure.host_blocked',
	'network.failure.unreachable',
	'network.failure.timeout'
];

// Translations that are the English word in that language too
const SAME_AS_ENGLISH = { 'nl:update_check.window_title': true };

// The approved French wording (DECISIONS and the C4 specification)
const FRENCH = {
	'update_check.checking': 'Recherche de mises à jour sur le canal {channel}…',
	'update_check.is_latest': 'est déjà la dernière version du canal {channel}',
	'update_check.available': 'est disponible — version actuelle : {current} ({channel})',
	'update_check.update': 'Mettre à jour',
	'update_check.whats_new': 'Nouveautés',
	'update_check.also_available': 'Aussi disponible sur {channel} : {tag}'
};

const failures = [];
let checks = 0;
const expect = (condition, message) => {
	checks += 1;
	if (!condition) failures.push(message);
};

const locales = {};
for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
	locales[file.replace(/\.json$/, '')] = fillCatalogue(
		JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'))
	);
}
const en = locales.en;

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
		textContent: '',
		className: '',
		type: '',
		disabled: false,
		hidden: false,
		listeners: {},
		childNodes: [],
		get firstChild() {
			return this.childNodes[0] || null;
		},
		appendChild(child) {
			this.childNodes.push(child);
			return child;
		},
		removeChild(child) {
			this.childNodes = this.childNodes.filter((node) => node !== child);
			return child;
		},
		addEventListener(type, handler) {
			(this.listeners[type] = this.listeners[type] || []).push(handler);
		},
		dispatch(type) {
			for (const handler of this.listeners[type] || []) handler({ target: this });
		}
	};
}

/** Builds the document of index.html, element ids and states read from the real file. */
function makeDocument() {
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const elements = {};
	for (const match of html.matchAll(/<(\w+)([^>]*)\bid="([^"]+)"([^>]*)>/g)) {
		const el = element(match[3], match[1]);
		const attributes = match[2] + match[4];
		el.disabled = /\bdisabled\b/.test(attributes);
		el.hidden = /\bhidden\b/.test(attributes);
		elements[match[3]] = el;
	}
	const listeners = {};
	return {
		elements,
		listeners,
		body: element('body', 'body'),
		// a11y_prefs.js writes the reading preferences on the root (none here).
		documentElement: { setAttribute() {}, removeAttribute() {}, getAttribute: () => null },
		readyState: 'complete',
		addEventListener(type, handler) {
			(listeners[type] = listeners[type] || []).push(handler);
		},
		createElement: (tag) => element('', tag),
		getElementById(id) {
			return elements[id] || null;
		},
		querySelectorAll() {
			return [];
		}
	};
}

/** Loads the page into a sandbox and returns what the host sees of it. */
function loadPage(strings) {
	const posted = [];
	const logged = [];
	const document = makeDocument();
	const pageConsole = {
		log: console.log,
		warn: console.warn,
		error: (...args) => logged.push(args.join(' '))
	};
	const sandbox = { document, console: pageConsole, posted };
	sandbox.window = sandbox;
	// a11y_prefs.js listens for a storage change made by another document.
	sandbox.addEventListener = () => {};
	sandbox.window.webkit = {
		messageHandlers: { update_check_bridge: { postMessage: (payload) => posted.push(payload) } }
	};
	sandbox.__i18n_base = 'https://ergopti.updatecheck/data/locales/';
	sandbox._i18n_locale = 'en';
	sandbox.atob = (text) => Buffer.from(text, 'base64').toString('binary');
	sandbox.TextDecoder = TextDecoder;
	sandbox.fetch = () => Promise.resolve({ ok: true, json: () => Promise.resolve(strings) });
	vm.createContext(sandbox);
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const scripts = [...html.matchAll(/<script src="([^"]+)"><\/script>/g)].map((m) => m[1]);
	expect(
		scripts.length >= 5,
		`index.html loads ${scripts.length} script(s); the page needs its bridge, i18n, the channel registry and its script`
	);
	for (const rel of scripts) {
		const file = path.join(PAGE, rel);
		vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
	}
	sandbox.window.i18n_apply(strings);
	return {
		sandbox,
		posted,
		logged,
		elements: document.elements,
		body: document.body,
		listeners: document.listeners
	};
}

/** The label a key renders as, named placeholders filled. */
function label(strings, key, values) {
	return String(strings[key]).replace(/\{([a-z_]+)\}/g, (whole, name) =>
		Object.prototype.hasOwnProperty.call(values || {}, name) ? values[name] : whole
	);
}

/** The visible texts of the other-channel list, and its buttons. */
function otherLines(el) {
	return el.others.childNodes.map((item) => ({
		text: item.childNodes[0].textContent,
		button: item.childNodes[1]
	}));
}

const STABLE = en['updater.channel.main'];
const DEV = en['updater.channel.dev'];
const OTHERS = [{ channel: 'main', tag: 'v1.2.0' }];

// =============================
// =============================
// ======= 2/ The Phases =======
// =============================
// =============================

{
	const page = loadPage(en);
	const el = page.elements;
	const receive = (message) => page.sandbox.window.receiveUpdateCheck(message);
	const last = () => page.posted[page.posted.length - 1];

	expect(
		page.posted[0] === 'ready',
		`the page's first message is ${JSON.stringify(page.posted[0])}`
	);
	expect(
		el.line1.textContent === en['common.loading'],
		'the page shows it is loading before the host'
	);
	for (const id of ['btn-update', 'btn-report', 'btn-open-log', 'btn-whats-new']) {
		expect(el[id].hidden, `${id} shows before the host sent a state`);
	}
	expect(!el['btn-close'].hidden, 'Close must work before the first state');
	expect(el['btn-close'].textContent === en['common.close'], 'Close is not labelled');

	// Checking: the channel is named, nothing to act on but Close
	receive({ type: 'state', state: 'checking', channel: 'dev', current: 'v0.0.0-dev.144' });
	expect(
		el.line1.textContent === label(en, 'update_check.checking', { channel: DEV }),
		`checking reads "${el.line1.textContent}"`
	);
	expect(!el.spinner.hidden, 'checking shows no progress');
	expect(el['btn-update'].hidden && el['btn-report'].hidden, 'checking offers an action');
	expect(page.body.className === 'state-checking', 'the body does not carry the phase');

	// Up to date: the version, then that it is the channel's latest
	receive({
		type: 'state',
		state: 'up_to_date',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		others: OTHERS
	});
	expect(el.line1.textContent === 'v0.0.0-dev.144', 'up to date does not lead with the version');
	expect(
		el.line2.textContent === label(en, 'update_check.is_latest', { channel: DEV }),
		`up to date reads "${el.line2.textContent}"`
	);
	expect(el.spinner.hidden, 'the progress stays after the answer');
	expect(el['btn-update'].hidden, 'up to date offers an update');
	expect(el['btn-whats-new'].hidden, 'up to date links to release notes');
	let lines = otherLines(el);
	expect(!el.others.hidden && lines.length === 1, 'the other channel is not listed once');
	if (lines.length === 1) {
		expect(
			lines[0].text ===
				label(en, 'update_check.also_available', { channel: STABLE, tag: 'v1.2.0' }),
			`the other-channel line reads "${lines[0].text}"`
		);
		expect(
			lines[0].button.textContent === en['update_check.switch_channel'],
			'the switch button is not labelled'
		);
		lines[0].button.dispatch('click');
		expect(
			JSON.stringify(last()) === JSON.stringify({ action: 'switch_channel', channel: 'main' }),
			`the switch posts ${JSON.stringify(last())}`
		);
	}

	// Available: the release, then what is installed; Update and What's new
	receive({
		type: 'state',
		state: 'available',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		latest: 'v0.0.0-dev.150',
		others: []
	});
	expect(el.line1.textContent === 'v0.0.0-dev.150', 'a new release does not lead with its tag');
	expect(
		el.line2.textContent ===
			label(en, 'update_check.available', { current: 'v0.0.0-dev.144', channel: DEV }),
		`available reads "${el.line2.textContent}"`
	);
	expect(!el['btn-update'].hidden, 'a new release offers no Update button');
	expect(el['btn-update'].textContent === en['update_check.update'], 'Update is not labelled');
	expect(!el['btn-whats-new'].hidden, 'a new release has no What’s new link');
	expect(el.others.hidden && el.others.childNodes.length === 0, 'a stale other-channel line stays');
	expect(el['btn-report'].hidden, 'a new release offers a report');

	// A release read from the public feed is announced, not installable: no Update
	// button, and the page says why
	receive({
		type: 'state',
		state: 'available',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		latest: 'v0.0.0-dev.150',
		others: [],
		check_only: true
	});
	expect(el['btn-update'].hidden, 'a check-only release still offers the Update button');
	expect(
		el.status.textContent === en['update_check.check_only'],
		`a check-only release reads "${el.status.textContent}" instead of the reason`
	);
	receive({
		type: 'state',
		state: 'available',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		latest: 'v0.0.0-dev.150',
		others: []
	});
	expect(!el['btn-update'].hidden, 'a regular release lost its Update button');

	// Buttons send their action name only
	for (const [id, action] of [
		['btn-update', 'update'],
		['btn-whats-new', 'whats_new'],
		['btn-report', 'report'],
		['btn-open-log', 'open_log'],
		['btn-close', 'close']
	]) {
		el[id].dispatch('click');
		const sent = last();
		expect(sent && sent.action === action, `${id} did not post ${action}`);
		expect(
			sent && Object.keys(sent).length === 1,
			`${id} sends more than its action name: ${JSON.stringify(sent)}`
		);
	}

	// No release on the channel yet
	receive({
		type: 'state',
		state: 'no_release',
		channel: 'main',
		current: 'v0.0.0-dev.144',
		others: [{ channel: 'dev', tag: 'v0.0.0-dev.150' }]
	});
	expect(
		el.line2.textContent === label(en, 'updater.no_release_on_channel', { channel: STABLE }),
		`no release reads "${el.line2.textContent}"`
	);
	expect(el['btn-update'].hidden, 'a channel without release offers an update');
	lines = otherLines(el);
	expect(lines.length === 1 && lines[0].text.includes(DEV), 'the newer dev release is not listed');

	// A failure: its reason, today's log and the Report button; no switch line
	const LOG = `~/.local/state/${XDG_FOLDER}/logs/Ergoptia_2026-09-29.log`;
	receive({
		type: 'state',
		state: 'error',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'updater.no_connection',
		log_path: LOG,
		others: OTHERS
	});
	expect(el.line1.textContent === en['update_check.error_heading'], 'the failure has no heading');
	expect(el.line2.textContent === en['updater.no_connection'], 'the failure gives no reason');
	expect(
		!el.logged.hidden &&
			el.logged.textContent === label(en, 'update_check.logged_in', { path: LOG }),
		`the failure does not name today's log: "${el.logged.textContent}"`
	);
	expect(!el['btn-report'].hidden, 'the failure offers no Report button');
	expect(
		el['btn-report'].textContent === en['healthcheck.toolbar.report'],
		'Report is not the report label'
	);
	expect(!el['btn-open-log'].hidden, 'the failure cannot open its log');
	expect(el['btn-update'].hidden, 'a failure offers an update');
	expect(el.others.hidden, 'a failure lists other channels it never read');

	// A missing network is a calm notice, not an error: no Report, no log
	// (check_result.classify_failure, maintainer report 2026-12-18)
	receive({
		type: 'state',
		state: 'offline',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'update_check.offline',
		others: OTHERS
	});
	expect(
		el.line1.textContent === en['update_check.offline_heading'],
		`offline reads "${el.line1.textContent}"`
	);
	expect(el.line2.textContent === en['update_check.offline'], 'offline gives no sentence');
	expect(el['btn-report'].hidden, 'offline offers a GitHub report');
	expect(el['btn-open-log'].hidden, 'offline offers the log');
	expect(el.logged.hidden, 'offline names a log file');
	expect(el['btn-update'].hidden, 'offline offers an update');
	expect(el.others.hidden, 'offline lists other channels it never read');
	expect(el.health.hidden, 'a failure without the check record claims a last success');

	// A failed check says when one last succeeded and flags a week of failures
	// (the shared schedule's check_health, Circut-inspired)
	receive({
		type: 'state',
		state: 'offline',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'update_check.offline',
		last_success_at: 1700000000,
		stale: true
	});
	expect(!el.health.hidden, 'a week of failed checks is not shown');
	expect(/\bstale\b/.test(el.health.className), 'a week of failed checks is not flagged');
	expect(
		el.health.textContent.includes(en['update_check.stale_failures']) &&
			el.health.textContent.startsWith(en['update_check.last_success'].split('{date}')[0]),
		`the health line reads "${el.health.textContent}"`
	);
	receive({
		type: 'state',
		state: 'offline',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'update_check.offline',
		stale: true
	});
	expect(
		el.health.textContent.startsWith(en['update_check.never_succeeded']),
		`a check that never succeeded reads "${el.health.textContent}"`
	);
	receive({
		type: 'state',
		state: 'offline',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'update_check.offline',
		last_success_at: 1700000000,
		stale: false
	});
	expect(!/\bstale\b/.test(el.health.className), 'a recent success is flagged');
	expect(
		!el.health.textContent.includes(en['update_check.stale_failures']),
		'a recent success names a firewall'
	);

	// An unavailable service says to try later, without Report or log
	receive({
		type: 'state',
		state: 'unavailable',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		reason_key: 'update_check.unavailable'
	});
	expect(
		el.line1.textContent === en['update_check.unavailable_heading'],
		`unavailable reads "${el.line1.textContent}"`
	);
	expect(el.line2.textContent === en['update_check.unavailable'], 'unavailable gives no sentence');
	expect(el['btn-report'].hidden, 'an unavailable service offers a GitHub report');
	expect(el['btn-open-log'].hidden, 'an unavailable service offers the log');

	// Every reason, and every network cause, renders in full
	for (const key of [...REASON_KEYS, ...NETWORK_CAUSE_KEYS]) {
		receive({
			type: 'state',
			state: 'error',
			channel: 'dev',
			current: 'v0.0.0-dev.144',
			latest: 'v0.0.0-dev.150',
			reason_key: key,
			log_path: LOG
		});
		expect(el.line2.textContent !== key, `the reason ${key} is not translated`);
		expect(!/\{[a-z_]+\}/.test(el.line2.textContent), `the reason ${key} keeps a placeholder`);
	}

	// An unknown phase is refused, the window keeps its last answer
	const before = el.line1.textContent;
	receive({ type: 'state', state: 'installing' });
	expect(el.line1.textContent === before, 'an unknown phase replaced the answer');
	expect(
		page.logged.some((line) => line.includes('unknown state')),
		'an unknown phase is refused silently'
	);

	// Action results; AHK sends 1 for true
	receive({ type: 'action', action: 'report', ok: 1 });
	expect(
		el.status.textContent === en['notify.report_bug_body'] && /ok/.test(el.status.className),
		'a report does not say what happened'
	);
	receive({ type: 'action', action: 'open_log', ok: false });
	expect(/fail/.test(el.status.className), 'a failed action is not shown as a failure');
	receive({ type: 'action', action: 'open_log', ok: false, missing: true });
	expect(el.status.textContent === en['healthcheck.status.missing'], 'a missing log is not told');

	// The Linux bridge response reaches the same entry point
	const payload = Buffer.from(
		JSON.stringify({ type: 'state', state: 'up_to_date', channel: 'main', current: 'v1.2.0' })
	).toString('base64');
	page.sandbox.window.__hostBridgeResponse('update_check_bridge', true, payload);
	expect(el.line1.textContent === 'v1.2.0', 'the Linux bridge response is not rendered');
	page.sandbox.window.__hostBridgeResponse('another_bridge', true, payload);
}

// =====================================
// =====================================
// ======= 3/ Language and Words =======
// =====================================
// =====================================

{
	const script = fs.readFileSync(path.join(PAGE, 'script.js'), 'utf8');
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const keys = new Set(REASON_KEYS);
	for (const match of script.matchAll(/\bt\('([a-z0-9_.]+)'/g)) keys.add(match[1]);
	for (const match of html.matchAll(/data-i18n="([a-z0-9_.]+)"/g)) keys.add(match[1]);
	for (const key of Object.keys(en)) if (key.startsWith('update_check.')) keys.add(key);
	expect(keys.size >= 15, `the page asks for only ${keys.size} labels`);
	expect(Object.keys(locales).length === LOCALE_COUNT, 'the page is not checked in 21 locales');
	const placeholders = (value) => (String(value).match(/\{[a-z_]+\}/g) || []).sort().join(',');
	for (const key of keys) {
		expect(typeof en[key] === 'string' && en[key] !== '', `en lacks ${key}`);
		for (const [code, strings] of Object.entries(locales)) {
			const value = strings[key];
			expect(typeof value === 'string' && value.trim() !== '', `${code} lacks ${key}`);
			expect(
				placeholders(value) === placeholders(en[key]),
				`${code} ${key} does not carry the English placeholders`
			);
			if (code !== 'en' && key.startsWith('update_check.') && !SAME_AS_ENGLISH[code + ':' + key]) {
				expect(value !== en[key], `${code} ${key} is an English copy`);
			}
		}
	}
	for (const [key, wording] of Object.entries(FRENCH)) {
		expect(locales.fr[key] === wording, `fr ${key} is not the approved "${wording}"`);
	}

	// The French window reads as specified
	const page = loadPage(locales.fr);
	page.sandbox.window.receiveUpdateCheck({
		type: 'state',
		state: 'checking',
		channel: 'dev',
		current: 'v0.0.0-dev.144'
	});
	expect(
		page.elements.line1.textContent === 'Recherche de mises à jour sur le canal Dev…',
		`the French checking line reads "${page.elements.line1.textContent}"`
	);
}

// ============================
// ============================
// ======= 4/ Centering =======
// ============================
// ============================

{
	const css = fs.readFileSync(path.join(PAGE, 'style.css'), 'utf8');
	const blocks = css
		.replace(/\/\*[\s\S]*?\*\//g, '')
		.split('}')
		.map((block) => block.split('{'))
		.filter((parts) => parts.length === 2);
	/** The declarations of every block whose selector list names one selector. */
	const rule = (selector) => {
		const declarations = {};
		for (const [selectors, body] of blocks) {
			if (!selectors.split(',').some((name) => name.trim() === selector)) continue;
			for (const part of body.split(';')) {
				const [name, ...value] = part.split(':');
				if (name && value.length) declarations[name.trim()] = value.join(':').trim();
			}
		}
		return declarations;
	};
	const body = rule('body');
	const main = rule('main');
	const buttons = rule('.buttons');
	const others = rule('.others li');
	expect(body['text-align'] === 'center', 'the body text is not centered');
	expect(body['align-items'] === 'center', 'the body column is not centered');
	expect(
		main.display === 'flex' && main['flex-direction'] === 'column',
		'the answer is not a column'
	);
	expect(main['justify-content'] === 'center', 'the answer is not centered vertically');
	expect(main['align-items'] === 'center', 'the answer is not centered horizontally');
	expect(main['text-align'] === 'center', 'the answer text is not centered');
	expect(buttons['justify-content'] === 'center', 'the buttons are not centered');
	expect(others['justify-content'] === 'center', 'the other-channel lines are not centered');
}

// 7. The phases, the failure reasons and the action rules are declared once per
//    host: the Lua session (macOS and Linux), the Windows host and the page
//    must agree, or a host sends a reason key or a phase the page cannot show
{
	const read = (...parts) => fs.readFileSync(path.join(ROOT, ...parts), 'utf8');
	const block = (source, pattern, label) => {
		const match = source.match(pattern);
		expect(match !== null, `${label} is not found`);
		return match ? match[1] : '';
	};
	const pairs = (text, pattern) => [...text.matchAll(pattern)].map((m) => [m[1], m[2]]);
	const sorted = (values) => JSON.stringify([...values].sort());

	const lua = read(repoPaths.rel('updater'), 'engine', 'check_result.lua');
	const session = read(repoPaths.rel('updater'), 'engine', 'check_session.lua');
	const ahk = read('apps', 'ergoptia', 'windows', 'updater', 'ui', 'update_check.ahk');
	const page = read(repoPaths.rel('lab.ui'), 'update_check', 'script.js');

	const luaReasons = new Map(
		pairs(
			block(lua, /M\.REASONS\s*=\s*\{([\s\S]*?)\n\}/, 'check_result.REASONS'),
			/(\w+)\s*=\s*"([^"]+)"/g
		)
	);
	const ahkReasons = new Map(
		pairs(
			block(ahk, /global UC_REASONS := Map\(([\s\S]*?)\)\n/, 'UC_REASONS'),
			/"(\w+)",\s*"([^"]+)"/g
		)
	);
	expect(luaReasons.size >= 3 && ahkReasons.size >= 3, 'the reason tables could not be read');
	for (const [reason, key] of ahkReasons) {
		expect(
			luaReasons.get(reason) === key,
			`UC_REASONS maps '${reason}' to ${key}, check_result.REASONS to ${luaReasons.get(reason)}`
		);
	}
	// The calm notices of a missing network and an unavailable service, one
	// table per host, pinned together (maintainer report 2026-12-18)
	const luaNotices = new Map(
		pairs(
			block(lua, /M\.NOTICES\s*=\s*\{([\s\S]*?)\n\}/, 'check_result.NOTICES'),
			/(\w+)\s*=\s*"([^"]+)"/g
		)
	);
	const ahkNotices = new Map(
		pairs(block(ahk, /global UC_NOTICES := Map\(([^)]*)\)/, 'UC_NOTICES'), /"(\w+)",\s*"([^"]+)"/g)
	);
	expect(
		luaNotices.size === 2,
		`check_result.NOTICES lists ${luaNotices.size} notices, expected 2`
	);
	expect(
		sorted([...luaNotices].map((p) => p.join('='))) ===
			sorted([...ahkNotices].map((p) => p.join('='))),
		'UC_NOTICES and check_result.NOTICES differ'
	);
	expect(
		sorted([...luaReasons.values(), ...luaNotices.values()]) === sorted(REASON_KEYS),
		'REASON_KEYS must list exactly the locale keys of check_result.REASONS and NOTICES'
	);
	const luaOffline = [
		...block(lua, /local GENERIC_OFFLINE_CAUSES = \{([^}]*)\}/, 'GENERIC_OFFLINE_CAUSES').matchAll(
			/(\w+)\s*=\s*true/g
		)
	].map((m) => m[1]);
	const ahkOffline = [
		...block(
			ahk,
			/global UC_GENERIC_OFFLINE_CAUSES := Map\(([^)]*)\)/,
			'UC_GENERIC_OFFLINE_CAUSES'
		).matchAll(/"(\w+)",\s*true/g)
	].map((m) => m[1]);
	expect(
		luaOffline.length === 2 && sorted(luaOffline) === sorted(ahkOffline),
		'UC_GENERIC_OFFLINE_CAUSES and check_result GENERIC_OFFLINE_CAUSES differ'
	);

	const luaStates = [
		...block(lua, /M\.STATES\s*=\s*\{([^}]*)\}/, 'check_result.STATES').matchAll(
			/(\w+)\s*=\s*true/g
		)
	].map((m) => m[1]);
	const ahkStates = [
		...block(ahk, /global UC_ANSWER_STATES := Map\(([^)]*)\)/, 'UC_ANSWER_STATES').matchAll(
			/"(\w+)",\s*true/g
		)
	].map((m) => m[1]);
	const pageStates = [
		...block(page, /var STATES = \{([^}]*)\}/, 'the page STATES').matchAll(/(\w+):\s*true/g)
	]
		.map((m) => m[1])
		.filter((phase) => phase !== 'checking');
	expect(
		luaStates.length === 6,
		`check_result.STATES lists ${luaStates.length} phases, expected 6`
	);
	expect(
		sorted(ahkStates) === sorted(luaStates),
		'UC_ANSWER_STATES and check_result.STATES differ'
	);
	expect(
		sorted(pageStates) === sorted(luaStates),
		"the page's answer phases and check_result.STATES differ"
	);

	const luaActions = pairs(
		block(session, /local ACTIONS = \{([\s\S]*?)\n\}/, 'check_session ACTIONS'),
		/(\w+)\s*=\s*(true|"\w+")/g
	).map(([name, needs]) => `${name}:${needs === 'true' ? '' : needs.replace(/"/g, '')}`);
	const ahkActions = pairs(
		block(ahk, /global UC_PAGE_ACTIONS := Map\(([\s\S]*?)\)\n/, 'UC_PAGE_ACTIONS'),
		/"(\w+)",\s*"(\w*)"/g
	).map(([name, needs]) => `${name}:${needs}`);
	expect(
		luaActions.length === 7,
		`check_session ACTIONS lists ${luaActions.length} actions, expected 7`
	);
	expect(
		sorted(ahkActions) === sorted(luaActions),
		`UC_PAGE_ACTIONS ${sorted(ahkActions)} and check_session ACTIONS ${sorted(luaActions)} differ`
	);
}

// ===================================================
// ===================================================
// ======= 7/ Keyboard And Screen Reader (UPD) =======
// ===================================================
// ===================================================

{
	// UPD-03: Escape closed only the Windows native window; on the three
	// WebViews the page holds the focus and nothing read the key
	const page = loadPage(en);
	const keydown = page.listeners.keydown || [];
	const press = (key, defaultPrevented) => {
		const event = {
			key,
			defaultPrevented: defaultPrevented === true,
			preventDefault() {
				this.defaultPrevented = true;
			}
		};
		for (const handler of keydown) handler(event);
		return event;
	};
	page.sandbox.window.receiveUpdateCheck({
		type: 'state',
		state: 'checking',
		channel: 'dev',
		current: 'v0.0.0-dev.144'
	});
	const before = page.posted.length;
	press('Enter');
	expect(page.posted.length === before, 'a key other than Escape posts something');
	press('Escape', true);
	expect(page.posted.length === before, 'an Escape another control handled still closes');
	const escape = press('Escape');
	expect(
		page.posted.length === before + 1 &&
			JSON.stringify(page.posted[before]) === JSON.stringify({ action: 'close' }),
		`Escape posts ${JSON.stringify(page.posted.slice(before))}, not the close action`
	);
	expect(escape.defaultPrevented, 'Escape is left to the WebView after closing');

	// UPD-04: only the status line was a live region; the answer that replaces
	// « checking » was drawn but never announced
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	for (const id of ['line1', 'line2']) {
		const tag = (html.match(new RegExp(`<p[^>]*\\bid="${id}"[^>]*>`)) || [''])[0];
		expect(/\baria-live="polite"/.test(tag), `#${id} is not a polite live region: ${tag}`);
	}
}

if (failures.length) {
	console.error(
		`\x1b[31m[ERROR] update-check page: ${failures.length} failure(s) in ${checks} check(s):\x1b[0m`
	);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] update-check page: phases, other channels, actions, 21 locales and centering (${checks} checks).\x1b[0m`
);
