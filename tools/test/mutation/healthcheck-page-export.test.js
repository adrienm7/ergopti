// tools/test/mutation/healthcheck-page-export.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Export Mutation Suite
 * DESCRIPTION:
 * Pins what leaves the diagnostics page (_shared/ui/healthcheck/script.js): the
 * export request, every condition under which its answer is refused, the three
 * messages that carry the text to the host, and the day log opt-in.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { answer, loadPage, plain, snapshot } from './healthcheck-page-fixture.js';

/**
 * A page after init, with its posts drained.
 * @param {object} [fields] Snapshot fields.
 * @returns {{page: object, shown: object}}
 */
function ready(fields) {
	const page = loadPage();
	const shown = page.init(snapshot(fields));
	page.posted();
	return { page, shown };
}

/**
 * Clicks an export button and returns the request posted.
 * @param {object} page
 * @param {string} id
 * @returns {object}
 */
function request(page, id = 'btn-copy') {
	page.click(id);
	const [posted] = page.posted();
	return posted;
}

test('an export asks the host for the snapshot on screen', () => {
	const { page } = ready();
	assert.deepEqual(request(page), {
		action: 'export_snapshot',
		export_sequence: 1,
		generated_at: 'T1',
		snapshot_revision: 1,
		page_checks: { c1: { state: 'pending' } }
	});
});

test('one export runs at a time and the next one takes the next number', () => {
	const { page, shown } = ready();
	const first = request(page);
	page.click('btn-copy');
	page.click('btn-save');
	assert.deepEqual(page.posted(), []);
	page.send(answer(first, shown));
	page.posted();
	assert.equal(request(page).export_sequence, 2);
});

test('the export sequence ends at the schema bound', () => {
	const page = loadPage();
	const config = {
		capabilities: { diagnostic_collection: false },
		schema: { report: { export_sequence_max: 2 } }
	};
	page.send({ type: 'init', config, snapshot: snapshot() });
	page.click('btn-copy');
	page.click('btn-refresh');
	page.click('btn-copy');
	page.click('btn-refresh');
	page.posted();
	assert.throws(() => page.click('btn-copy'), /^Error: The export sequence is exhausted$/);
	assert.deepEqual(page.posted(), []);
});

test('invalid page observations refuse the export and say so', () => {
	const { page, shown } = ready();
	shown.diagnostic_checks = { invalid: true };
	page.click('btn-copy');
	assert.deepEqual(page.posted(), []);
	assert.equal(page.el('status').textContent, 'error invalid_page_observations');
	assert.equal(page.el('status').className, 'status fail');
	page.relabel();
	assert.equal(
		page.el('preview-text').textContent,
		'# Export refused\n\ninvalid_page_observations'
	);
});

test('copy sends the text the host shared', () => {
	const { page, shown } = ready();
	page.send(answer(request(page), shown));
	assert.deepEqual(page.posted(), [{ action: 'copy', text: 'SHARED TEXT' }]);
	assert.equal(page.el('preview-text').textContent, 'SHARED TEXT');
});

test('save names the file, report adds redacted identity fields', () => {
	const { page, shown } = ready();
	page.send(answer(request(page, 'btn-save'), shown, { ok: 1 }));
	assert.deepEqual(page.posted(), [
		{ action: 'save', text: 'SHARED TEXT', name: 'file info(linux:100)' }
	]);
	page.send(answer(request(page, 'btn-report'), shown));
	assert.deepEqual(page.posted(), [
		{
			action: 'report',
			text: 'SHARED TEXT',
			fields: { os: 'R(info(linux:100))', count: 'R(5)' }
		}
	]);
	assert.deepEqual(page.calls.redact, [
		['info(linux:100)', 'rules', 'ctx'],
		['5', 'rules', 'ctx']
	]);
});

test('the answer replaces the snapshot but keeps the page its own checks', () => {
	const { page, shown } = ready({ stale: 'x' });
	const checks = shown.diagnostic_checks;
	const reply = answer(request(page), shown);
	reply.snapshot.fresh = 'y';
	reply.snapshot.diagnostic_checks = 'hostile';
	page.send(reply);
	const rendered = page.calls.renderHtml.at(-1);
	assert.equal(rendered, shown);
	assert.equal(rendered.diagnostic_checks, checks);
	assert.equal(rendered.fresh, 'y');
	assert.equal('stale' in rendered, false);
});

test('an answer for another request, or with none pending, is ignored', () => {
	const { page, shown } = ready();
	page.send(answer({ export_sequence: 1, page_checks: {} }, shown));
	const first = request(page);
	page.send(answer({ ...first, export_sequence: 9 }, shown));
	assert.deepEqual(page.posted(), []);
	page.send(answer(first, shown));
	assert.equal(page.posted().length, 1);
	page.send(answer(first, shown));
	assert.deepEqual(page.posted(), []);
});

