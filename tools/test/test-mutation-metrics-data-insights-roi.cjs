// tools/test/test-mutation-metrics-data-insights-roi.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Saved Typing Card
 * DESCRIPTION:
 * Draws the hotstring and AI gain card of the real page from a manifest and the
 * live day, and reads the characters and time saved in the chosen period.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { insightsPage, shown, card, label } = require('./support/metrics-data-insights-page.cjs');
const { TODAY } = require('./support/metrics-data-page.cjs');

const GAINS = ['roi_val', 'roi_time_saved', 'roi_hs_saved', 'roi_llm_saved', 'roi_llm_acc'];

/** One application day with its expansions. */
const app = {
	chars: 100,
	time: 20000,
	hs_chars: 30,
	hs_input_chars: 4,
	hs_triggers: 2,
	llm_chars: 50,
	llm_input_chars: 6,
	llm_triggers: 3,
	llm_suggested: 12
};

function drawn(figures) {
	const page = insightsPage(figures);
	page.run('render_roi_kpi()');
	return page;
}

/** The saved characters read on the card. */
const saved = (page) => Number(/^\d+/.exec(page.text('roi_val'))[0]);

test('the card adds hotstrings and AI and prices them at the typing pace', () => {
	const page = drawn({ days: { '2026-09-01': { code: app } } });
	const triggers = label(page, 'unit_triggers');
	assert.deepEqual(shown(page, ...GAINS), [
		`70 ${label(page, 'unit_chars_saved')}`,
		// 70 characters at 200 ms each.
		'14 s',
		`26 (2 ${triggers})`,
		`44 (3 ${triggers})`,
		'25,0 % (3/12)'
	]);
	assert.equal(card(page, 'roi'), 'figures');
});

test('every day and application of the period adds up, today included', () => {
	const days = {
		'2026-08-30': { code: app },
		'2026-09-01': { code: app, '~mail': app, _sys: app, _system: app },
		'2026-09-03': { code: app }
	};
	const page = drawn({ days, live: { code: app, web: app } });
	assert.equal(saved(page), 6 * 70);
	const triggers = label(page, 'unit_triggers');
	assert.equal(page.text('roi_hs_saved'), `156 (12 ${triggers})`);
	assert.equal(page.text('roi_llm_saved'), `264 (18 ${triggers})`);
	assert.equal(page.text('roi_llm_acc'), '25,0 % (18/72)');
});

test('the period keeps its first and last day, and today only when inside', () => {
	const days = {
		'2026-09-01': { a: { hs_chars: 1 } },
		'2026-09-02': { a: { hs_chars: 2 } },
		'2026-09-03': { a: { hs_chars: 4 } },
		'2026-09-04': { a: { hs_chars: 8 } }
	};
	const live = { a: { hs_chars: 100 } };
	const period = (start, end) => saved(drawn({ days, live, start, end }));
	assert.equal(period('2026-09-02', '2026-09-03'), 6);
	assert.equal(period('', ''), 115);
	assert.equal(period(TODAY, ''), 100);
	assert.equal(period('', TODAY), 115);
	assert.equal(period('', '2026-09-06'), 15);
	assert.equal(period('2026-09-08', ''), 0);
});

test('only the selected applications count', () => {
	const days = { '2026-09-01': { a: { hs_chars: 1 }, '~b': { hs_chars: 2 } } };
	const live = { a: { hs_chars: 4 }, b: { hs_chars: 8 } };
	assert.equal(saved(drawn({ days, live, apps: ['b'] })), 10);
});

test('the days listed by the page are the ones read', () => {
	const days = { '2026-09-01': { a: { hs_chars: 1 } }, '2026-09-02': { a: { hs_chars: 2 } } };
	const page = insightsPage({ days });
	page.state.manifest_dates_sorted = ['2026-09-02'];
	page.run('render_roi_kpi()');
	assert.equal(saved(page), 2);
});

test('a trigger longer than its output saves nothing and takes nothing', () => {
	const days = {
		'2026-09-01': { a: { chars: 1, time: 100, hs_chars: 2, hs_input_chars: 9, llm_chars: 1 } }
	};
	const page = drawn({ days });
	assert.equal(saved(page), 1);
	const triggers = label(page, 'unit_triggers');
	assert.equal(page.text('roi_hs_saved'), `0 (0 ${triggers})`);
	const reversed = drawn({
		days: { '2026-09-01': { a: { llm_chars: 2, llm_input_chars: 9 } } }
	});
	assert.equal(reversed.text('roi_llm_saved'), `0 (0 ${triggers})`);
});

test('with no expansion the card says so and shows no time', () => {
	const page = drawn({ days: { '2026-09-01': { a: { chars: 10, time: 1000 } } } });
	assert.equal(card(page, 'roi'), label(page, 'no_data'));
	assert.deepEqual(shown(page, 'roi_time_saved', 'roi_llm_acc'), ['—', '—']);
});

test('one expansion of either kind shows the card, one suggestion its rate', () => {
	for (const kind of ['hs_chars', 'llm_chars']) {
		const page = drawn({ days: { '2026-09-01': { a: { [kind]: 1 } } } });
		assert.equal(card(page, 'roi'), 'figures', kind);
		// No typed character to take a pace from: no time is invented.
		assert.equal(page.text('roi_time_saved'), '0 ms', kind);
	}
	const paced = drawn({ days: { '2026-09-01': { a: { chars: 1, time: 500, hs_chars: 1 } } } });
	assert.equal(paced.text('roi_time_saved'), '500 ms');
	const suggested = drawn({ days: { '2026-09-01': { a: { llm_suggested: 1 } } } });
	assert.equal(suggested.text('roi_llm_acc'), '0,0 % (0/1)');
});

test('a day without typed characters does not change the typing pace', () => {
	const days = { '2026-09-01': { a: { chars: 1, time: 500, hs_chars: 1 }, b: {} } };
	assert.equal(drawn({ days }).text('roi_time_saved'), '500 ms');
});
