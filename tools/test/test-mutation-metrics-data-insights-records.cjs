// tools/test/test-mutation-metrics-data-insights-records.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Personal Records Card
 * DESCRIPTION:
 * Draws the records card of the real page over the whole manifest and reads the
 * best speed, burst, session and day, and the longest run of days typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { insightsPage, shown, card, label } = require('./support/metrics-data-insights-page.cjs');
const { TODAY } = require('./support/metrics-data-page.cjs');

const RECORDS = [
	'records_val',
	'records_burst_chars',
	'records_session',
	'records_best_day',
	'records_streak'
];

function drawn(figures) {
	const page = insightsPage(figures);
	page.run('render_records_kpi()');
	return page;
}

const days = (chars) =>
	Object.fromEntries(Object.entries(chars).map(([date, n]) => [date, { a: { chars: n } }]));

const streak = (page, n) => `${page.context._t('ui_apps.label_days')} ${n}`;

test('each record names the application or the day that set it', () => {
	const page = drawn({
		days: {
			'2026-09-01': {
				code: { chars: 500, burst_max_cpm: 410.4, burst_max_chars: 60 },
				'~mail': { chars: 400, session_longest_ms: 60000, burst_max_chars: 80 }
			},
			'2026-09-02': { code: { chars: 700, session_longest_ms: 120000, burst_max_cpm: 90 } }
		}
	});
	const chars = label(page, 'col_chars');
	assert.deepEqual(shown(page, ...RECORDS), [
		`410 ${label(page, 'unit_cpm_record')}`,
		`80 ${chars} (mail)`,
		'2 min (2 sept. 26)',
		`900 ${chars} (1 sept. 26)`,
		streak(page, 2)
	]);
	assert.equal(card(page, 'records'), 'figures');
});

test('a record ignores the period but not the selected applications', () => {
	const page = drawn({
		days: {
			'2026-01-05': { a: { chars: 5, burst_max_chars: 5 }, b: { chars: 90, burst_max_chars: 90 } }
		},
		apps: ['a'],
		start: '2026-09-01',
		end: '2026-09-02'
	});
	assert.equal(page.text('records_burst_chars'), `5 ${label(page, 'col_chars')} (a)`);
	assert.ok(page.text('records_best_day').startsWith('5 '));
});

test('the live day counts, and the system rows of the manifest do not', () => {
	const big = { chars: 9999, burst_max_chars: 9999 };
	const page = drawn({
		days: { '2026-09-06': { a: { chars: 3 }, _sys: big, _system: big }, '2026-09-05': null },
		live: { a: { chars: 7, session_longest_ms: 1000 } },
		apps: ['a', '_sys', '_system']
	});
	assert.equal(page.text('records_burst_chars'), '—');
	assert.equal(page.text('records_session'), `1 s (7 sept. 26)`);
	assert.equal(page.text('records_best_day'), `7 ${label(page, 'col_chars')} (7 sept. 26)`);
	assert.equal(page.text('records_streak'), streak(page, 2));
});

test('before any manifest the live day alone sets the records', () => {
	const page = insightsPage({ live: { a: { chars: 4 } } });
	page.context.metrics_manifest = undefined;
	page.run('render_records_kpi()');
	assert.equal(page.text('records_best_day'), `4 ${label(page, 'col_chars')} (7 sept. 26)`);
	assert.equal(TODAY, '2026-09-07');
});

test('the first of two equal records stays', () => {
	const tied = { chars: 10, burst_max_chars: 8, session_longest_ms: 2000 };
	const page = drawn({
		days: { '2026-09-01': { a: tied }, '2026-09-03': { b: tied } }
	});
	assert.ok(page.text('records_burst_chars').endsWith('(a)'));
	assert.ok(page.text('records_session').endsWith('(1 sept. 26)'));
	assert.ok(page.text('records_best_day').endsWith('(1 sept. 26)'));
});

test('the streak is the longest run of consecutive days with a keystroke', () => {
	const page = drawn({
		days: days({
			'2026-09-02': 1,
			'2026-08-31': 1,
			'2026-09-01': 1,
			'2026-09-03': 0,
			'2026-09-04': 1,
			'2026-09-05': 1,
			'2026-09-09': 1
		})
	});
	assert.equal(page.text('records_streak'), streak(page, 3));
	assert.equal(drawn({ days: days({ '2026-09-02': 1 }) }).text('records_streak'), streak(page, 1));
});

test('one record of any kind is enough to show the card', () => {
	for (const app of [{ burst_max_chars: 1 }, { session_longest_ms: 1 }, { chars: 1 }]) {
		const page = drawn({ days: { '2026-09-01': { a: app } } });
		assert.equal(card(page, 'records'), 'figures', JSON.stringify(app));
	}
	const one = { burst_max_chars: 1, session_longest_ms: 1, chars: 1 };
	const lines = shown(drawn({ days: { '2026-09-01': { a: one } } }), ...RECORDS).slice(1, 4);
	assert.ok(
		lines.every((line) => line.startsWith('1 ')),
		lines.join(' | ')
	);
});

test('without any record every line is a dash', () => {
	const page = drawn({ days: days({ '2026-09-01': 0 }) });
	assert.deepEqual(shown(page, ...RECORDS), [
		`0 ${label(page, 'unit_cpm_record')}`,
		'—',
		'—',
		'—',
		'—'
	]);
	assert.equal(card(page, 'records'), label(page, 'no_data'));
});

test('the date follows the interface language, French before it is known', () => {
	const page = insightsPage({ days: days({ '2026-09-01': 2 }) });
	page.context._i18n_locale = undefined;
	page.run('render_records_kpi()');
	assert.ok(page.text('records_best_day').endsWith('(1 sept. 26)'));
	page.context._i18n_locale = 'en-US';
	page.run('render_records_kpi()');
	assert.ok(page.text('records_best_day').endsWith('(Sep 1, 26)'));
});

test('an application name that is markup is written as text', () => {
	const page = drawn({ days: { '2026-09-01': { '<a>': { burst_max_chars: 2 } } } });
	assert.ok(page.html('records_burst_chars').includes('(&lt;a&gt;)'));
});

test('a record set on a day without a date shows a dash in its place', () => {
	const page = drawn({ days: { '': { a: { chars: 4, session_longest_ms: 1000 } } } });
	assert.equal(page.text('records_session'), '1 s (—)');
	assert.equal(page.text('records_best_day'), `4 ${label(page, 'col_chars')} (—)`);
});
