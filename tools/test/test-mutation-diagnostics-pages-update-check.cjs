// tools/test/test-mutation-diagnostics-pages-update-check.cjs

/**
 * ==============================================================================
 * MODULE: Update Check Window Behavior
 * DESCRIPTION:
 * Pins what the update check window (_shared/ui/update_check/script.js) shows
 * and posts: each phase's two lines and buttons, the other channels, the
 * release notes, the withheld release, the health line of a failed check, the
 * results of its requests, Escape and the two ways a host's message reaches it.
 * The release notes renderer is a recorder, the channel registry the real one.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { loadPage, linuxPayload } = require('./support/diagnostics-pages-dom.cjs');

const SCRIPTS = ['_generated/update_channel_registry.js', 'update_channels.js'];

/** A catalogue whose every value names its key and its placeholders. */
function catalogue() {
	const made = {
		'updater.channel.main': 'Stable',
		'updater.channel.dev': 'Developer',
		'update_check.checking': 'checking {channel}',
		'update_check.is_latest': 'latest of {channel}',
		'update_check.available': 'available, {current} installed ({channel})',
		'update_check.also_available': 'also on {channel}: {tag}',
		'update_check.needs_system': '{tag} needs {requirement}',
		'update_check.last_success': 'last success {date}',
		'update_check.logged_in': 'logged in {path}',
		'updater.no_release_on_channel': 'nothing on {channel}',
		'reason.key': 'reason {channel} {tag} {current} {other} {toString}'
	};
	for (const key of [
		'common.close',
		'common.loading',
		'update_check.update',
		'update_check.whats_new',
		'update_check.open_log',
		'update_check.latest_for_system',
		'update_check.error_heading',
		'update_check.offline_heading',
		'update_check.unavailable_heading',
		'update_check.never_succeeded',
		'update_check.stale_failures',
		'update_check.check_only',
		'update_check.switch_channel',
		'healthcheck.toolbar.report',
		'healthcheck.status.missing',
		'healthcheck.status.failed',
		'notify.report_bug_body',
		'changelog_window.no_notes'
	])
		made[key] = `en ${key}`;
	return made;
}

/** The page over its host, with a recorder for the release notes pane. */
function page(options = {}) {
	const drawn = [];
	const made = loadPage('update_check', 'update_check_bridge', {
		scripts: SCRIPTS,
		globals: {
			renderReleaseNotes: (...args) => drawn.push(args),
			i18n_apply: (strings) => (made.window._i18n_strings = strings)
		}
	});
	made.drawn = drawn;
	made.send = (message) => made.window.receiveUpdateCheck(message);
	made.show = (fields) => made.send({ type: 'state', ...fields });
	made.text = (id) => made.el(id).textContent;
	made.status = () => [made.text('status'), made.el('status').className];
	made.hidden = (...ids) => ids.map((id) => made.el(id).hidden);
	made.others = () => made.el('others').childNodes;
	if (!options.untranslated) made.window.i18n_apply(catalogue());
	made.posted();
	return made;
}

const BUTTON_IDS = ['btn-update', 'btn-whats-new', 'btn-report', 'btn-open-log', 'logged'];

test('the page says it is ready and, before a state, only that it loads', () => {
	const made = loadPage('update_check', 'update_check_bridge', { scripts: SCRIPTS });
	assert.deepEqual(made.posted(), ['ready']);
	assert.equal(made.el('line1').textContent, 'common.loading');
	assert.equal(made.el('line2').textContent, '');
	assert.equal(made.document.body.className, 'state-loading');
	assert.equal(made.el('spinner').hidden, false);
	assert.equal(made.el('btn-close').textContent, 'common.close');
	assert.equal(made.el('btn-update').textContent, 'update_check.update');
	assert.equal(made.el('btn-whats-new').textContent, 'update_check.whats_new');
	assert.equal(made.el('btn-report').textContent, 'healthcheck.toolbar.report');
	assert.equal(made.el('btn-open-log').textContent, 'update_check.open_log');
	assert.equal(made.el('health').hidden, true);
	assert.equal(made.el('withheld').hidden, true);
	assert.equal(made.el('others').hidden, true);
});

test('a page whose i18n sets no apply of its own still renders when applied', () => {
	const made = loadPage('update_check', 'update_check_bridge', { scripts: SCRIPTS });
	made.window._i18n_strings = catalogue();
	made.window.i18n_apply({});
	assert.equal(made.el('btn-close').textContent, 'en common.close');
});

