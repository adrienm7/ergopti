// packages/analysis/analyzer/tests/common/unit/session/small_keyboards.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, Which Small Keyboards A Change Reaches
 * DESCRIPTION:
 * A session measures a small keyboard again only when the cells on the keys
 * it keeps change. The model's own form factors lack ever more keys, so these
 * checks take two that lack one key each, and hold the total to a layout
 * measured alone.
 *
 * WHAT IS CHECKED:
 * 1. Two keyboards that lack one of the two changed keys each are not taken
 *    for each other.
 * 2. Two keys that exchange every one of their cells have changed.
 * ==============================================================================
 */

'use strict';

const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: small_keyboards');
const formLacking = (code) => ({ label: `without ${code}`, weight: 1, missing: [code] });
const { engine } = loadAnalysis({
	change(data) {
		data.model.form_factors = { one: formLacking('Digit1'), two: formLacking('KeyA') };
	}
});
const alone = aloneWith(engine);
const layoutOf = (rows) => ({ id: 'small', rows });

/** Asserts a trial from one layout to another gives the target's own total. */
function tried(from, to, text) {
	const ngrams = engine.ngramsFromText(text);
	const session = engine.scoreSession(from, ngrams);
	assertNear(session.trial(to).total, alone(to, ngrams), 'trial');
	assertNear(session.total, alone(from, ngrams), 'current');
}

// Not in the corpus evenly: each character typed or not moves the share.
const TEXT = 'abbccccddddddddefgh';

check('a keyboard that keeps its cells says nothing of one that does not', () => {
	// Without Digit1 the characters are the same, in another order; without
	// KeyA « c » is lost and « d » won. Both see one of the two changed keys.
	tried(
		layoutOf({ Digit1: ['c', null, null, null], KeyA: ['a', 'b', null, null] }),
		layoutOf({ Digit1: ['d', null, null, null], KeyA: ['b', 'a', null, null] }),
		TEXT
	);
	// The other way round.
	tried(
		layoutOf({ KeyA: ['c', null, null, null], Digit1: ['a', 'b', null, null] }),
		layoutOf({ KeyA: ['d', null, null, null], Digit1: ['b', 'a', null, null] }),
		TEXT
	);
});

check('two keys that exchange every cell have changed', () => {
	const [first, second] = [Array.from('abcd'), Array.from('efgh')];
	tried(layoutOf({ KeyA: first, Digit1: second }), layoutOf({ KeyA: second, Digit1: first }), TEXT);
});
