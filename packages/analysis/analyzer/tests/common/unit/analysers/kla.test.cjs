// packages/analysis/analyzer/tests/common/unit/analysers/kla.test.cjs

/**
 * ==============================================================================
 * MODULE: KLA, SteveP's Fork And KLAnext
 * DESCRIPTION:
 * A brute-force typist written from the scorers' documentation types a text one
 * character at a time on a hand-written fingering, and every part the three
 * scorers give for the n-grams of that text must be the typist's.
 *
 * WHAT IS CHECKED:
 * 1. Presses, distance, finger usage, same finger and same hand of KLA.
 * 2. The Fitts penalty and imbalance of SteveP's fork.
 * 3. The weighted distance, same finger and squared same hand of KLAnext.
 * 4. A table without line breaks joins its runs through Enter in proportion.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const {
	FINGERS,
	FINGER_OF,
	ROWS,
	LAYOUT,
	CM_PER_PX,
	strokesOf,
	typeText,
	centres,
	euclid,
	klaExpected,
	klanextExpected,
	expectedFor,
	near,
	STANDARD,
	engine,
	scores
} = require('../lib/analysis_scores_typist.cjs');

const check = createChecks('analysers: kla');

// =============================
// ======= 1/ The texts ========
// =============================

const TEXTS = {
	'every finger and row': 'qazwsxedcrfvtgb yhnujmik,ol.p;/ 13580`',
	'both Shifts, released and pressed': 'aAaSsJjAJaAAjJKfF QqPp!#%*)~',
	'AltGr, Shift+AltGr and their releases': 'e€e¢E€€¶§a@A¶¢Q¢€ A_ _a',
	'Enter and Tab': 'ab\n\ncd\te\nF\n\tg',
	'repeats and same fingers': 'aaaaqqzzffrrddeeedeed  ',
	'one hand only': 'asdfgasdfgqwert',
	'alternating hands': 'fjfjdkdkslsla;a;',
	'right pinky heavy': 'pppp;;;;0000////',
	'left pinky heavy': 'qqqqaaaazzzz````',
	'rolls between thumbs': '_ _ _€ a_ ',
	'right hand': 'jklhjklnmuioyp'
};

for (const [name, text] of Object.entries(TEXTS)) {
	const tables = engine.ngramsFromText(text);
	const expected = expectedFor(text);
	for (const id of Object.keys(expected))
		check(`${id} types « ${name} » as the typist does`, () => {
			near(scores.score(id, LAYOUT, tables), expected[id], `${id} ${name}`);
		});
}

check('the texts reach both sides of every cap', () => {
	const all = Object.values(TEXTS).map((text) => expectedFor(text));
	const reaches = (id, part, test) =>
		assert.ok(
			all.some((e) => test(e[id].parts[part])),
			part
		);
	for (const part of ['same_finger_pct', 'same_hand_pct']) {
		reaches('kla', part, (v) => v === 0);
	}
	reaches('kla', 'same_hand_pct', (v) => v > 50);
	reaches('kla', 'same_finger_pct', (v) => v > 10);
	reaches('kla_stevep', 'finger_score', (v) => v > 0);
});

check('a skipped character joins its neighbours and still counts for KLAnext', () => {
	// « é » has no key: the typist skips it, KLAnext's N keeps it.
	const text = 'faérfq';
	const expected = expectedFor(text);
	for (const id of Object.keys(expected))
		near(scores.score(id, LAYOUT, engine.ngramsFromText(text)), expected[id], id);
});

check('an empty corpus types nothing', () => {
	const tables = engine.ngramsFromText('');
	const expected = expectedFor('');
	for (const id of Object.keys(expected)) near(scores.score(id, LAYOUT, tables), expected[id], id);
});

check('a distance past the cap scores nothing for distance', () => {
	const { engine: e, scores: s } = loadAnalysis({
		change: (d) => {
			d.analysers.kla.model.distance_cap_cm = 0.1;
			d.analysers.kla_stevep.model.distance_cap = 0.1;
		}
	});
	const tables = e.ngramsFromText('qpqpqp');
	assert.equal(s.score('kla', LAYOUT, tables).parts.distance_score, 0);
	assert.equal(s.score('kla_stevep', LAYOUT, tables).parts.distance_score, 0);
});

check('the three scorers of one call keep their own simulations', () => {
	const tables = engine.ngramsFromText(TEXTS['both Shifts, released and pressed']);
	const all = scores.scoreAll(LAYOUT, tables);
	for (const id of ['kla', 'kla_stevep', 'klanext'])
		assert.deepStrictEqual(all[id].official, scores.score(id, LAYOUT, tables));
});

check('a modifier on the first key of the board is pressed, held and released', () => {
	// The model moves both Shifts and AltGr to the corner key, the first one
	// KLA lists, so a scorer must not take that key for « no modifier ».
	const { engine: e, scores: s } = loadAnalysis({
		change: (d) => {
			for (const id of ['kla', 'kla_stevep', 'klanext']) {
				d.analysers[id].model.shift_keys = { left: 'Backquote', right: 'Backquote' };
				d.analysers[id].model.altgr_key = 'Backquote';
			}
		}
	});
	const rows = {
		KeyJ: ['j', 'J', 'k', null],
		KeyN: ['n', 'N', null, null],
		KeyQ: ['q', null, null, null]
	};
	const strokes = strokesOf(rows, FINGER_OF);
	for (const stroke of strokes.values()) {
		if (stroke.shift) stroke.shift = 'Backquote';
		if (stroke.altgr) stroke.altgr = 'Backquote';
	}
	const typist = { strokes, fingerOf: FINGER_OF };
	for (const text of ['J', 'k', 'JqJJnq', 'kqkkjq', 'Jkn']) {
		const expected = expectedFor(text, typist);
		for (const id of Object.keys(expected))
			near(
				s.score(id, { id: 'corner', rows }, e.ngramsFromText(text)),
				expected[id],
				`${id} ${text}`
			);
	}
});

check('a modifier on the first key still belongs to its finger', () => {
	// Shift and AltGr on the corner key are the left pinky's, which also has KeyA.
	const { engine: e, scores: s } = loadAnalysis({
		change: (d) => {
			d.analysers.kla.model.shift_keys = { left: 'Backquote', right: 'Backquote' };
			d.analysers.kla.model.altgr_key = 'Backquote';
		}
	});
	const layout = { id: 'corner', rows: { KeyA: ['a', 'A', 'æ', null] } };
	for (const char of ['A', 'æ'])
		assert.equal(s.score('kla', layout, e.ngramsFromText(char)).presses, 0, char);
});

check('a thumb the model moves off the bottom row pays its vertical move', () => {
	const fingerOf = { ...FINGER_OF, KeyN: 'rt', KeyV: 'lt' };
	const typist = { strokes: strokesOf(ROWS, fingerOf), fingerOf };
	const options = {
		profile: { fingers: { KeyN: 'rt', KeyV: 'lt' } },
		fingering: 'custom'
	};
	const text = 'nvn v jnNVv';
	near(
		scores.score('kla_stevep', LAYOUT, engine.ngramsFromText(text), options),
		expectedFor(text, typist).kla_stevep,
		'thumbs'
	);
});

// ===============================================
// ======= 2/ Tables without line breaks =========
// ===============================================

/** The character, bigram and trigram counts of words typed apart. */
function wordCounts(words) {
	const counts = { chars: {}, bigrams: {}, trigrams: {} };
	for (const word of words) {
		const tables = engine.ngramsFromText(word);
		for (const key of Object.keys(counts))
			for (const [token, n] of Object.entries(tables[key]))
				counts[key][token] = (counts[key][token] || 0) + n;
	}
	return counts;
}