/**
 * Asserts that an altered answer sends nothing and ends the request.
 * @param {(reply: object, page: object) => void} alter
 * @param {string} label
 */
function refused(alter, label) {
	const { page, shown } = ready();
	const reply = answer(request(page), shown);
	alter(reply, page);
	page.posted();
	page.send(reply);
	assert.deepEqual(page.posted(), [], label);
	assert.doesNotMatch(page.el('preview-text').textContent, /SHARED TEXT/, label);
	page.click('btn-copy');
	assert.equal(page.posted().length, 1, `${label}: the next export is free to start`);
}

test('an answer that does not match its request sends nothing', () => {
	const observations = (reply) => reply.snapshot.page_check_observations;
	const cases = {
		'not ok': (r) => (r.ok = false),
		'no text': (r) => delete r.share_text,
		'a numeric text': (r) => (r.share_text = 4),
		'no snapshot': (r) => delete r.snapshot,
		'another driver': (r) => (r.snapshot.driver = 'macos'),
		'another date': (r) => (r.snapshot.generated_at = 'T2'),
		'another revision': (r) => (r.snapshot.export_revision = 2),
		'other host checks': (r) => (observations(r).results = { c2: {} }),
		'no observations': (r) => (r.snapshot.page_check_observations = null),
		'another source': (r) => (observations(r).source = 'host'),
		'another qualification': (r) => (observations(r).qualification = 'qualified'),
		'an extra key': (r) => (observations(r).extra = 1),
		'invalid host results': (r) => (observations(r).results = { invalid: true }),
		'an array envelope': (r) =>
			(r.snapshot.page_check_observations = Object.assign([], observations(r))),
		'a function envelope': (r) =>
			(r.snapshot.page_check_observations = Object.assign(() => {}, observations(r))),
		'checks that moved on': (_, page) => page.calls.starts[0].publish('c1', { state: 'ok' }),
		'a newer snapshot': (_, page) => page.send({ type: 'snapshot', snapshot: snapshot() })
	};
	for (const [label, alter] of Object.entries(cases)) refused(alter, label);
});

test('page checks that turned invalid meanwhile send nothing', () => {
	const { page, shown } = ready();
	const reply = answer(request(page), shown);
	shown.diagnostic_checks = { invalid: true };
	page.send(reply);
	assert.deepEqual(page.posted(), []);
	assert.equal(page.el('status').textContent, 'error invalid_page_observations');
});

test('a host encoder may reorder the observation keys', () => {
	const { page, shown } = ready();
	const reply = answer(request(page), shown);
	const { source, qualification, results } = reply.snapshot.page_check_observations;
	reply.snapshot.page_check_observations = { source, results, qualification };
	page.send(reply);
	assert.equal(page.posted().length, 1);
});

