// tools/test/test-metrics-hands.cjs

/**
 * ==============================================================================
 * MODULE: The Typing Dashboard Names The Right Hand
 * DESCRIPTION:
 * The key table's finger identifiers are mirrored: `r_pinky` rests on the first
 * letter of the home row, under the physical left hand. The finger names allowed
 * for it, the hand balance and the « hand » column of both finger tables did not,
 * so the window told the left hand's load to the right one. The hand's letter was
 * also the French one in every language. This types on known keys and reads the
 * rendered cards.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadMetricsTypingPage } = require('./support/metrics-apps-page.cjs');

const LOCALES = path.join(repoPaths.abs('i18n'), 'data', 'locales');
// macOS key codes: 0 is the first letter key of the home row (left little
// finger), 38 the seventh (right index).
const PRESSES = { 0: { count: 90, time: 0 }, 38: { count: 10, time: 0 } };

/** Renders the finger cards in one language; returns the balance and both tables. */
function render(locale) {
	const page = loadMetricsTypingPage();
	vm.runInContext(`window._i18n_locale = '${locale}'`, page.context);
	Object.assign(
		page.context._i18n_strings,
		JSON.parse(fs.readFileSync(path.join(LOCALES, `${locale}.json`), 'utf8'))
	);
	page.context.__presses = PRESSES;
	vm.runInContext(
		'app_state.data = { kc: __presses, bg: {}, c: {} }; render_distance_kpi(); render_wellness_kpi();',
		page.context
	);
	const html = (id) => page.elements.get(id).innerHTML;
	return {
		balance: html('dist_hand_balance').replace(/\s/g, ' '),
		// Each row as « finger|hand|… », the cells' own words.
		rows: ['dist_fingers_container', 'wellness_finger_load_container'].map((id) =>
			[...html(id).matchAll(/<tr>([\s\S]*?)<\/tr>/g)]
				.map((row) =>
					[...row[1].matchAll(/<td[^>]*>([\s\S]*?)<\/td>/g)]
						.map((cell) =>
							cell[1]
								.replace(/<[^>]*>/g, '')
								.replace(/\s/g, ' ')
								.trim()
						)
						.join('|')
				)
				.filter((row) => /[19]0[.,]0 ?%/.test(row))
		)
	};
}

const french = render('fr');
assert.equal(french.balance, '90,0 % / 10,0 %', 'the left hand comes first and typed 90 of 100');
for (const rows of french.rows) {
	if (!rows.length) continue;
	assert.ok(
		rows.some((row) => row.startsWith('Auriculaire|G|90,0 %')),
		rows.join(' ; ')
	);
	assert.ok(
		rows.some((row) => row.startsWith('Index|D|10,0 %')),
		rows.join(' ; ')
	);
}
assert.ok(french.rows[1].length >= 2, 'the load table was rendered');

const english = render('en');
assert.ok(
	english.rows[1].some((row) => row.startsWith('Pinky|L|90.0%')),
	english.rows[1].join(' ; ')
);

// In every language a finger's own name ends with the letter of the hand it is on.
for (const file of fs.readdirSync(LOCALES).filter((name) => name.endsWith('.json'))) {
	const words = JSON.parse(fs.readFileSync(path.join(LOCALES, file), 'utf8'));
	const word = (key) => words[`ui_typing.finger.${key}`];
	for (const finger of ['idx', 'mid', 'ring', 'pinky', 'thumb']) {
		assert.ok(word(`l_${finger}`).endsWith(word('hand_r')), `${file}: l_${finger}`);
		assert.ok(word(`r_${finger}`).endsWith(word('hand_l')), `${file}: r_${finger}`);
	}
}

console.log('[OK] the typing dashboard gives each finger to the hand that has it');
