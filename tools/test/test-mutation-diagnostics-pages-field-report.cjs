// tools/test/test-mutation-diagnostics-pages-field-report.cjs

/**
 * ==============================================================================
 * MODULE: Field Report Window Behavior
 * DESCRIPTION:
 * Pins what the field report window (_shared/ui/field_report/script.js) shows
 * and posts: every step state and its words, the report lines under a step
 * that did not pass, the summary of the finished run, the announcements of the
 * live region, the buttons and the two ways a host's message reaches it.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { loadPage, linuxPayload } = require('./support/diagnostics-pages-dom.cjs');

const STATES = ['pending', 'running', 'pass', 'fail', 'timeout', 'skip', 'needs_person'];
const ALL_STATES = [...STATES, 'needs_typing'];

/**
 * A catalogue whose every value shows which key and arguments it got.
 * @param {string} lang A prefix that tells two languages apart.
 * @returns {object}
 */
function strings(lang) {
	const made = {
		'common.label_value': `${lang} {1}: {2}`,
		'field_report.announce': `${lang} step %s/%s %s is %s`,
		'field_report.details_all': `${lang} all %s lines`,
		'field_report.folder': `${lang} folder %s`,
		'field_report.report_file': `${lang} report %s`
	};
	for (const key of [
		'field_report.heading',
		'field_report.heading_done',
		'field_report.state.not_run',
		'field_check.all.reason.needs_collector',
		'field_check.all.reason.needs_person',
		'field_check.all.interrupted',
		'field_check.all.verdict_pass',
		'field_check.all.verdict_fail',
		'field_check.copied',
		'field_report.issue_opened',
		'field_report.action_failed',
		'open.folder.key'
	])
		made[key] = `${lang} ${key}`;
	for (const state of ALL_STATES) made[`field_report.state.${state}`] = `${lang} ${state}`;
	return made;
}

/** The page over its host, with an i18n apply that stores the catalogue. */
function page() {
	const made = loadPage('field_report', 'field_report', {
		globals: {
			i18n_apply(catalogue) {
				made.window._i18n_strings = catalogue;
			}
		}
	});
	made.send = (message) => made.window.receiveFieldReport(message);
	made.speak = (lang) => made.window.i18n_apply(strings(lang));
	made.status = () => [made.el('status').textContent, made.el('status').className];
	made.lines = () => made.el('steps').childNodes.map((item) => [item.textContent, item.className]);
	return made;
}

/** A started run of three steps and two steps not run. */
function started() {
	const made = page();
	made.speak('en');
	made.send({
		type: 'init',
		open_key: 'open.folder.key',
		steps: [{ id: 'a', title: 'Alpha' }, { id: 'b' }, { id: 'c', title: 'Gamma' }],
		not_run: [
			{ id: 'x', title: 'Xray', reason: 'needs_collector' },
			{ id: 'y', reason: 'needs_person' },
			{ id: 'z', title: 'Zulu', reason: 'mystery' }
		]
	});
	made.posted();
	return made;
}

/** The buttons' disabled states, and whether Cancel is hidden. */
function controls(made) {
	return [
		...['btn-open', 'btn-copy', 'btn-issue'].map((id) => made.el(id).disabled),
		made.el('btn-cancel').hidden
	];
}

test('before any host message the window is empty and says it is ready', () => {
	const made = loadPage('field_report', 'field_report');
	assert.deepEqual(made.posted(), ['ready']);
	assert.equal(made.el('heading').textContent, 'field_report.heading');
	assert.equal(made.el('status').textContent, '');
	assert.equal(made.el('status').className, 'status info');
	assert.equal(made.el('btn-open').textContent, '');
	assert.equal(made.el('summary').hidden, true);
	assert.deepEqual(controls(made), [true, true, true, false]);
	assert.deepEqual(made.el('steps').childNodes, []);
});

test('a page whose i18n sets no apply of its own still renders when applied', () => {
	const made = loadPage('field_report', 'field_report');
	made.window._i18n_strings = strings('fr');
	made.window.i18n_apply({});
	assert.equal(made.el('heading').textContent, 'fr field_report.heading');
});

