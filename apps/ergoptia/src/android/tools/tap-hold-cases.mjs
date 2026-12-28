/**
 * ==============================================================================
 * MODULE: Tap-Hold Cases For Java
 * DESCRIPTION:
 * Writes the sequences of keys the Java tap-hold engine must answer as the browser
 * engine does, event for event: every shared decision vector with the strokes it
 * expects, then random sequences over random bindings. TapHoldTest.java replays them.
 *
 * FEATURES & RATIONALE:
 * 1. The shared vectors say what is right; the random sequences find where a port
 *    differs in a corner no vector names. Their seed is fixed: a red is the same again.
 * 2. The sequences are those of hands: a key goes up only after it went down, and the
 *    time runs forward, across every threshold.
 * ==============================================================================
 */

import fs from 'node:fs';
import repoPaths from '#paths';

const packaged = (...parts) => repoPaths.abs('tap_hold.package', ...parts);
const { TAP_HOLD_DATA } = await import(packaged('src', 'web', 'index.js'));
const { answeredLines, randomSequences } = await import(
	packaged('tests', 'web', 'unit', 'engine_cases.js')
);

const SEQUENCES = 4000;

/** The vectors of the tap dances and of the home row, which the computers replay too. */
export function machineVectors(folder) {
	const files = {
		'tap-dance.json': packaged('tests', 'common', 'unit', 'tap_dance', 'vectors.json'),
		'home-row.json': repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'home_row', 'vectors.json')
	};
	for (const [name, file] of Object.entries(files)) fs.copyFileSync(file, `${folder}/${name}`);
}

/** Every case, one line of JSON each. */
export function tapHoldCases(file) {
	const corpus = packaged('tests', 'common', 'unit', 'tap_hold', 'decision_vectors.json');
	const shared = JSON.parse(fs.readFileSync(corpus, 'utf8')).vectors.map((vector) => ({
		id: vector.id,
		bindings: vector.bindings,
		lone: vector.lone_tap_max_ms ?? 0,
		timeout: TAP_HOLD_DATA.timings.one_shot_timeout_ms,
		events: vector.events,
		strokes: (vector.divergences?.linux ?? vector.expected).strokes
	}));
	const all = [...shared, ...randomSequences(SEQUENCES)];
	fs.writeFileSync(file, answeredLines(all));
	return all.length;
}