test('each button posts its action', () => {
	const made = page();
	for (const [id, action] of [
		['btn-update', 'update'],
		['btn-whats-new', 'whats_new'],
		['btn-report', 'report'],
		['btn-open-log', 'open_log'],
		['btn-close', 'close']
	]) {
		made.click(id);
		assert.deepEqual(made.posted(), [{ action }], id);
	}
});

test('each phase shows its two lines and its own buttons', () => {
	const base = { channel: 'dev', current: 'v1.0.0', latest: 'v1.1.0', reason_key: 'reason.key' };
	const rows = [
		['checking', 'checking Developer', '', false],
		['up_to_date', 'v1.0.0', 'latest of Developer', true],
		['available', 'v1.1.0', 'available, v1.0.0 installed (Developer)', true],
		['no_release', 'v1.0.0', 'nothing on Developer', true],
		['error', 'en update_check.error_heading', null, true],
		['offline', 'en update_check.offline_heading', null, true],
		['unavailable', 'en update_check.unavailable_heading', null, true]
	];
	const reason = 'reason Developer v1.1.0 v1.0.0 {other} {toString}';
	for (const [phase, line1, line2, spinnerHidden] of rows) {
		const made = page();
		made.show({ ...base, state: phase });
		assert.equal(made.text('line1'), line1, phase);
		assert.equal(made.text('line2'), line2 === null ? reason : line2, phase);
		assert.equal(made.document.body.className, `state-${phase}`);
		assert.equal(made.el('spinner').hidden, spinnerHidden, phase);
		const offered =
			phase === 'available'
				? [false, false, true, true, true]
				: phase === 'error'
					? [true, true, false, true, true]
					: [true, true, true, true, true];
		assert.deepEqual(made.hidden(...BUTTON_IDS), offered, phase);
	}
});

test('a state without its optional fields shows empty lines, not words for them', () => {
	const made = page();
	made.show({ state: 'up_to_date' });
	assert.equal(made.text('line1'), '');
	assert.equal(made.text('line2'), 'latest of ');
	made.show({ state: 'error', channel: 'nightly', current: 4 });
	assert.equal(made.text('line2'), '');
	made.show({ state: 'checking', channel: 'nightly' });
	assert.equal(made.text('line1'), 'checking nightly');
	made.show({ state: 'available' });
	assert.equal(made.text('line1'), '');
});

test('an error with today log names it and offers to open it', () => {
	const made = page();
	made.show({ state: 'error', log_path: '/tmp/log.txt' });
	assert.deepEqual(made.hidden('btn-open-log', 'logged', 'btn-report'), [false, false, false]);
	assert.equal(made.text('logged'), 'logged in /tmp/log.txt');
	made.show({ state: 'offline', log_path: '/tmp/log.txt' });
	assert.deepEqual(made.hidden('btn-open-log', 'logged', 'btn-report'), [true, true, true]);
});

test('a release read from the feed is announced without an Update button', () => {
	for (const flag of [true, 1]) {
		const made = page();
		made.show({ state: 'available', check_only: flag });
		assert.deepEqual(made.hidden('btn-update', 'btn-whats-new'), [true, false]);
		assert.deepEqual(made.status(), ['en update_check.check_only', 'status info']);
	}
	for (const fields of [
		{ state: 'available', check_only: 'yes' },
		{ state: 'up_to_date', check_only: true }
	]) {
		const made = page();
		made.show(fields);
		assert.deepEqual(made.status(), ['', 'status info'], JSON.stringify(fields));
	}
});

/** A failed check's health line: hidden flag, class and words. */
function health(fields, lang) {
	const made = page();
	if (lang !== undefined) made.document.documentElement.lang = lang;
	made.show(fields);
	return [made.el('health').hidden, made.el('health').className, made.text('health')];
}

test('a failed check says when a check last succeeded, or that none did', () => {
	const at = 1760000000;
	const date = (lang) =>
		new Intl.DateTimeFormat(lang, { dateStyle: 'long', timeStyle: 'short' }).format(
			new Date(at * 1000)
		);
	for (const state of ['error', 'offline', 'unavailable']) {
		assert.deepEqual(
			health({ state, last_success_at: at }, 'fr'),
			[false, 'health', `last success ${date('fr')}`],
			state
		);
	}
	assert.deepEqual(health({ state: 'error', last_success_at: at }, ''), [
		false,
		'health',
		`last success ${date(undefined)}`
	]);
	assert.deepEqual(health({ state: 'error', stale: 1 }), [
		false,
		'health stale',
		'en update_check.never_succeeded en update_check.stale_failures'
	]);
	assert.deepEqual(health({ state: 'error', last_success_at: at, stale: true }, 'en'), [
		false,
		'health stale',
		`last success ${date('en')} en update_check.stale_failures`
	]);
});

