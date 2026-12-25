// tools/test/analyzer-comparer/movement-details.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Details of One Layout
 * DESCRIPTION:
 * Who made the detailed layout, what it lacks, its standing, its score's parts,
 * its finger, hand and row loads, on a small board and compared with none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	E,
	NBSP,
	ZWSP,
	SHY,
	say,
	metric,
	num,
	plus,
	points,
	round,
	bars,
	drawn,
	run
} = require('./movement-helpers.cjs');

/** Who made a layout, its site and its licence, opened by the host's browser. */
async function detailsCase(s) {
	const { $, openView, shown, text } = s;
	await openView('details');
	const licence = (name) => say('details.licence', { licence: name });
	const cases = [
		[
			'qwerty',
			'By Christopher Latham Sholes.',
			s.last.layouts.get('qwerty').url,
			'licence not stated',
			null
		],
		['azerty', 'From the reference collection.', '', 'licence not stated', null],
		[
			'aptv3',
			'From the oxeylyzer collection.',
			'',
			`${licence('Apache 2.0')} · layout re-encoded`,
			'https://www.apache.org/licenses/LICENSE-2.0'
		],
		['personal', '', '', '', null],
		[
			'lacking',
			'From the neo_layout collection.',
			'',
			'licence not stated · layout re-encoded',
			null
		],
		[
			'twin',
			'By Ada, Bo.',
			'https://twin.test/',
			licence('WTFPL'),
			'https://www.wtfpl.net/txt/copying/'
		]
	];
	for (const [id, credit, url, line, licenceUrl] of cases) {
		await shown(id);
		const own = s.last.of(id);
		assert.equal(text('la-details-title'), `${own.layout.name} — rank ${own.rank}`);
		assert.equal(text('la-details-credit'), credit);
		const link = $('la-details-link');
		assert.deepEqual(
			[link.hidden, link.getAttribute('href'), link.textContent],
			[url === '', url || '#', url]
		);
		assert.equal(text('la-details-licence'), line);
		assert.deepEqual(
			$('la-details-licence').children.map((a) => [
				a.localName,
				a.className,
				a.getAttribute('href'),
				a.target,
				a.rel
			]),
			licenceUrl ? [['a', '', licenceUrl, '_blank', 'noopener']] : []
		);
	}
	// Both links open through the host, which has the browser.
	s.opened.length = 0;
	$('la-details-link').click();
	$('la-details-licence').children[0].click();
	assert.deepEqual(s.opened, ['https://twin.test/', 'https://www.wtfpl.net/txt/copying/']);
}

/** What a layout cannot type, the most frequent first, an invisible one by its code. */
async function lacksCase(s) {
	const { shown, text } = s;
	await shown('qwerty');
	const lacks = s.last.of('qwerty').coverage.unsupportedChars;
	const codes = { [NBSP]: 'U+00A0', [ZWSP]: 'U+200B', [SHY]: 'U+00AD', ' ': 'U+0020' };
	const named = (chars) =>
		Object.keys(chars)
			.sort((a, b) => chars[b] - chars[a])
			.map((char) => codes[char] || char)
			.join(' ');
	assert.ok(named(lacks).includes('U+00AD') && named(lacks).includes('U+200B'));
	assert.equal(text('la-unsupported'), say('details.unsupported', { chars: named(lacks) }));
	assert.ok(' ' in s.last.of('lacking').coverage.unsupportedChars);
	await shown('lacking');
	assert.equal(
		text('la-unsupported'),
		`${say('incomplete.details', { chars: 'space z Z' })} ` +
			say('details.unsupported', { chars: named(s.last.of('lacking').coverage.unsupportedChars) })
	);
}

/** The layout's place on each measure, and what makes its score, the heaviest first. */
async function standingCase(s) {
	const { $, shown } = s;
	await shown('personal');
	const standing = E().standing(s.last.results, 'personal');
	assert.deepEqual(
		bars($('la-standing')),
		Object.entries(standing).map(([id, { beats }]) => [
			metric(id),
			say('standing.value', { beats, others: 5 }),
			round((100 * beats) / 5)
		])
	);
	const parts = Object.entries(s.last.of('personal').score.contributions).filter(
		([, v]) => v !== 0
	);
	assert.ok(parts.length < Object.keys(s.last.of('personal').score.contributions).length);
	assert.deepEqual(
		bars($('la-contributions')).map((bar) => bar.slice(0, 2)),
		parts
			.toSorted((a, b) => Math.abs(b[1]) - Math.abs(a[1]))
			.map(([id, v]) => [metric(id), points(plus(v, 1))])
	);
}

/** The travel of each finger, its load beside the ideal, the hands and the rows. */
async function loadsCase(s) {
	const { $, openView, shown } = s;
	await openView('load');
	await shown('personal');
	const own = s.last.of('personal');
	const travel = Object.entries(own.fingerDistance);
	assert.deepEqual(
		bars($('la-travel')),
		drawn(
			travel.map(([id, mm]) => [say(`finger.${id}`), mm]),
			Math.max(...travel.map(([, mm]) => mm)),
			(mm) => `${num(mm, 2)}${NBSP}mm`
		)
	);
	const shares = Object.entries(own.fingerShares);
	const top = Math.max(...shares.flatMap(([id, v]) => [v, own.idealLoad[id]]));
	assert.deepEqual(
		bars($('la-fingers')),
		shares.map(([id, value]) => [
			say(`finger.${id}`),
			`${num(value, 1)}% (Ideal load: ${num(own.idealLoad[id], 1)}%)`,
			round((100 * value) / top),
			round((100 * own.idealLoad[id]) / top)
		])
	);
	assert.deepEqual(
		bars($('la-hands-rows')),
		drawn(
			[
				['Left hand', own.hands.left],
				['Right hand', own.hands.right],
				...['number_row', 'top_row', 'home_row', 'bottom_row'].map((id) => [
					metric(id),
					own.metrics[id]
				])
			],
			100
		)
	);
}

/** A board without a number row says which keys of the layout it lacks. */
async function missingKeysCase(s) {
	const { choose, openView, shown, text } = s;
	await choose('la-corpus', 'calm');
	await openView('details');
	await shown('twin');
	await choose('la-keyboard', 'corne');
	const { missingKeys, missingRequired } = s.last.of('twin').coverage;
	assert.ok(missingKeys.includes('Digit1') && missingRequired.length === 0);
	assert.equal(
		text('la-unsupported'),
		say('details.missing_keys', { keys: missingKeys.join(' ') })
	);
	await choose('la-keyboard', 'iso');
	assert.equal(text('la-unsupported'), '');
}

/** A layout compared with none beats none of none. */
async function aloneCase(s) {
	const { $, press } = s;
	await press('la-clear');
	const label = s.all('#la-layout-list label').find((node) => node.textContent.trim() === 'Twin');
	const box = label.querySelector('input');
	box.checked = true;
	await s.fire(box, 'change');
	assert.deepEqual(
		s.last.results.map((r) => r.layout.id),
		['twin']
	);
	assert.ok(bars($('la-standing')).length > 0);
	for (const [, value, width] of bars($('la-standing')))
		assert.deepEqual([value, width], [say('standing.value', { beats: 0, others: 0 }), 0]);
}

run('details', [detailsCase, lacksCase, standingCase, loadsCase, missingKeysCase, aloneCase]);