/** The mean of the typist's counters over several texts. */
function meanCounters(texts, move) {
	const runs = texts.map((text) => typeText(text, { ...STANDARD, move }));
	const mean = (get) => runs.reduce((s, r) => s + get(r), 0) / runs.length;
	const perFinger = (key) => Object.fromEntries(FINGERS.map((f) => [f, mean((r) => r[key][f])]));
	return {
		presses: mean((r) => r.presses),
		distance: perFinger('distance'),
		usage: perFinger('usage'),
		sameFinger: perFinger('sameFinger'),
		sameFingerNoRepeat: mean((r) => r.sameFingerNoRepeat),
		sameHandNoRepeat: mean((r) => r.sameHandNoRepeat),
		leftAfterLeft: mean((r) => r.leftAfterLeft),
		rightAfterRight: mean((r) => r.rightAfterRight)
	};
}

check('two words of a list are joined by one Enter, half in each order', () => {
	// « in proportion »: each word's end meets either word's start, so the
	// counters are the mean of the two orders of the two words on two lines.
	const tables = wordCounts(['fq', 'jp']);
	const orders = ['fq\njp', 'jp\nfq'];
	const counters = meanCounters(orders, euclid(centres('european')));
	near(scores.score('kla', LAYOUT, tables), klaExpected(counters), 'kla');
	near(scores.score('klanext', LAYOUT, tables), klanextExpected(counters, 5), 'klanext');
});