test('a check without a record, or one that did not fail, shows no health line', () => {
	const none = [true, 'health', ''];
	assert.deepEqual(health({ state: 'error' }), none);
	assert.deepEqual(health({ state: 'error', last_success_at: '1' }), none);
	assert.deepEqual(health({ state: 'up_to_date', last_success_at: 1, stale: true }), none);
	const made = page();
	made.show({ state: 'error', stale: true });
	made.show({ state: 'checking', stale: true });
	assert.deepEqual(
		[made.el('health').hidden, made.el('health').className, made.text('health')],
		none
	);
});

const WITHHELD = { tag: 'v2.0.0', name: 'macOS', minimum: '14' };

test('a release this system cannot run is named, and latest is no longer claimed', () => {
	for (const state of ['up_to_date', 'available', 'no_release']) {
		const made = page();
		made.show({ state, withheld: WITHHELD, channel: 'main' });
		assert.equal(made.el('withheld').hidden, false, state);
		assert.equal(made.text('withheld'), 'v2.0.0 needs macOS 14', state);
		if (state === 'up_to_date')
			assert.equal(made.text('line2'), 'en update_check.latest_for_system');
	}
});

test('an incomplete or misplaced withheld release is not shown', () => {
	const rows = [
		{ state: 'up_to_date', withheld: { ...WITHHELD, tag: '' } },
		{ state: 'up_to_date', withheld: { ...WITHHELD, name: 4 } },
		{ state: 'up_to_date', withheld: { tag: 'v2', name: 'macOS' } },
		{ state: 'up_to_date', withheld: 'macOS' },
		{ state: 'error', withheld: WITHHELD }
	];
	for (const fields of rows) {
		const made = page();
		made.show(fields);
		assert.equal(made.el('withheld').hidden, true, JSON.stringify(fields));
		assert.equal(made.text('withheld'), '');
	}
});

test('every other channel has a line and a button that switches to it', () => {
	const made = page();
	made.show({
		state: 'up_to_date',
		others: [
			{ channel: 'main', tag: 'v1' },
			null,
			{ channel: 'dev' },
			{ tag: 'v3' },
			{ channel: 4, tag: 'v4' },
			{ channel: 'dev', tag: 'v2' }
		]
	});
	assert.equal(made.el('others').hidden, false);
	assert.deepEqual(
		made.others().map((item) => item.childNodes[0].textContent),
		['also on Stable: v1', 'also on Developer: v2']
	);
	assert.equal(made.others()[1].childNodes[0].tagName, 'P');
	const button = made.others()[1].childNodes[1];
	assert.deepEqual(
		[made.others()[1].tagName, button.tagName, button.type, button.className, button.textContent],
		['LI', 'BUTTON', 'button', 'link', 'en update_check.switch_channel']
	);
	button.fire('click');
	assert.deepEqual(made.posted(), [{ action: 'switch_channel', channel: 'dev' }]);
});

test('the other channels are replaced, not piled up, and hidden where they do not apply', () => {
	const others = [{ channel: 'main', tag: 'v1' }];
	const made = page();
	for (const state of ['up_to_date', 'available', 'no_release']) {
		made.show({ state, others });
		assert.equal(made.others().length, 1, state);
	}
	made.show({ state: 'error', others });
	assert.equal(made.others().length, 0);
	assert.equal(made.el('others').hidden, true);
	made.show({ state: 'up_to_date', others: 'nope' });
	assert.equal(made.el('others').hidden, true);
});

const NOTES = { body: '## Changes', owner: 'o', repo: 'r' };