test('each button posts its action', () => {
	const made = started();
	for (const [id, action] of [
		['btn-cancel', 'cancel'],
		['btn-open', 'open_folder'],
		['btn-copy', 'copy'],
		['btn-issue', 'issue'],
		['btn-close', 'close']
	]) {
		made.click(id);
		assert.deepEqual(made.posted(), [{ action }], id);
	}
});

test('init lists the steps with their state so far and the steps not run', () => {
	const made = page();
	made.speak('en');
	const steps = ALL_STATES.map((state) => ({ id: state, title: state.toUpperCase(), state }));
	steps.push({ id: 'new' }, { id: 'odd', state: 'weird' });
	made.send({ type: 'init', open_key: 'open.folder.key', steps });
	const shown = ALL_STATES.map((state) => [
		`${state.toUpperCase()} — en ${state}`,
		`step ${state}`
	]);
	shown.push(['new — en pending', 'step pending'], ['odd — en pending', 'step pending']);
	assert.deepEqual(made.lines(), shown);
	assert.equal(made.el('btn-open').textContent, 'en open.folder.key');
	assert.deepEqual(controls(made), [true, true, true, false]);
});

test('a step not run is named with its reason, and without one it is unknown', () => {
	const made = started();
	assert.deepEqual(made.lines().slice(3), [
		[
			'Xray — en field_report.state.not_run — en field_check.all.reason.needs_collector',
			'step not_run'
		],
		['y — en field_report.state.not_run — en field_check.all.reason.needs_person', 'step not_run'],
		['Zulu — en field_report.state.not_run', 'step not_run']
	]);
});

test('a step change is shown and announced, in red for a failure or a timeout', () => {
	const made = started();
	made.send({ type: 'step', id: 'b', state: 'running' });
	assert.equal(made.lines()[1][0], 'b — en running');
	assert.deepEqual(made.status(), ['en step 2/3 b is en running', 'status info']);
	for (const [state, kind] of [
		['fail', 'fail'],
		['timeout', 'fail'],
		['pass', 'info']
	]) {
		made.send({ type: 'step', id: 'c', state });
		assert.deepEqual(made.status(), [`en step 3/3 Gamma is en ${state}`, `status ${kind}`], state);
	}
});

test('a step can go back to waiting', () => {
	const made = started();
	made.send({ type: 'step', id: 'a', state: 'running' });
	made.send({ type: 'step', id: 'a', state: 'pending' });
	assert.equal(made.lines()[0][0], 'Alpha — en pending');
	assert.deepEqual(made.status(), ['en step 1/3 Alpha is en pending', 'status info']);
});

test('each step, and each count, is a list item of an emptied list', () => {
	const made = finished({ counts: { fail: 1 } });
	for (const id of ['steps', 'counts']) {
		assert.equal(made.el(id).textContent, '', id);
		for (const item of made.el(id).childNodes) assert.equal(item.tagName, 'LI', id);
	}
	assert.equal(made.el('steps').childNodes.length, 6);
	assert.equal(made.el('counts').childNodes.length, 1);
});

test('the announced line follows a locale that lands after the step', () => {
	const made = started();
	made.send({ type: 'step', id: 'a', state: 'fail' });
	made.speak('fr');
	assert.deepEqual(made.status(), ['fr step 1/3 Alpha is fr fail', 'status fail']);
	assert.equal(made.lines()[0][0], 'Alpha — fr fail');
});

test('a step with an unknown id or state, or before init, changes nothing', () => {
	const early = page();
	early.send({ type: 'step', id: 'a', state: 'pass' });
	assert.deepEqual(early.status(), ['', 'status info']);
	const made = started();
	const before = made.lines();
	made.send({ type: 'step', id: 'nope', state: 'pass' });
	made.send({ type: 'step', id: 'a', state: 'weird' });
	assert.deepEqual(made.lines(), before);
	assert.deepEqual(made.status(), ['', 'status info']);
});