test('the shared text stays until something else changes the page', () => {
	const changes = {
		'a probe': [(page) => page.send({ type: 'probe', id: 'p', result: {} }), false],
		'a cancel answer': [(page) => page.action({ action: 'cancel', ok: true }), false],
		'a day log answer': [(page) => page.action({ action: 'day_log' }), false],
		'a published check': [(page) => page.calls.starts[0].publish('c1', {}), false],
		'ticking the day log': [(page) => page.check('chk-day-log', true), false],
		'unticking the day log': [(page) => page.check('chk-day-log', false), false],
		'a copy result': [(page) => page.action({ action: 'copy', ok: true }), true],
		'a string': [(page) => page.send('noise'), true],
		null: [(page) => page.send(null), true]
	};
	for (const [label, [change, kept]] of Object.entries(changes)) {
		const { page, shown } = ready();
		page.send(answer(request(page), shown));
		change(page);
		page.relabel();
		const preview = page.el('preview-text').textContent;
		if (kept) assert.equal(preview, 'SHARED TEXT', label);
		else assert.match(preview, /^SHARE \{.*"page_check_observations"/, label);
	}
});

/** A ready day log answer. */
const dayLog = {
	action: 'day_log',
	ok: true,
	state: 'ready',
	lines: 3,
	bytes: 10,
	cap_bytes: 20
};

/**
 * A page with the day log ticked and answered.
 * @param {object} [fields] Overrides of the answer.
 * @returns {{page: object, shown: object}}
 */
function withDayLog(fields) {
	const made = ready();
	made.page.check('chk-day-log', true);
	made.page.posted();
	made.page.action({ ...dayLog, ...fields });
	return made;
}

test('ticking and unticking the day log tells the host', () => {
	const { page } = ready();
	page.check('chk-day-log', true);
	assert.deepEqual(page.posted(), [{ action: 'day_log', enabled: true }]);
	assert.equal(page.el('day-log-status').textContent, 'healthcheck.day_log.preparing');
	assert.equal(page.el('day-log-preview').hidden, true);
	page.check('chk-day-log', false);
	assert.deepEqual(page.posted(), [{ action: 'day_log', enabled: false }]);
	assert.equal(page.el('day-log-status').textContent, '');
});

test('save and report carry a ready day log, copy never does', () => {
	const { page, shown } = withDayLog();
	for (const [id, carried] of [
		['btn-copy', undefined],
		['btn-save', true],
		['btn-report', true]
	]) {
		const posted = request(page, id);
		assert.equal(posted.day_log, carried, id);
		page.send(answer(posted, shown));
		assert.equal(page.posted()[0].day_log, carried, id);
	}
});

test('a day log that is not ready or no longer ticked is not carried', () => {
	const { page } = withDayLog({ state: 'empty' });
	assert.equal('day_log' in request(page, 'btn-save'), false);
	const unticked = withDayLog().page;
	unticked.el('chk-day-log').checked = false;
	assert.equal('day_log' in request(unticked, 'btn-save'), false);
});

test('save and report announce where the export went', () => {
	const said = (page, fields) => {
		page.action({ ok: true, ...fields });
		assert.equal(page.el('status').className, 'status ok');
		return page.el('status').textContent;
	};
	const plainPage = ready().page;
	assert.equal(said(plainPage, { action: 'copy' }), 'healthcheck.status.copied');
	assert.equal(said(plainPage, { action: 'save', path: '/f' }), 'saved /f');
	assert.equal(said(plainPage, { action: 'save' }), 'saved ');
	assert.equal(said(plainPage, { action: 'report' }), 'notify.report_bug_body');
	const { page, shown } = withDayLog();
	page.send(answer(request(page, 'btn-save'), shown));
	assert.equal(said(page, { action: 'save', path: '/f' }), 'healthcheck.day_log.saved');
	assert.equal(said(page, { action: 'report' }), 'healthcheck.day_log.saved');
});

test('the day log line states the size in the right unit', () => {
	const sizes = [
		[0, '0 B'],
		[1023, '1023 B'],
		[1024, '1.0 KiB'],
		[1536, '1.5 KiB'],
		[1048575, '1024.0 KiB'],
		[1048576, '1.0 MiB'],
		[1572864, '1.5 MiB']
	];
	for (const [bytes, text] of sizes) {
		const { page } = withDayLog({ bytes, cap_bytes: 2048 });
		assert.equal(
			page.el('day-log-status').textContent,
			`lines=3 size=${text} cap=2.0 KiB from=- to=-`
		);
	}
	const { page } = withDayLog({ first_time: '08:00', last_time: '09:00' });
	assert.equal(
		page.el('day-log-status').textContent,
		'lines=3 size=10 B cap=20 B from=08:00 to=09:00'
	);
});

test('a ready day log shows the host preview', () => {
	const shownText = (fields) => {
		const { page } = withDayLog(fields);
		assert.equal(page.el('day-log-preview').hidden, false);
		return page.el('day-log-preview-text').textContent;
	};
	assert.equal(
		shownText({ head: ['a', 'b'], tail: ['z'] }),
		'a\nb\nhealthcheck.day_log.omitted\nz'
	);
	assert.equal(shownText({ head: ['a'], tail: [] }), 'a');
	assert.equal(shownText({ head: 'a', tail: 'z' }), '');
});

test('each other day log verdict has its line and no preview', () => {
	const verdicts = [
		[{ state: 'too_large' }, 'size=10 B cap=20 B'],
		[{ state: 'empty' }, 'healthcheck.day_log.empty'],
		[{ state: 'missing' }, 'healthcheck.day_log.missing'],
		[{ state: 'failed' }, 'healthcheck.day_log.failed'],
		[{ state: 'surprise' }, 'healthcheck.day_log.failed'],
		[{ ok: false }, 'healthcheck.day_log.failed']
	];
	for (const [fields, line] of verdicts) {
		const { page } = withDayLog(fields);
		assert.equal(page.el('day-log-status').textContent, line, JSON.stringify(fields));
		assert.equal(page.el('day-log-preview').hidden, true);
	}
});

test('a late day log answer is dropped', () => {
	const { page } = ready();
	page.action(dayLog);
	page.el('chk-day-log').checked = true;
	page.action(dayLog);
	assert.equal(page.el('day-log-status').textContent, '');
	page.check('chk-day-log', true);
	page.el('chk-day-log').checked = false;
	page.action(dayLog);
	assert.equal(page.el('day-log-status').textContent, 'healthcheck.day_log.preparing');
});

test('every new snapshot starts without the day log', () => {
	for (const message of [
		(page) => page.init(),
		(page) => page.send({ type: 'snapshot', snapshot: snapshot() })
	]) {
		const { page } = withDayLog();
		message(page);
		assert.equal(page.el('chk-day-log').checked, false);
		assert.equal(page.el('day-log-status').textContent, '');
		assert.equal(page.el('day-log-preview').hidden, true);
		page.posted();
		assert.equal('day_log' in plain(request(page, 'btn-save')), false);
	}
});