check('a list that holds line breaks gets no Enter added', () => {
	const tables = wordCounts(['fq', 'jp']);
	tables.chars['\n'] = 1;
	const apart = typeText('fq', { ...STANDARD, move: () => 0 }).presses;
	const result = scores.score('klanext', LAYOUT, tables);
	// Two words of two presses each; the lone break has no neighbour, so it is
	// its own run and one more press.
	assert.equal(result.presses, 2 * apart + 1);
});

check('a single word gets no Enter', () => {
	const tables = wordCounts(['fqa']);
	const expected = expectedFor('fqa');
	near(scores.score('klanext', LAYOUT, tables), expected.klanext, 'klanext');
});

check('a layout that cannot type Enter joins nothing', () => {
	// The break sits on an AltGr cell of the AltGr key itself, which no finger
	// can press while holding it.
	const rows = { ...ROWS, AltRight: [null, null, '\n', null] };
	const tables = wordCounts(['fq', 'jp']);
	const result = scores.score('klanext', { id: 'no_enter', rows }, tables);
	assert.equal(result.presses, 4);
});

check('counts that loop give no run, and counts short of their pairs start none', () => {
	// « aa » twice for two « a »: every occurrence follows and precedes one.
	const loop = { chars: { a: 2 }, bigrams: { aa: 2 }, trigrams: {} };
	const looped = scores.score('klanext', LAYOUT, loop);
	assert.equal(looped.presses, 2);
	// Two characters, both presses on the home key of one finger: 0.8 cm each,
	// weight 3.67 x 1.1 for the left pinky.
	assert.ok(
		Math.abs(looped.parts.distance - (0.44 * 3.67 * 1.1 * 2 * (0.8 * 50)) / 1.9 / 2) < 1e-6
	);
	// « ab » twice with one « a » and one « b »: the missing starts of « b » and
	// ends of « a » are none, not negative ones.
	const short = { chars: { q: 1, p: 1 }, bigrams: { qp: 2 }, trigrams: {} };
	const result = scores.score('kla', LAYOUT, short);
	assert.equal(result.presses, 3);
	// Three moves to « q » or back and three to « p » or back, no « q » returned
	// less than none: q is (13, 50) from its home, p (13, 50) from its own.
	const cm = (6 * Math.hypot(13, 50) * CM_PER_PX) / 3;
	assert.ok(Math.abs(result.parts.distance_cm_per_press - cm) < 1e-6);
});