test('a new run drops the announcement of the previous one', () => {
	const made = started();
	made.send({ type: 'step', id: 'a', state: 'fail' });
	made.send({ type: 'init', open_key: 'open.folder.key' });
	assert.deepEqual(made.status(), ['', 'status info']);
	assert.deepEqual(made.lines(), []);
});

/** A finished run with the given done fields. */
function finished(done) {
	const made = started();
	made.send({ type: 'step', id: 'a', state: 'fail' });
	made.send({ type: 'step', id: 'c', state: 'pass' });
	made.send({ type: 'done', folder: '/results', ...done });
	return made;
}

test('the finished run shows the verdict it has and says it', () => {
	const rows = [
		[{ passed: true }, 'verdict_pass', 'ok'],
		[{ passed: 1 }, 'verdict_pass', 'ok'],
		[{ passed: false }, 'verdict_fail', 'fail'],
		[{ passed: 'yes' }, 'verdict_fail', 'fail'],
		[{ interrupted: true, passed: false }, 'interrupted', 'fail'],
		[{ interrupted: 1, passed: 1 }, 'interrupted', 'ok']
	];
	for (const [done, word, kind] of rows) {
		const made = finished(done);
		const text = `en field_check.all.${word}`;
		assert.equal(made.el('verdict').textContent, text, JSON.stringify(done));
		assert.deepEqual(made.status(), [text, `status ${kind}`], JSON.stringify(done));
		assert.equal(made.el('summary').hidden, false);
		assert.equal(made.el('heading').textContent, 'en field_report.heading_done');
		assert.deepEqual(controls(made), [false, false, false, true]);
	}
});

test('the summary counts each verdict above zero, in the protocol order', () => {
	const made = finished({
		counts: {
			pending: 4,
			running: 4,
			needs_typing: '2',
			needs_person: 1,
			skip: -1,
			timeout: 0,
			fail: 3,
			pass: 5
		}
	});
	assert.deepEqual(
		made.el('counts').childNodes.map((item) => [item.textContent, item.className]),
		[
			['en en pass: 5', 'count pass'],
			['en en fail: 3', 'count fail'],
			['en en needs_person: 1', 'count needs_person'],
			['en en needs_typing: 2', 'count needs_typing']
		]
	);
	made.speak('fr');
	assert.equal(made.el('counts').childNodes.length, 4);
	assert.deepEqual(finished({}).el('counts').childNodes, []);
});

test('the summary names the results folder, and the report file when there is one', () => {
	const made = finished({ report_file: 'report.json' });
	assert.equal(made.el('folder').textContent, 'en folder /results');
	assert.equal(made.el('report-file').hidden, false);
	assert.equal(made.el('report-file').textContent, 'en report report.json');
	const without = finished({});
	assert.equal(without.el('report-file').hidden, true);
	assert.equal(without.el('report-file').textContent, '');
});

test('a done message before init, and a new run, leave no summary', () => {
	const early = page();
	early.send({ type: 'done', passed: true });
	assert.equal(early.el('summary').hidden, true);
	assert.deepEqual(early.status(), ['', 'status info']);
	const made = finished({ passed: true });
	made.send({ type: 'init', open_key: 'open.folder.key', steps: [] });
	assert.equal(made.el('summary').hidden, true);
	assert.deepEqual(controls(made), [true, true, true, false]);
});

/**
 * The lines under one step: those shown, and the disclosure of all of them.
 * @param {object} made
 * @param {number} index The step's position.
 * @returns {{shown: ?string[], more: ?object}}
 */
function details(made, index) {
	const [list, more] = made.el('steps').childNodes[index].childNodes;
	if (!list) return { shown: null, more: null };
	assert.equal(list.tagName, 'UL');
	assert.equal(list.className, 'step-details');
	return {
		shown: list.childNodes.map((item) => `${item.tagName} ${item.textContent}`),
		more: more || null
	};
}

