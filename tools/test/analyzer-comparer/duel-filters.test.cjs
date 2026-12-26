// tools/test/analyzer-comparer/duel-filters.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Filters
 * DESCRIPTION:
 * The filters every figure follows, the values query and why it is refused,
 * the choices the filter lists offer and what the filter buttons say.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { name } = require('../../lib/product/products.cjs');
const { HOUSE, page$, t, copy, partial, awful, openEight, run } = require('./duel-helpers.cjs');

/** Every layout the page lists: the library and the three added. */
const all = () => page$.E.libraryLayouts().length + 3;

async function checkNow(page) {
	assert.equal(page.text('la-now-text'), 'Corpus sample');
	assert.equal(page.$('la-now-text').title, 'Corpus sample');
	assert.equal(page.text('la-now-board'), t('layout_analysis.keyboard.iso'));
	const count = all();
	assert.equal(
		page.text('la-now-layouts'),
		t('layout_analysis.answer.of', {
			k: page$.I.format(page.results.length, 0),
			n: page$.I.format(count, 0)
		})
	);
	assert.notEqual(page.text('la-now-score'), t('layout_analysis.presets.own_settings'));
}

async function checkFilters(page) {
	const ids = (test) => page.results.filter(test).map((r) => r.layout.id);
	const mark = page.of('ergol').score.mark;
	const cases = [
		['la-row-name', '  WERT ', ids((r) => r.layout.name.includes('WERT')), ''],
		['la-row-family', HOUSE, [HOUSE], ''],
		['la-row-origin', 'user', ids((r) => r.layout.id.startsWith('u_')), ''],
		['la-row-origin', 'oxeylyzer', ['colemak'], ''],
		['la-row-language', 'de', ['u_copy'], ''],
		['la-row-complete', 'yes', ids((r) => !r.incomplete), 'all'],
		['la-row-complete', 'no', ids((r) => r.incomplete), 'all'],
		['la-row-min', String(mark), ids((r) => r.score.mark >= mark), ''],
		['la-row-max', String(mark), ids((r) => r.score.mark <= mark), ''],
		['la-row-query', 'mine', ids((r) => r.layout.id.startsWith('u_')), ''],
		['la-row-query', '!complete', ids((r) => r.incomplete), ''],
		['la-row-query', `complete & mark > ${mark}`, [HOUSE], ''],
		['la-row-query', 'sfb > 20', ids((r) => r.metrics.sfb > 20), '']
	];
	for (const [field, value, expected, reset] of cases) {
		assert.ok(expected.length > 0 && expected.length < page.results.length, `${field} ${value}`);
		await page.choose(field, value);
		assert.deepEqual(page.shownIds(), expected, `${field} ${value}`);
		assert.equal(page.text('la-row-query-status'), '');
		assert.equal(
			page.text('la-table-count'),
			t('layout_analysis.table.count', { shown: expected.length, total: page.results.length })
		);
		assert.equal(
			page.text('la-now-layouts'),
			t('layout_analysis.answer.of', { k: String(expected.length), n: page$.I.format(all(), 0) }),
			field
		);
		await page.choose(field, reset);
		assert.equal(page.chartRows().length, page.results.length);
	}
}

async function checkQueryRefusals(page) {
	const names = { numbers: ['mark', ...Object.keys(page$.E.METRICS)], flags: ['complete', 'mine'] };
	const codes = new Set();
	for (const query of ['mine )', 'zzz', 'sfb <', 'sfb', 'mine > 1', '(mine', 'mine &']) {
		let refusal = null;
		try {
			page$.E.compileQuery(query, names);
		} catch (error) {
			refusal = error;
		}
		assert.ok(refusal, query);
		codes.add(refusal.code);
		await page.choose('la-row-query', query);
		const reason = t(`layout_analysis.filter.${refusal.code}`, {
			at: refusal.at + 1,
			token: refusal.token
		});
		assert.equal(
			page.text('la-row-query-status'),
			t('layout_analysis.filter.query_invalid', { reason }),
			query
		);
		// A query that does not read filters nothing.
		assert.equal(page.chartRows().length, page.results.length, query);
	}
	assert.equal(codes.size, 7);
	await page.choose('la-row-query', '');
}

/** The choices the filters offer, on the table's sheet and the layout list's. */
function checkFacets(page) {
	const items = Array.from(page.all('#la-query-names li'), (li) => [
		li.querySelector('code').textContent,
		li.textContent
	]);
	const described = [
		['mark', t('layout_analysis.filter.query_name_mark')],
		['complete', t('layout_analysis.filter.query_name_complete')],
		['mine', t('layout_analysis.filter.query_name_mine')],
		...Object.keys(page$.E.METRICS).map((id) => [id, t(`layout_analysis.metric.${id}`)])
	];
	assert.deepEqual(
		items,
		described.map(([id, text]) => [id, `${id} ${text}`])
	);

	const families = page.values('la-row-family');
	assert.deepEqual(families.slice(0, 1), ['']);
	assert.equal(page.labels('la-row-family')[0], t('layout_analysis.table.family_all'));
	assert.deepEqual(families.slice(1), Array.from(new Set(families.slice(1))).sort());
	const familyName = (id) => page.labels('la-row-family')[families.indexOf(id)];
	assert.equal(familyName(HOUSE), name('layout', 'display'));
	assert.equal(familyName('bepo'), 'bépo');

	const listed = page$.E.libraryLayouts().concat(
		[copy(), partial(), awful()].map((l) => ({
			...l,
			origin: 'user'
		}))
	);
	const facet = (ids, label, everyLabel, valueOf) => {
		const values = page.values(ids);
		const labels = page.labels(ids);
		assert.equal(values[0], '');
		assert.equal(labels[0], everyLabel);
		const found = listed.map(valueOf).filter(Boolean);
		assert.deepEqual(values.slice(1).sort(), Array.from(new Set(found)).sort());
		const count = (value) => found.filter((v) => v === value).length;
		for (let i = 2; i < values.length; i++) {
			const [before, after] = [count(values[i - 1]), count(values[i])];
			assert.ok(before >= after, `${ids}: the most frequent first`);
			if (before === after)
				assert.ok(labels[i - 1].localeCompare(labels[i]) < 0, `${ids}: then by name`);
		}
		label(values, labels);
	};
	for (const select of ['la-row-origin', 'la-pick-origin'])
		facet(
			select,
			(values, labels) => {
				assert.equal(labels[values.indexOf('user')], t('layout_analysis.filter.origin_user'));
			},
			t('layout_analysis.filter.origin_all'),
			(l) => (l.origin === 'library' ? l.source : l.origin)
		);
	for (const select of ['la-row-language', 'la-pick-language'])
		facet(
			select,
			(values, labels) => assert.equal(labels[values.indexOf('de')], 'German'),
			t('layout_analysis.filter.language_all'),
			(l) => l.language
		);
}

run('comparer filters', async () => {
	const page = await openEight([]);
	await checkNow(page);
	await checkFilters(page);
	await checkQueryRefusals(page);
	checkFacets(page);
});