test('the offered release shows its notes, drawn once for the same text', () => {
	const made = page();
	made.show({ state: 'available', notes: NOTES });
	assert.equal(made.el('notes').hidden, false);
	assert.equal(made.text('empty-notes'), 'en changelog_window.no_notes');
	assert.equal(made.drawn.length, 1);
	const [target, empty, notes, open] = made.drawn[0];
	assert.equal(target, made.el('release-notes'));
	assert.equal(empty, made.el('empty-notes'));
	assert.deepEqual({ ...notes }, NOTES);
	open('https://example.org/x');
	assert.deepEqual(made.posted(), [{ action: 'open_url', url: 'https://example.org/x' }]);
	made.show({ state: 'available', notes: NOTES });
	assert.equal(made.drawn.length, 1);
	made.show({ state: 'available', notes: { body: 'other' } });
	assert.equal(made.drawn.length, 2);
	assert.deepEqual({ ...made.drawn[1][2] }, { body: 'other', owner: '', repo: '' });
});

test('notes that went away are drawn again when they come back', () => {
	const made = page();
	made.show({ state: 'available', notes: NOTES });
	made.show({ state: 'up_to_date', notes: NOTES });
	assert.equal(made.el('notes').hidden, true);
	made.show({ state: 'available', notes: NOTES });
	assert.equal(made.drawn.length, 2);
});

test('a state without usable notes shows no pane', () => {
	for (const fields of [
		{ state: 'available' },
		{ state: 'available', notes: 'text' },
		{ state: 'available', notes: { body: 4 } },
		{ state: 'no_release', notes: NOTES }
	]) {
		const made = page();
		made.show(fields);
		assert.equal(made.el('notes').hidden, true, JSON.stringify(fields));
		assert.equal(made.drawn.length, 0);
	}
});

test('the result of a request is said on the status line', () => {
	const made = page();
	for (const [message, text, kind] of [
		[{ missing: true, ok: true }, 'en healthcheck.status.missing', 'info'],
		[{ missing: 1 }, 'en healthcheck.status.missing', 'info'],
		[{ ok: false }, 'en healthcheck.status.failed', 'fail'],
		[{ action: 'open_url' }, 'en healthcheck.status.failed', 'fail'],
		[{ action: 'report', ok: 1 }, 'en notify.report_bug_body', 'ok'],
		[{ action: 'open_url', ok: true }, 'en notify.report_bug_body', 'ok'],
		[{ action: 'open_log', ok: true }, '', 'ok']
	]) {
		made.send({ type: 'action', ...message });
		assert.deepEqual(made.status(), [text, `status ${kind}`], JSON.stringify(message));
	}
});

test('a new state clears the previous result', () => {
	const made = page();
	made.send({ type: 'action', ok: false });
	made.show({ state: 'checking' });
	assert.deepEqual(made.status(), ['', 'status info']);
});

test('a message that is no object, of no known type or of no known state, changes nothing', () => {
	const made = page();
	made.show({ state: 'up_to_date', current: 'v1' });
	for (const message of [null, undefined, 'state', 3, {}, { type: 'other' }]) made.send(message);
	assert.equal(made.text('line1'), 'v1');
	assert.deepEqual(made.status(), ['', 'status info']);
	assert.deepEqual(made.logged, []);
	made.show({ state: 'surprise', current: 'v9' });
	assert.equal(made.text('line1'), 'v1');
	assert.deepEqual(made.logged, [['[update_check] unknown state:', 'surprise']]);
});

test('the Linux bridge answers for this window only', () => {
	const made = page();
	const respond = made.window.__hostBridgeResponse;
	const message = { type: 'state', state: 'up_to_date', current: 'vé' };
	respond('field_report', false, linuxPayload(message, false));
	assert.equal(made.text('line1'), 'en common.loading');
	respond('update_check_bridge', true, linuxPayload(message, true));
	assert.equal(made.text('line1'), 'vé');
	respond('update_check_bridge', false, linuxPayload('{', false));
	assert.equal(made.text('line1'), 'vé');
});

/** Presses a key on the document; returns what was posted and prevented. */
function press(made, event) {
	let prevented = false;
	for (const handler of made.document.listeners.keydown)
		handler({ preventDefault: () => (prevented = true), ...event });
	return [made.posted(), prevented];
}

test('Escape closes the window, unless a composition or another handler holds it', () => {
	const made = page();
	assert.deepEqual(press(made, { key: 'Escape' }), [[{ action: 'close' }], true]);
	for (const event of [
		{ key: 'Enter' },
		{ key: 'Escape', isComposing: true },
		{ key: 'Escape', keyCode: 229 },
		{ key: 'Escape', defaultPrevented: true }
	]) {
		assert.deepEqual(press(made, event), [[], false], JSON.stringify(event));
	}
});
