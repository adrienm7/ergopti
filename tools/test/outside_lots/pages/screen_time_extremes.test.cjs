// tools/test/outside_lots/pages/screen_time_extremes.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen Time Extremes Test
 * DESCRIPTION:
 * The least a card of the screen time page can show: one passage more, a slow hour,
 * two days, a comparison nobody asked for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { read } = require('../support/statistics_page.cjs');
const { MINUTE, open, rich } = require('../support/screen_time_cards.cjs');

test('a slow hour has a speed, and so has a millisecond', () => {
	const { context, chart } = open('cpm_by_hour_chart', 'cpm_by_category_chart');
	context.renderCpmByHourChart(rich({ by_hour: { '09': { chars: 1, time_ms: 2 * MINUTE } } }));
	assert.deepEqual(chart('cpm_by_hour_chart').points[9], ['09 h', 0.5]);
	context.renderCpmByCategoryChart(rich({ by_category: { Work: { chars: 1, time_ms: 1 } } }));
	assert.deepEqual(chart('cpm_by_category_chart').points, [['Work', MINUTE]]);
});

test('the busiest application of a side comes first, by all its passages', () => {
	const { context, html } = open('sankey_container');
	const apps = {
		Web: { switches: { Notes: 5 } },
		Mail: { switches: { Chat: 4, Web: 3 } },
		Chat: { switches: { Web: 3 } }
	};
	context.renderSankey(rich({}, apps));
	const markup = html('sankey_container');
	const names = [...markup.matchAll(/<text[^>]*>([^<]*)</g)].map(([, name]) => name);
	assert.deepEqual(names, ['Mail', 'Web', 'Chat', 'Web', 'Notes', 'Chat']);
	const between = markup
		.split('</svg>')[0]
		.replace(/<(title|text)[^>]*>[^<]*<\/\1>/g, '')
		.replace(/<[^>]*>/g, '');
	assert.equal(between, '', 'nothing is written between the drawings');
});

test('one more than one is the double, and two days are a first and a last', () => {
	const { context, elements, set } = open('compare-panel', 'compare-window', 'compare-rows');
	assert.equal(read(context.changeText(2, 1, String)), '+1 (+100 %)');
	assert.equal(context.periodText('2026-03-14', 2), '13/03/2026 – 14/03/2026');
	assert.equal(context.periodText('2026-03-14', 1), '14/03/2026');
	set({ currentCompareEnabled: false, currentPeriod: 'no such period' });
	context.renderComparator(rich({}));
	assert.equal(elements.get('compare-panel').hidden, true);
	assert.equal(elements.get('compare-rows').innerHTML, '', 'a hidden panel is not filled');
});