test('a step that did not pass shows its failed lines first, two at most', () => {
	const lines = ['✅ one', '❌ two', 'note ❌ three', '[X] four', '❌ five'];
	const made = finished({ details: { a: lines, c: lines } });
	const { shown, more } = details(made, 0);
	assert.deepEqual(shown, ['LI ❌ two', 'LI [X] four']);
	assert.equal(more.tagName, 'DETAILS');
	assert.equal(more.className, 'step-more');
	assert.equal(more.childNodes[0].tagName, 'SUMMARY');
	assert.equal(more.childNodes[0].textContent, 'en all 5 lines');
	assert.deepEqual(
		more.childNodes[1].childNodes.map((item) => item.textContent),
		lines
	);
	assert.equal(details(made, 2).shown, null, 'a passed step shows none');
});

test('a single failed line shows alone, over the lines around it', () => {
	const made = finished({ details: { a: ['one', '❌ two', 'three'] } });
	assert.deepEqual(details(made, 0).shown, ['LI ❌ two']);
});

test('without a failed line the first lines show, and no disclosure for so few', () => {
	const made = finished({ details: { a: ['one', 'two'], b: ['x', 'y', 'z'] } });
	assert.deepEqual(details(made, 0), { shown: ['LI one', 'LI two'], more: null });
	const long = details(made, 1);
	assert.deepEqual(long.shown, ['LI x', 'LI y']);
	assert.notEqual(long.more, null);
});

test('a step with no report line, or a report that is not a list, shows none', () => {
	for (const done of [{ details: { a: [] } }, { details: { a: 'text' } }, { details: {} }, {}]) {
		assert.equal(details(finished(done), 0).shown, null, JSON.stringify(done));
	}
});

test('a disclosure the person opened stays open when the window renders again', () => {
	const made = finished({ details: { a: ['1', '2', '3'] } });
	assert.equal(details(made, 0).more.open, false);
	const { more } = details(made, 0);
	more.open = true;
	more.fire('toggle');
	made.speak('fr');
	assert.equal(details(made, 0).more.open, true);
	const again = details(made, 0).more;
	again.open = false;
	again.fire('toggle');
	made.speak('en');
	assert.equal(details(made, 0).more.open, false);
});

test('the result of a request is said, with its kind', () => {
	const made = started();
	for (const [message, text, kind] of [
		[{ action: 'copy', ok: true }, 'en field_check.copied', 'ok'],
		[{ action: 'issue', ok: 1 }, 'en field_report.issue_opened', 'ok'],
		[{ action: 'open_folder', ok: true }, '', 'info'],
		[{ action: 'copy', ok: false }, 'en field_report.action_failed', 'fail'],
		[{ action: 'issue' }, 'en field_report.action_failed', 'fail']
	]) {
		made.send({ type: 'action', ...message });
		assert.deepEqual(made.status(), [text, `status ${kind}`], JSON.stringify(message));
	}
});

test('a message that is no object, or of no known type, is ignored', () => {
	const made = finished({ passed: true });
	const before = [made.status(), made.lines()];
	for (const message of [null, undefined, 'init', 4, {}, { type: 'other' }]) made.send(message);
	assert.deepEqual([made.status(), made.lines()], before);
});

test('the Linux bridge answers for this window only, in both encodings', () => {
	const made = page();
	made.speak('en');
	const respond = made.window.__hostBridgeResponse;
	const init = { type: 'init', open_key: 'open.folder.key', steps: [{ id: 'é', title: 'Été ✓' }] };
	respond('update_check_bridge', false, linuxPayload(init, false));
	assert.deepEqual(made.lines(), []);
	respond('field_report', false, linuxPayload(init, false));
	assert.equal(made.lines()[0][0], 'Été ✓ — en pending');
	respond('field_report', true, linuxPayload({ type: 'step', id: 'é', state: 'pass' }, true));
	assert.equal(made.lines()[0][0], 'Été ✓ — en pass');
	respond('field_report', false, linuxPayload('{', false));
	assert.equal(made.lines()[0][0], 'Été ✓ — en pass');
});
