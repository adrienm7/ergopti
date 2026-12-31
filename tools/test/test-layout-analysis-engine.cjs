// tools/test/test-layout-analysis-engine.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Engine Gate
 * DESCRIPTION:
 * common/ui/layout_analysis/analysis_engine.js measures a layout on n-gram
 * counts for the site's /studio page and the app's Ergopti Studio. This gate
 * holds it to the definitions of packages/analysis/analyzer/docs/layout-analysis.md.
 *
 * WHAT IS CHECKED:
 * 1. Metrics: every reference vector of
 *    common/tests/corpus/layout_analysis/metric_vectors.json gives the value
 *    computed by hand from its definition, and the per-key heatmap data blames
 *    the keys of each event.
 * 2. Exact keystrokes: the key n-grams rebuilt from character n-gram tables
 *    equal those counted on the expanded key stream of the text itself.
 * 3. Score: each contribution is sign × weight × value, the total their sum,
 *    weights override the defaults without changing them, rescoring re-ranks
 *    without re-analysis, and an unknown or invalid weight throws. The ideal
 *    finger load keeps index ≥ middle ≥ ring ≥ pinky with pinkies under 8 %,
 *    an edited one is the one measured, and an invalid one throws.
 * 4. Library: about a hundred layouts with unique ids, every registry layout
 *    with its dead keys, and the reference QWERTY as its source says.
 * 5. Incremental score: scoreSession gives the full analysis's score after
 *    random swaps of any cells and dead-key rules (a property test) on
 *    layouts with one way per character and with several (Ergo-L, Ergopti,
 *    bépo: the incremental context plan and walk), compiles each trial's
 *    layout in part to exactly the ways a whole compile gives (dead-key
 *    tables shared or copied), plans it from the current plan to exactly
 *    the counts per way a plan from nothing gives, keeps a trial only once
 *    committed (an earlier trial too, after a later one replaced its plan),
 *    writes its compile into spare maps rather than copies (the committed
 *    layout's maps left as a whole compile gives them), writes no
 *    weak-table entry on repeated letter swaps (a joined way's time sits
 *    on the way), and refuses a layout on another board.
 * 6. Ways of typing: in context the cheaper copy of a character (« a. »,
 *    « b. »), direct, AltGr or dead key by their documented costs, a
 *    two-character output only when cheaper than its two taps, one way per
 *    character exactly as the fixed path, and the best path never above the
 *    fixed one (seeded random layouts).
 * 7. Bonuses: distinct characters and the capped coverage bonus, which never
 *    outweighs worse SFBs; each simplicity rule passing and failing.
 * 8. Speed: analysing the whole library on a 2.5 MB corpus, from prepared
 *    tables, costs at most SPEED_WALKS_BOUND reference walks of the same table
 *    (tools/test/lib/table-walk-speed.cjs), timed in the same process.
 * 9. Golden: every metric of every library layout on both French corpora (the
 *    speed corpus and the built-in Don Quichotte table) equals the reference
 *    values of library_golden.json, recorded before the engine's speed-ups,
 *    and every layout with a thumb letter on the ErgoDox (its thumb keys):
 *    an optimisation of the walks must not move any metric. A deliberate
 *    change of a definition, layout or corpus records them again with
 *    `node tools/test/test-layout-analysis-engine.cjs --update-golden`.
 * 10. Incomplete layouts: a layout that cannot type the space or one of the 26
 *    letters in either case (each case on its own) is flagged with what it
 *    lacks and ranked after every complete layout, whatever its score, also
 *    after a re-score; QWERTY (US) and Colemak on a French corpus stay
 *    complete, their accents only unsupported.
 * 11. Whole French layouts type French: Optimot, BvoFRak and the Spanish
 *    QWERTY with their dead keys.
 * 12. Official layouts: the keys, levels and dead-key results of the layouts
 *    re-encoded from their official files (Ergo-L's 1DK, Optimot 1.8.0, the
 *    Neo family, QWERTZ, the Spanish layouts, Engram-es), and their language's
 *    text typed in full.
 * 13. Similarity: a layout and its copy are 100 % alike; one swap of two keys
 *    moves exactly their characters, by occurrences (weighted) and by
 *    distinct characters, and keeps them alike on finger and row when both
 *    keys share them; moving « e » weighs far more than moving a rare letter;
 *    a moved dead key moves the characters behind it, a level change moves
 *    its character; the measure is symmetric and refuses a corpus of spaces.
 * 14. Collections: the library never holds fewer layouts than at its last
 *    import, each entry names its source (with a commit, version or date) and
 *    file, each layout of an author's own collection has a checked credit,
 *    key cells read in each collection's official files, and the reasons a
 *    file is left out; the thumb keys of the thumb-letter layouts as their
 *    Hands Down, KLAnext and cyanophage files state them, never with the
 *    shared space bar besides.
 * 15. « Typed via » (typingRows): a way's keys read as the boards show them,
 *    a dead key as its bare accent from the shared key legend and the space as
 *    « ␣ », never a dead state's id (« [s1_circumflex] »); without the legend
 *    loaded the rows refuse instead of falling back to the ids.
 * 16. Ideas from the other analysers: sfb_distance, pinky_ring, the floors
 *    and the reference layout of the relative view, weighed by hand.
 * 16b. Graded costs: each grade of an SFB's rows, a row jump's fingers and
 *    rows and the travel's finger weighed by hand, the maintainer's order of
 *    badness, the alternation switch; same-hand runs (« vacances » on
 *    Ergo-L against Ergopti, the run scale worked by hand and its closed
 *    form against the series); the flat grades give the single weights'
 *    score to the last bit; rescore, scoreSession, the keys' costs, the word
 *    efforts and the pair matrix read them; the typing choice reads the
 *    default ones.
 * 17. Thumb keys: two different keys of one thumb are an SFB with its travel
 *    (analyse and scoreSession alike), two thumbs none; a thumb letter's pairs
 *    and trigrams with the fingers count, the space's do not; the shared bar
 *    is the left thumb's; a rest key costs no travel and KanaMode is reached
 *    from the nearest rest; ISO and ANSI have no thumb key (a thumb letter is
 *    missing there), JIS has them on its thumbs; the left thumb types on one
 *    key (its space's, else the one it rests on): a second is missing, and the
 *    ErgoDox's other left thumb keys (idle_thumb_keys) type nothing.
 * 18. A layout's own levels: every four-level library layout declared again
 *    with an empty fifth level measures exactly as before; Neo's Mod3 and
 *    Mod4 type their characters and press their own keys (the other hand's,
 *    AltGr where ANSI has no key right of left Shift), a level whose key the
 *    board lacks types nothing, the pages write « Mod4+ », a score session
 *    keeps its levels, and malformed levels are refused.
 * 19. Optional keys: Tab, Enter and the right Control are on a layout's
 *    board only when it types on one (ISO Enter on its lower part), Caps Lock
 *    is typed on by a layout holding no level there; KLA's TypeMatrix,
 *    BvoFRak (ANSI), Arensito and AOEYK type their characters there.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { spawnSync } = require('child_process');
const { REPO_ROOT, shared } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { relativeSpeed, tableWalk } = require('./lib/table-walk-speed.cjs');
const { reportMeasured } = require('./lib/bound-measurements.cjs');

const DATA_PATH = shared('ui', 'layout_analysis', '_generated', 'analysis_data.js');
const ENGINE_PATH = shared('ui', 'layout_analysis', 'analysis_engine.js');
// The shared key legend, which every page loads before the engine.
const LEGEND_PATH = shared('ui', '_generated', 'key_legend.js');
const VECTORS_PATH = shared('tests', 'corpus', 'layout_analysis', 'metric_vectors.json');
const GOLDEN_PATH = shared('tests', 'corpus', 'layout_analysis', 'library_golden.json');
const DON_QUICHOTTE_PATH = shared(
	'ui',
	'layout_analysis',
	'_generated',
	'corpus_fr_don_quichotte.js'
);
const UPDATE_GOLDEN = process.argv.includes('--update-golden');
const REGISTRY_INDEX = repoPaths.abs('layouts.registry', 'index.json');
const SPEED_CORPUS = repoPaths.abs(
	'corpus.languages',
	'french',
	'original',
	'corpus_nemolivier.txt'
);

// Floors: an empty library or vector file must not read as a pass.
const MIN_VECTORS = 20;
const MIN_LIBRARY = 100;
// The layouts the library held at its last import: it may only grow.
const LIBRARY_COUNT = 811;
// The collections imported from their authors' own files: each of their
// layouts is credited from the author's page (layout_credits.json).
const CREDITED_SOURCES = [
	'handsdown',
	'ergol_repo',
	'erglace_cmoinard',
	'erglace_lysquid',
	'erglace_ng_cyxae',
	'ergaie_macdamien',
	'colemak_french_touch',
	'ergopti_kalamine'
];
// The French layouts of tools/build/imports/import-kalamine-layouts.cjs (Kazerty, an
// AZERTY, is checked with AZERTY's punctuation elsewhere).
const KALAMINE_FRENCH = [
	'bepolar',
	'colemak_french_touch',
	'erglace',
	'beopy_1dfh',
	'beopy',
	'ergaie',
	'erglace_jf',
	'erglace_nuke',
	'erglace_jf_0_6_17',
	'erglace_jf_0_6_14',
	'erglace_jf_0_6_13',
	'erglace_0_1',
	'erglace_ng',
	'erglace_ng_hummingbird',
	'ergaie_miroir',
	'ergol_0_7',
	'ergol_0_5',
	'ergol_0_4',
	'ergol_0_2',
	'ergol_0_1',
	'optergol',
	'ergopti_2_1_2_1dk',
	'hypertexte_1dfh',
	'ergopti_2_0_0_1dk',
	'ergopti_2_0_0',
	'ergopti_1_1_3'
];
// Analysing the library costs about 30 reference walks of its table: the
// engine plans each character's way and adds every metric's counters where the
// walk reads one key per character. Measured 2026-12-13 from the MEASURED
// line: 24.4 to 26.7 in the Shared ui lane of seven CI runs (49034142789 to
// 49072900948), and 32.3 at least on the maintainer's 8-thread Windows PC
// (minimum of seven runs; it never fell below 40 % load, other agents were
// running). The bound is twice the highest, 32.3: an engine twice as slow fails.
const SPEED_WALKS_BOUND = 65;
// Layouts per timed chunk, and the rounds the chunks run at most.
const SPEED_CHUNK = 10;
const SPEED_ROUNDS = 3;
const TOLERANCE = 1e-6;
// The golden metrics are compared to this relative gap: the values are
// bit-identical on the machines measured; the margin only covers another
// platform's last-bit rounding of Math.hypot (the key distances).
const GOLDEN_TOLERANCE = 1e-12;

const errors = [];
const check = (condition, message) => {
	if (!condition) errors.push(message);
};
const near = (a, b) => Math.abs(a - b) <= TOLERANCE * Math.max(1, Math.abs(b));
// The row_jump grades: its fingers, then its rows (a cell's part is named
// « <fingers>_<rows> »).
const ROW_JUMP_FINGERS = ['adjacent', 'one_apart', 'index_pinky'];
const ROW_JUMP_ROWS = ['one_row', 'two_rows'];
// A metric's value as the score weighs it, worked from analyse()'s parts: an
// SFB's rows and the travel's fingers each times their grade, a row jump's
// cells times its finger grade and its row grade, the alternation only when
// rewarded, hand_run as analyse() measured it, any other metric itself.
const weighed = (r, metric, grades) => {
	const table = (grades || E.defaultGrades())[metric];
	const parts = r.parts[metric];
	switch (metric) {
		case 'sfb':
		case 'distance':
			return Object.keys(table).reduce((sum, grade) => sum + table[grade] * parts[grade], 0);
		case 'row_jump':
			return ROW_JUMP_FINGERS.reduce(
				(sum, f) =>
					sum +
					ROW_JUMP_ROWS.reduce((s, row) => s + table[f] * table[row] * parts[`${f}_${row}`], 0),
				0
			);
		case 'alternation':
			return table.rewarded ? r.metrics.alternation : 0;
		default:
			return r.metrics[metric];
	}
};

const sandbox = {};
vm.createContext(sandbox);
for (const file of [LEGEND_PATH, DATA_PATH, ENGINE_PATH])
	vm.runInContext(fs.readFileSync(file, 'utf8'), sandbox, { filename: file });
const E = vm.runInContext('LAYOUT_ANALYSIS', sandbox);
const library = E.libraryLayouts();
const byId = new Map(library.map((layout) => [layout.id, layout]));

// ==========================
// ======= 1/ Metrics =======
// ==========================

const vectors = JSON.parse(fs.readFileSync(VECTORS_PATH, 'utf8')).vectors;
check(vectors.length >= MIN_VECTORS, `only ${vectors.length} metric vectors`);
let compared = 0;
for (const vector of vectors) {
	const layout = byId.get(vector.layout);
	check(layout, `${vector.name}: no layout ${vector.layout}`);
	if (!layout) continue;
	const result = E.measure(layout, E.ngramsFromText(vector.text), { keyboard: vector.keyboard });
	for (const [metric, expected] of Object.entries(vector.expect)) {
		check(metric in E.METRICS, `${vector.name}: unknown metric ${metric}`);
		const got = result.metrics[metric];
		check(near(got, expected), `${vector.name}: ${metric} = ${got}, expected ${expected}`);
		compared++;
	}
}

// The heatmap's per-key data: both keys of an SFB carry it, each names the other.
const heat = E.analyse(byId.get('qwerty'), E.ngramsFromText('ed'), { keyboard: 'iso' }).keys;
check(heat.KeyE.sfb === 100 && heat.KeyD.sfb === 100, 'keys: both keys of "ed" carry the SFB');
check(heat.KeyE.worst.sfb[0][0][0] === 'KeyD', 'keys: KeyE names KeyD as its SFB partner');
check(heat.KeyF.sfb === 0 && heat.KeyE.presses === 50, 'keys: other keys carry nothing');

// Finger shares beside their ideal load, worked by hand: « asdf » on QWERTY is
// one press on each left finger, so each holds 25 % of the non-thumb presses
// and the right hand none. Against the default ideal (6.5, 11.5, 15.5, 16.5 %
// per hand), the gaps are 18.5 + 13.5 + 9.5 + 8.5 on the left and 50 on the
// right: finger_imbalance is half of 100, 50 %.
{
	const result = E.measure(byId.get('qwerty'), E.ngramsFromText('asdf'), { keyboard: 'iso' });
	const expected = { lp: 25, lr: 25, lm: 25, li: 25, ri: 0, rm: 0, rr: 0, rp: 0 };
	check(
		JSON.stringify(Object.keys(result.fingerShares).sort()) ===
			JSON.stringify(Object.keys(expected).sort()),
		`fingerShares: fingers ${Object.keys(result.fingerShares).join(' ')}`
	);
	for (const [id, share] of Object.entries(expected))
		check(near(result.fingerShares[id], share), `fingerShares: ${id} = ${result.fingerShares[id]}`);
	check(
		JSON.stringify(result.idealLoad) === JSON.stringify(E.defaultIdealLoad()),
		'fingerShares: the result names the default ideal load it was measured against'
	);
	check(
		near(result.metrics.finger_imbalance, 50),
		`fingerShares: finger_imbalance = ${result.metrics.finger_imbalance}, expected 50`
	);
}

// diff, worked by hand: « ed » is an SFB on QWERTY (E and D, left middle) and a
// hand change on Dvorak (E on KeyD, D on KeyH): QWERTY is worse by 100 points
// of SFB, hand_change is shown but not scored, and the score delta is the
// difference of the two totals.
{
	const tables = E.ngramsFromText('ed');
	const qwerty = E.analyse(byId.get('qwerty'), tables, { keyboard: 'iso' });
	const dvorak = E.analyse(byId.get('dvorak'), tables, { keyboard: 'iso' });
	const d = E.diff(qwerty, dvorak);
	check(
		d.metrics.sfb.a === 100 &&
			d.metrics.sfb.b === 0 &&
			d.metrics.sfb.delta === 100 &&
			d.metrics.sfb.verdict === 'worse',
		`diff: sfb ${JSON.stringify(d.metrics.sfb)}`
	);
	check(
		d.metrics.hand_change.delta === -100 && d.metrics.hand_change.verdict === 'none',
		`diff: hand_change ${JSON.stringify(d.metrics.hand_change)}`
	);
	check(
		near(d.score.delta, qwerty.score.mark - dvorak.score.mark) &&
			d.score.a === 100 &&
			d.score.verdict === (d.score.delta > 0 ? 'better' : 'worse'),
		`diff: score ${JSON.stringify(d.score)}`
	);
	check(
		E.diff(dvorak, qwerty).metrics.sfb.verdict === 'better',
		'diff: the other way round, Dvorak is better on SFB'
	);
	check(
		Object.values(E.diff(qwerty, qwerty).metrics).every(
			(m) => m.delta === 0 && (m.verdict === 'same' || m.verdict === 'none')
		),
		'diff: a layout against itself changes nothing'
	);
	let refused = false;
	try {
		E.diff(qwerty, { metrics: {} });
	} catch {
		refused = true;
	}
	check(refused, 'diff: a result without metrics is refused');
}

// The good events per key, worked by hand. « asdf » on QWERTY: as, sd and df
// each roll inward on the left hand, so roll_in is 100 %; A and F take part in
// one of the three bigrams (33.3 %), S and D in two (66.7 %), and each roll is
// shared by its two keys: 16.7, 33.3, 33.3 and 16.7, adding up to 100.
// « fjf » is one trigram alternating hands: F takes part twice, J once, so
// F holds two thirds of alternation's 100 % and J one third.
{
	const rolls = E.measure(byId.get('qwerty'), E.ngramsFromText('asdf'), { keyboard: 'iso' });
	check(near(rolls.metrics.roll_in, 100), `gain: roll_in = ${rolls.metrics.roll_in}`);
	const expected = { KeyA: 100 / 6, KeyS: 100 / 3, KeyD: 100 / 3, KeyF: 100 / 6, KeyJ: 0 };
	for (const [code, part] of Object.entries(expected))
		check(
			near(rolls.keys[code].gain.roll_in, part),
			`gain: ${code} roll_in part ${rolls.keys[code].gain.roll_in}`
		);
	check(
		Object.values(rolls.keys).every((key) => key.gain.alternation === 0 && key.gain.roll_out === 0),
		'gain: « asdf » neither alternates nor rolls outward'
	);
	const values = E.keyValues(rolls, 'roll_in');
	check(near(values.KeyS, 100 / 3) && near(values.KeyA, 100 / 6), 'keyValues: reads a gain');
	check(near(E.keyValues(rolls, 'presses').KeyA, 25), 'keyValues: reads the presses');
	const alternate = E.measure(byId.get('qwerty'), E.ngramsFromText('fjf'), { keyboard: 'iso' });
	check(
		near(alternate.metrics.alternation, 100),
		`gain: alternation = ${alternate.metrics.alternation}`
	);
	check(
		near(alternate.keys.KeyF.gain.alternation, 200 / 3) &&
			near(alternate.keys.KeyJ.gain.alternation, 100 / 3),
		`gain: F ${alternate.keys.KeyF.gain.alternation}, J ${alternate.keys.KeyJ.gain.alternation}`
	);
	let refused = false;
	try {
		E.keyValues(rolls, 'home_row');
	} catch {
		refused = true;
	}
	check(refused, 'keyValues: a metric that is not per key is refused');
}

// Each finger's part of the travel, worked by hand: « ed » on QWERTY presses E
// (the left middle finger's top-row key) and D (its home key, no travel) over
// two characters, so the left middle finger travels half of E's reach per
// character, which is the whole distance; every other finger travels nothing.
{
	const result = E.analyse(byId.get('qwerty'), E.ngramsFromText('ed'), { keyboard: 'iso' });
	const board = E.keyboard('iso');
	const reachE = board.reach[board.codes.indexOf('KeyE')];
	check(reachE > 0, `fingerDistance: KeyE reaches ${reachE} mm`);
	check(
		near(result.fingerDistance.lm, reachE / 2) &&
			near(result.fingerDistance.lm, result.metrics.distance),
		`fingerDistance: lm = ${result.fingerDistance.lm}, distance ${result.metrics.distance}`
	);
	check(
		Object.entries(result.fingerDistance).every(([id, mm]) => id === 'lm' || mm === 0),
		'fingerDistance: the other fingers travel nothing'
	);
}

// The heaviest groups of the whole board, worked by hand: « eded » holds the
// bigrams ed, de, ed, three SFBs of the same pair E-D (100 % of the bigrams);
// its trigrams ede and ded repeat a key, so they are no skipgram. Counted only
// for a layout analysed in detail (keyGroups).
{
	const tables = E.ngramsFromText('eded');
	const result = E.analyse(byId.get('qwerty'), tables, { keyboard: 'iso', keyGroups: true });
	const sfb = result.topGroups.sfb;
	check(
		sfb.length === 1 &&
			sfb[0].keys.slice().sort().join(' ') === 'KeyD KeyE' &&
			sfb[0].count === 3 &&
			near(sfb[0].share, 100),
		`topGroups: sfb ${JSON.stringify(sfb)}`
	);
	check(result.topGroups.sfs.length === 0, 'topGroups: no skipgram in « eded »');
	check(
		E.analyse(byId.get('qwerty'), tables, { keyboard: 'iso' }).topGroups === undefined,
		'topGroups: a ranking (no keyGroups) does not count them'
	);
}

// keyDiff, worked by hand: on « ed », QWERTY's E and D each carry half of the
// 100 % of SFB (50) and Dvorak's none; the presses move from QWERTY's E and D
// to Dvorak's KeyD (its e) and KeyH (its d): E +50, D 0, H −50.
{
	const tables = E.ngramsFromText('ed');
	const qwerty = E.analyse(byId.get('qwerty'), tables, { keyboard: 'iso' });
	const dvorak = E.analyse(byId.get('dvorak'), tables, { keyboard: 'iso' });
	const sfb = E.keyDiff(qwerty, dvorak, 'sfb');
	check(
		near(sfb.KeyE, 50) && near(sfb.KeyD, 50) && sfb.KeyH === 0,
		`keyDiff: sfb ${sfb.KeyE} ${sfb.KeyD}`
	);
	const presses = E.keyDiff(qwerty, dvorak, 'presses');
	check(
		near(presses.KeyE, 50) && near(presses.KeyD, 0) && near(presses.KeyH, -50),
		`keyDiff: presses E ${presses.KeyE}, D ${presses.KeyD}, H ${presses.KeyH}`
	);
	let refused = false;
	try {
		E.keyDiff(qwerty, E.analyse(byId.get('dvorak'), tables, { keyboard: 'ansi' }), 'sfb');
	} catch {
		refused = true;
	}
	check(refused, 'keyDiff: two keyboards are refused');
}

// standing, worked by hand: three results equal but for their SFB (1, 2 and
// 2 %, lower is better): the first beats both, the second ties the third and
// loses to the first; a metric shown but not scored is left out.
{
	const base = E.analyse(byId.get('qwerty'), E.ngramsFromText('ed'), { keyboard: 'iso' });
	const fake = (id, sfb) => ({
		layout: { id },
		metrics: Object.assign({}, base.metrics, { sfb })
	});
	const results = [fake('a', 1), fake('b', 2), fake('c', 2)];
	const a = E.standing(results, 'a');
	const b = E.standing(results, 'b');
	check(
		JSON.stringify(a.sfb) === JSON.stringify({ beats: 2, ties: 0, loses: 0, others: 2 }),
		`standing: a ${JSON.stringify(a.sfb)}`
	);
	check(
		JSON.stringify(b.sfb) === JSON.stringify({ beats: 0, ties: 1, loses: 1, others: 2 }),
		`standing: b ${JSON.stringify(b.sfb)}`
	);
	check(b.roll_in.ties === 2 && !('hand_change' in b), 'standing: ties and unscored metrics');
	let refused = false;
	try {
		E.standing(results, 'z');
	} catch {
		refused = true;
	}
	check(refused, 'standing: a layout not among the results is refused');
}

// percentiles, worked by hand (library-percentile): SFB (lower is better) of
// 40 references 1, 2, …, 40 %. 10.5 % beats the 30 above it: P75; 10 % ties
// one and beats 30: (30 + 0.5) / 40 = P76; better than all is P100, worse
// than all P0. Roll-in (higher is better) mirrors it; fewer references than
// the floor, or an unscored metric, give no percentile.
{
	const refs = Array.from({ length: 40 }, (_, i) => i + 1);
	const sfb = E.percentiles('sfb', refs);
	check(
		JSON.stringify(sfb(10.5)) === '{"percent":75,"count":40}',
		`percentile: ${JSON.stringify(sfb(10.5))}`
	);
	check(sfb(10).percent === 76, `percentile with a tie: ${sfb(10).percent}`);
	check(sfb(0).percent === 100 && sfb(99).percent === 0, 'percentile: the ends');
	check(E.percentiles('roll_in', refs)(10.5).percent === 25, 'percentile: higher is better');
	check(
		E.percentiles('sfb', refs.slice(0, E.PERCENTILE_MIN_REFERENCES - 1))(3) === null,
		'percentile: floor'
	);
	check(E.percentiles('hand_change', refs)(3) === null, 'percentile: an unscored metric');
	let refusedPercentile = false;
	try {
		E.percentiles('nope', refs);
	} catch {
		refusedPercentile = true;
	}
	check(refusedPercentile, 'percentile: an unknown metric is refused');
}

// =====================================
// ======= 2/ Exact key n-grams ========
// =====================================

/**
 * Types a text the way the engine's typing plan does, token by token: a
 * chord where its two characters follow each other, then each token's way
 * chosen from the tokens before and after it (null at an edge or beside an
 * unsupported character).
 * @returns {Array<object|null>} One way per token, null for an unsupported one.
 */
function typeSegment(plan, segment) {
	const chars = Array.from(segment);
	const tokens = [];
	for (let i = 0; i < chars.length; i++) {
		if (i + 1 < chars.length && plan.chords.includes(chars[i] + chars[i + 1])) {
			tokens.push(chars[i] + chars[i + 1]);
			i++;
		} else tokens.push(chars[i]);
	}
	const known = (token) => (token !== undefined && plan.ways.has(token) ? token : null);
	return tokens.map((token, i) => {
		const ways = plan.ways.get(token);
		if (!ways) return null;
		return { token, way: ways[plan.choose(known(tokens[i - 1]), token, known(tokens[i + 1]))] };
	});
}

/**
 * Counts SFBs and alternations on the expanded key stream of a text, the
 * definition the tables must reproduce. The tables complete as a Markov chain
 * only the n-grams whose way needs a fourth character: a pair of two
 * multi-way tokens, a triple whose first or last token (not the middle one's)
 * has several ways; those are counted apart (markovBigrams, markovTrigrams),
 * everything else must match exactly.
 */
function streamCounts(layout, text, keyboardId) {
	const plan = E.typingPlan(layout, E.ngramsFromText(text), { keyboard: keyboardId });
	const board = plan.board;
	const thumb = (k) => board.finger[k] === 4 || board.finger[k] === 5;
	const counts = {
		bigrams: 0,
		sfb: 0,
		trigrams: 0,
		alternation: 0,
		sfs: 0,
		markovBigrams: 0,
		markovTrigrams: 0
	};
	for (const segment of text.split(/[\r\n\t]+/)) {
		// Each key with the index of its token and whether that token has several ways.
		const keys = [];
		const flush = () => {
			for (let i = 0; i + 1 < keys.length; i++) {
				const [x, y] = [keys[i], keys[i + 1]];
				const [a, b] = [x.k, y.k];
				if (thumb(a) || thumb(b)) continue;
				counts.bigrams++;
				if (x.token !== y.token && x.multi && y.multi) counts.markovBigrams++;
				if (a !== b && board.finger[a] === board.finger[b]) counts.sfb++;
			}
			for (let i = 0; i + 2 < keys.length; i++) {
				const [x, y, z] = [keys[i], keys[i + 1], keys[i + 2]];
				const [a, b, c] = [x.k, y.k, z.k];
				if (thumb(a) || thumb(b) || thumb(c)) continue;
				counts.trigrams++;
				if ((x.multi && x.token !== y.token) || (z.multi && z.token !== y.token))
					counts.markovTrigrams++;
				if (board.finger[a] === board.finger[c] && a !== c) counts.sfs++;
				const sameFinger =
					board.finger[a] === board.finger[b] || board.finger[b] === board.finger[c];
				if (!sameFinger && board.hand[a] !== board.hand[b] && board.hand[b] !== board.hand[c])
					counts.alternation++;
			}
			keys.length = 0;
		};
		typeSegment(plan, segment).forEach((seq, token) => {
			// An unsupported character cuts the stream, as it cuts the tables.
			if (!seq) {
				flush();
				return;
			}
			const multi = plan.ways.get(seq.token).length > 1;
			for (const k of seq.way.keys) keys.push({ k, token, multi });
		});
		flush();
	}
	return counts;
}

const STREAM_TEXT =
	'À l’été, ça bêêle : « où êtes-vous ? » Ô déjà-vu, Noël à Ïle-de-France ; naïf cœur, ' +
	'l’âme sœur dîne. The quick brown fox jumps over the lazy dog.';
for (const id of ['azerty', 'bepo', 'ergol', 'ergopti_plus', 'qwerty']) {
	const layout = byId.get(id);
	const expected = streamCounts(layout, STREAM_TEXT, 'iso');
	const result = E.analyse(layout, E.ngramsFromText(STREAM_TEXT), { keyboard: 'iso' });
	check(
		result.coverage.bigrams === expected.bigrams,
		`${id}: ${result.coverage.bigrams} key bigrams from tables, ${expected.bigrams} on the stream`
	);
	check(
		result.coverage.trigrams === expected.trigrams,
		`${id}: ${result.coverage.trigrams} key trigrams from tables, ${expected.trigrams} on the stream`
	);
	const pct = (part, whole) => (whole > 0 ? (100 * part) / whole : 0);
	// Exact, but for the share of the n-grams the Markov completion estimates.
	const within = (got, want, markov, whole) =>
		Math.abs(got - want) <= pct(markov, whole) + TOLERANCE * Math.max(1, Math.abs(want));
	check(
		within(
			result.metrics.sfb,
			pct(expected.sfb, expected.bigrams),
			expected.markovBigrams,
			expected.bigrams
		),
		`${id}: SFB differs from the stream`
	);
	check(
		within(
			result.metrics.sfs,
			pct(expected.sfs, expected.trigrams),
			expected.markovTrigrams,
			expected.trigrams
		),
		`${id}: SFS differs from the stream`
	);
	check(
		within(
			result.metrics.alternation,
			pct(expected.alternation, expected.trigrams),
			expected.markovTrigrams,
			expected.trigrams
		),
		`${id}: alternation differs from the stream`
	);
	// The completion has something to do on this text for some layout, and on
	// one with a single way per character (QWERTY) nothing at all.
	if (id === 'qwerty')
		check(expected.markovBigrams + expected.markovTrigrams === 0, 'qwerty: no n-gram to complete');
}
// keyNgrams, the input of the analyser scorers, holds the same stream.
{
	const tables = E.prepareNgrams(E.ngramsFromText(STREAM_TEXT));
	for (const id of ['bepo', 'ergol', 'qwerty']) {
		const layout = byId.get(id);
		const expected = streamCounts(layout, STREAM_TEXT, 'iso');
		const k = E.keyNgrams(layout, tables, { keyboard: 'iso' });
		const thumb = (i) => k.board.finger[i] === 4 || k.board.finger[i] === 5;
		let bigrams = 0;
		let sfb = 0;
		for (const [code, n] of k.bigrams) {
			const [a, b] = [Math.floor(code / k.KEY_BASE), code % k.KEY_BASE];
			if (thumb(a) || thumb(b)) continue;
			bigrams += n;
			if (a !== b && k.board.finger[a] === k.board.finger[b]) sfb += n;
		}
		let trigrams = 0;
		for (const [code, n] of k.trigrams) {
			const keys = [
				Math.floor(code / k.KEY_BASE ** 2),
				Math.floor(code / k.KEY_BASE) % k.KEY_BASE,
				code % k.KEY_BASE
			];
			if (!keys.some(thumb)) trigrams += n;
		}
		check(
			bigrams === expected.bigrams,
			`${id}: keyNgrams has ${bigrams} key bigrams, ${expected.bigrams} on the stream`
		);
		check(sfb === expected.sfb, `${id}: keyNgrams has ${sfb} SFBs, ${expected.sfb} on the stream`);
		check(
			trigrams === expected.trigrams,
			`${id}: keyNgrams has ${trigrams} key trigrams, ${expected.trigrams} on the stream`
		);
		check(E.keyNgrams(layout, tables, { keyboard: 'iso' }) === k, `${id}: keyNgrams is not cached`);
	}
}
check(
	E.analyse(byId.get('ergol'), E.ngramsFromText('été'), {}).metrics.dead_key_usage > 0,
	'Ergo-L types é with its dead key: the stream test needs a dead key'
);

// ========================
// ======= 3/ Score =======
// ========================

const ngrams = E.ngramsFromText(STREAM_TEXT);
const result = E.analyse(byId.get('ergopti'), ngrams, {});
const defaults = E.defaultWeights();
let sum = 0;
for (const [metric, weight] of Object.entries(defaults)) {
	const sign = E.METRICS[metric].better === 'higher' ? 1 : -1;
	check(
		near(result.score.contributions[metric], sign * weight * weighed(result, metric)),
		`score: contribution of ${metric}`
	);
	sum += result.score.contributions[metric];
}
check(near(result.score.total, sum), 'score: the total is the sum of the contributions');
const custom = E.score(result, { sfb: 0 });
check(custom.contributions.sfb === 0, 'score: a zero weight removes the metric');
check(
	near(custom.total, sum - result.score.contributions.sfb),
	'score: only the changed weight moves'
);
check(
	E.defaultWeights().sfb === defaults.sfb,
	'score: a custom weight leaves the defaults unchanged'
);
for (const bad of [{ nonsense: 1 }, { repeat: 1 }, { sfb: -1 }, { sfb: Infinity }]) {
	let threw = false;
	try {
		E.score(result, bad);
	} catch {
		threw = true;
	}
	check(threw, `score: ${JSON.stringify(bad)} must throw`);
}

// The mark (maintainer, 2026-11-24): an index on QWERTY, like Alt Alpha
// Ranker's, 100 × (2 − cost / QWERTY's cost) with cost = −total on the same
// corpus, board and settings. It replaced a total less a theoretical worst
// (2026-11-23), whose loose bound read Ergopti+ only 2 % above QWERTY.
const throws = (run, pattern) => {
	try {
		run();
	} catch (error) {
		return pattern === undefined || pattern.test(String(error.message));
	}
	return false;
};
const qwertyHere = E.analyse(byId.get('qwerty'), ngrams, {});
// Hand-computed: QWERTY costs 200 points (total −200).
check(
	near(E.markIndex(-200, -200), 100) &&
		near(E.markIndex(-154, -200), 123) &&
		near(E.markIndex(-50, -200), 175) &&
		near(E.markIndex(0, -200), 200) &&
		near(E.markIndex(10, -200), 205) &&
		near(E.markIndex(-400, -200), 0) &&
		near(E.markIndex(-500, -200), -50),
	'mark: 100 × (2 − cost / QWERTY cost): QWERTY 100, 23 % less cost 123, no cost 200, no ceiling'
);
check(
	throws(() => E.markIndex(-10, 0), /QWERTY costs 0 points/) &&
		throws(() => E.markIndex(-10, 5), /QWERTY costs -5 points/) &&
		throws(() => E.markIndex(Number.NaN, -200)) &&
		throws(() => E.markIndex(-10, Number.NEGATIVE_INFINITY)),
	'mark: a QWERTY cost at or below 0, or a total that is not finite, is refused'
);
check(
	qwertyHere.score.mark === 100 &&
		qwertyHere.score.reference === qwertyHere.score.total &&
		result.score.reference === qwertyHere.score.total &&
		near(result.score.mark, 100 * (2 - result.score.total / qwertyHere.score.total)),
	`mark: the index on QWERTY's total on the same corpus (QWERTY ${qwertyHere.score.total} → 100, ${result.layout.id} ${result.score.total} → ${result.score.mark})`
);
check(
	result.score.total > qwertyHere.score.total === result.score.mark > 100,
	'mark: a layout scoring more than QWERTY marks above 100'
);
const versus = E.diff(result, qwertyHere);
check(
	near(versus.score.delta, result.score.mark - 100) && !('gap' in versus.score),
	'mark: diff compares the marks by their difference, in % of QWERTY’s cost'
);
check(E.referenceLayout() === 'qwerty', 'mark: QWERTY is the reference on every corpus');
check(
	near(E.markPercent(1, 200), 0.5) &&
		near(E.markPercent(-3, 150), -2) &&
		throws(() => E.markPercent(1, 0)) &&
		throws(() => E.markPercent(1, -100)) &&
		throws(() => E.markPercent(Number.NaN, 100)),
	'mark: markPercent is a gap in % of a base mark above 0'
);
const only = (id, value) =>
	Object.fromEntries(Object.keys(defaults).map((m) => [m, m === id ? value : 0]));
// A reward alone makes QWERTY's cost negative: no index reads against it.
check(
	throws(() => E.score(result, only('alternation', 1)), /QWERTY costs -[0-9.]+ points/),
	'mark: settings where QWERTY costs nothing are refused with its cost named'
);
const rescored = E.rescore([E.analyse(byId.get('qwerty'), ngrams, {})], { sfb: 0 })[0];
check(
	rescored.score.mark === 100 &&
		rescored.score.reference === rescored.score.total &&
		rescored.score.reference > qwertyHere.score.reference,
	'mark: a rescore moves QWERTY’s total with the weights, QWERTY staying 100'
);
const rescoredResult = E.rescore([E.analyse(byId.get('ergopti'), ngrams, {})], { sfb: 0 })[0];
check(
	near(rescoredResult.score.mark, 100 * (2 - rescoredResult.score.total / rescored.score.total)),
	'mark: a rescored layout reads its index on QWERTY rescored the same way'
);
check(
	throws(() => E.score(Object.assign({}, result, { referenceBasis: undefined })), /referenceBasis/),
	'mark: a result without its reference basis is refused'
);
// The ideal finger load: the maintainer's order (index ≥ middle ≥ ring ≥
// pinky, pinkies under 8 %), editable per analysis, checked when edited.
const ideal = E.defaultIdealLoad();
for (const hand of ['l', 'r']) {
	const [p, r, m, i] = ['p', 'r', 'm', 'i'].map((f) => ideal[hand + f]);
	check(
		i >= m && m >= r && r >= p,
		`ideal load: ${hand} hand breaks index ≥ middle ≥ ring ≥ pinky`
	);
	check(p < 8, `ideal load: ${hand} pinky at ${p} %, not under 8 %`);
	check(near(p + r + m + i, 50), `ideal load: ${hand} hand sums to ${p + r + m + i}, not 50`);
}
const allIndex = Object.fromEntries(Object.keys(ideal).map((f) => [f, 0]));
allIndex.li = 100;
const onF = E.measure(byId.get('qwerty'), E.ngramsFromText('f'), { idealLoad: allIndex });
check(onF.metrics.finger_imbalance === 0, 'ideal load: an edited target is the one measured');
check(E.defaultIdealLoad().li === ideal.li, 'ideal load: an edited target leaves the default');
for (const bad of [
	{ li: 100 },
	Object.assign({}, ideal, { li: -1 }),
	Object.assign({}, ideal, { li: 40 })
]) {
	let threw = false;
	try {
		E.analyse(byId.get('qwerty'), E.ngramsFromText('f'), { idealLoad: bad });
	} catch {
		threw = true;
	}
	check(threw, `ideal load: ${JSON.stringify(bad)} must throw`);
}
// An edited load keeps the order too: a pinky above its ring finger, on either
// hand, is refused with its code, even when the shares sum to 100.
for (const [hand, pinky, ring] of [
	['left', 'lp', 'lr'],
	['right', 'rp', 'rr']
]) {
	const swapped = Object.assign({}, ideal, { [pinky]: ideal[ring], [ring]: ideal[pinky] });
	let refusal = null;
	try {
		E.idealLoad(swapped);
	} catch (error) {
		refusal = error;
	}
	check(
		refusal && refusal.code === 'ideal_load_order',
		`ideal load: the ${hand} hand's swapped pinky and ring are refused`
	);
	check(
		refusal && refusal.values.finger === ring && refusal.values.below === pinky,
		`ideal load: the ${hand} refusal names ${ring} below ${pinky}`
	);
}
check(
	E.idealLoad(Object.assign({}, ideal)).li === ideal.li,
	'ideal load: the default order passes'
);

// Fingering profiles. The default board derives the lateral keys this list
// once named by hand (index inner column, pinky outer keys).
const LATERAL_KEYS = [
	'Digit5',
	'KeyT',
	'KeyG',
	'KeyB',
	'Digit6',
	'KeyY',
	'KeyH',
	'KeyN',
	'Backquote',
	'IntlBackslash',
	'Minus',
	'Equal',
	'BracketLeft',
	'BracketRight',
	'Quote',
	'Backslash'
];
for (const id of ['iso', 'ansi', 'ortho', 'iso_angle']) {
	const board = E.keyboard(id);
	const lateral = board.codes.filter((_, k) => board.lateral[k]).sort();
	const expected = LATERAL_KEYS.filter((code) => board.index.has(code)).sort();
	check(
		JSON.stringify(lateral) === JSON.stringify(expected),
		`profile: ${id} lateral keys ${lateral.join(' ')}`
	);
}
// An index resting one column in: its home key costs nothing, F costs a reach,
// G stops being lateral, and the home row still counts both.
const shifted = { home: { li: 'KeyG' }, fingers: { KeyG: 'li' } };
const onGShifted = E.measure(byId.get('qwerty'), E.ngramsFromText('g'), { profile: shifted });
const onFShifted = E.analyse(byId.get('qwerty'), E.ngramsFromText('f'), { profile: shifted });
check(
	onGShifted.metrics.distance === 0 && onFShifted.metrics.distance > 0,
	'profile: the index home key moved to G'
);
check(
	!E.keyboard('iso', shifted).lateral[E.keyboard('iso', shifted).index.get('KeyG')],
	'profile: G is the home column'
);
check(onFShifted.metrics.home_row === 100, 'profile: F stays on the index home row');
// A key given to another finger moves its load; a home row one row up counts
// the top row as home.
const ringOnV = E.analyse(byId.get('qwerty'), E.ngramsFromText('v'), {
	profile: { fingers: { KeyV: 'lr' } }
});
check(ringOnV.fingers.lr === 100, 'profile: V pressed by the left ring finger');
const topHome = {
	home: {
		lp: 'KeyQ',
		lr: 'KeyW',
		lm: 'KeyE',
		li: 'KeyR',
		ri: 'KeyU',
		rm: 'KeyI',
		rr: 'KeyO',
		rp: 'KeyP'
	}
};
const onR = E.measure(byId.get('qwerty'), E.ngramsFromText('r'), { profile: topHome });
check(onR.metrics.home_row === 100 && onR.metrics.distance === 0, 'profile: a home row one row up');
const onV = E.analyse(byId.get('qwerty'), E.ngramsFromText('v'), { profile: topHome });
check(
	onV.metrics.bottom_row === 0 && onV.metrics.distance > 0,
	'profile: V is two rows below that home row'
);
check(
	E.analyse(byId.get('qwerty'), ngrams, { profile: {} }).score.total ===
		E.analyse(byId.get('qwerty'), ngrams, {}).score.total,
	'profile: an empty profile is the default'
);
// Each refusal carries a stable code and the values its message names, so the
// page shows it in the reader's language (layout_analysis.error.<code>).
for (const [bad, code, values] of [
	[{ fingers: { KeyQ: 'nose' } }, 'fingering_unknown_finger', { finger: 'nose' }],
	[{ fingers: { NoKey: 'lp' } }, 'fingering_unknown_key', { key: 'NoKey' }],
	[{ home: { li: 'KeyJ' } }, 'home_key_other_finger', { key: 'KeyJ', finger: 'li' }],
	[{ base: 'diagonal' }, 'fingering_unknown_base', { base: 'diagonal' }],
	['not a profile', 'fingering_not_object', {}]
]) {
	let refusal = null;
	try {
		E.keyboard('iso', bad);
	} catch (error) {
		refusal = error;
	}
	check(
		refusal instanceof E.AnalysisError &&
			refusal.code === code &&
			JSON.stringify(refusal.values) === JSON.stringify(values),
		`profile: ${JSON.stringify(bad)} is refused as ${code} ${JSON.stringify(values)}`
	);
}

// The user's shortcut table and compact form factor weights (maintainer,
// 2026-11-14: editable in the Studio): absent, the model's; edited, the
// metrics follow; out of range, refused with a stable code.
const qwerty = byId.get('qwerty');
const defaultShortcuts = E.defaultShortcuts();
check(
	E.analyse(qwerty, ngrams, { shortcuts: defaultShortcuts }).metrics.shortcut_left ===
		E.analyse(qwerty, ngrams, {}).metrics.shortcut_left,
	'shortcuts: the default table is the model'
);
const onlyZ = {
	letters: Object.fromEntries(
		Object.keys(defaultShortcuts.letters).map((l) => [l, l === 'z' ? 10 : 0])
	),
	ease: defaultShortcuts.ease
};
check(
	near(
		E.analyse(qwerty, ngrams, { shortcuts: onlyZ }).metrics.shortcut_left,
		100 * defaultShortcuts.ease.KeyZ
	),
	'shortcuts: with Z alone, shortcut_left is the ease of its key'
);
const only40 = Object.fromEntries(
	Object.keys(E.defaultFormFactorWeights()).map((f) => [f, f === '40' ? 1 : 0])
);
check(
	E.analyse(qwerty, E.ngramsFromText('a1'), { formWeights: only40 }).metrics.compact_fit === 50,
	'form factors: on the 40 % alone, a digit is lost'
);
for (const [call, code, values] of [
	[
		() =>
			E.shortcuts({ letters: { ...defaultShortcuts.letters, z: 11 }, ease: defaultShortcuts.ease }),
		'shortcut_letter_value',
		{ letter: 'z', max: 10 }
	],
	[
		() =>
			E.shortcuts({
				letters: { ...defaultShortcuts.letters, '!': 1 },
				ease: defaultShortcuts.ease
			}),
		'shortcut_letter_unknown',
		{ letter: '!' }
	],
	[
		() =>
			E.shortcuts({
				letters: defaultShortcuts.letters,
				ease: { ...defaultShortcuts.ease, KeyA: 2 }
			}),
		'shortcut_key_value',
		{ key: 'KeyA', max: 1 }
	],
	[() => E.shortcuts({ letters: defaultShortcuts.letters }), 'shortcuts_not_object', {}],
	[() => E.formFactorWeights({ ...only40, 40: -1 }), 'form_factor_weight', { form: '40' }],
	[() => E.formFactorWeights({ ...only40, 50: 1 }), 'form_factor_unknown', { form: '50' }],
	[() => E.formFactorWeights({ ...only40, 40: 0 }), 'form_weights_zero', {}]
]) {
	let refusal = null;
	try {
		call();
	} catch (error) {
		refusal = error;
	}
	check(
		refusal instanceof E.AnalysisError &&
			refusal.code === code &&
			JSON.stringify(refusal.values) === JSON.stringify(values),
		`tables: refused as ${code} ${JSON.stringify(values)}, got ${refusal && refusal.code}`
	);
}

// Split, ortholinear and column-staggered boards: their own positions, fingers
// and homes; keys they lack are reported, not dropped silently.
for (const id of ['corne', 'planck', 'ergodox', 'moonlander', 'kinesis_advantage']) {
	const board = E.keyboard(id);
	check(
		board.homeOf.every((k) => k !== undefined),
		`board ${id}: a finger has no home key`
	);
	const onBoard = E.measure(byId.get('qwerty'), E.ngramsFromText('fj'), { keyboard: id });
	check(onBoard.metrics.distance === 0, `board ${id}: f and j are home keys`);
}
const corne = E.analyse(byId.get('qwerty'), E.ngramsFromText('a1'), { keyboard: 'corne' });
check(
	corne.coverage.missingKeys.includes('Digit1') && corne.metrics.unsupported === 50,
	'board corne: no number row, reported and unsupported'
);
// Rows are counted along each staggered column: E stays one row above home.
const dox = E.keyboard('ergodox');
check(dox.relRow[dox.index.get('KeyE')] === -1, 'board ergodox: E one row above the home row');

const ranked = E.compare([byId.get('qwerty'), byId.get('ergopti')], ngrams, {});
check(ranked[0].layout.id === 'ergopti' && ranked[0].rank === 1, 'compare: Ergopti beats QWERTY');
// The access weights choose the ways of typing: rescore keeps them, and a
// change of one needs a new analysis.
const zeroOthers = Object.fromEntries(
	Object.keys(defaults).map((m) => [m, E.ACCESS_WEIGHTS.includes(m) ? defaults[m] : 0])
);
const flipped = E.rescore(ranked, zeroOthers);
check(
	flipped.every((r) => {
		const access = E.ACCESS_WEIGHTS.reduce((sum, m) => sum - defaults[m] * r.metrics[m], 0);
		return Math.abs(r.score.total - access) < 1e-9;
	}),
	'rescore: zero weights but the access ones leave only the access contributions'
);
for (const id of E.ACCESS_WEIGHTS) {
	let refused = false;
	try {
		E.rescore(ranked, { [id]: defaults[id] + 1 });
	} catch (error) {
		refused = /analyse again/.test(error.message);
	}
	check(refused, `rescore: a changed ${id} is refused, it chooses the ways of typing`);
}
// The score settings file: an export read back gives the same settings, the
// defaults (the « reset ») included, and every malformed file is refused whole
// with its code.
{
	const custom = {
		weights: Object.assign(E.defaultWeights(), { sfb: 7.25, altgr_usage: 0, dead_key_usage: 4 }),
		floors: Object.assign(E.defaultFloors(), { sfb: 0.3, scissors: 0.1 }),
		grades: E.scoreGrades({ sfb: { two_rows: 2.5 }, distance: { pinky: 1.9 } }),
		idealLoad: Object.assign({}, E.defaultIdealLoad()),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	};
	custom.shortcuts.letters.c = 3;
	const defaultsSettings = {
		weights: E.defaultWeights(),
		floors: E.defaultFloors(),
		grades: E.defaultGrades(),
		idealLoad: Object.assign({}, E.defaultIdealLoad()),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	};
	for (const [name, settings] of [
		['custom', custom],
		['defaults', defaultsSettings]
	]) {
		const file = JSON.parse(JSON.stringify(E.scoreConfig(settings)));
		check(
			file.format === 'ergopti-score-settings' &&
				file.schema_version === 3 &&
				file.analyser === 'ergopti',
			`score config: ${name} names its format, version and analyser`
		);
		const back = E.readScoreConfig(file);
		check(
			JSON.stringify(back) === JSON.stringify(settings),
			`score config: ${name} round trip gives ${JSON.stringify(back)}`
		);
	}
	const good = () => JSON.parse(JSON.stringify(E.scoreConfig(custom)));
	const refusals = [
		['config_not_object', () => []],
		['config_unknown_key', () => Object.assign(good(), { extra: 1 })],
		[
			'config_unknown_key',
			() => {
				const file = good();
				file.weights.typo_sfb = 1;
				return file;
			}
		],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.ideal_load;
				return file;
			}
		],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.weights.altgr_usage;
				return file;
			}
		],
		['config_format', () => Object.assign(good(), { format: 'kla' })],
		// A version 1 file (before the floors) is refused, never read with guessed floors.
		[
			'config_version',
			() => {
				const file = Object.assign(good(), { schema_version: 1 });
				delete file.floors;
				return file;
			}
		],
		// A version 2 file (before the graded costs) is refused the same way.
		[
			'config_version',
			() => {
				const file = Object.assign(good(), { schema_version: 2 });
				delete file.grades;
				return file;
			}
		],
		['config_version', () => Object.assign(good(), { schema_version: 4 })],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.grades;
				return file;
			}
		],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.grades.sfb.two_rows;
				return file;
			}
		],
		[
			'config_unknown_key',
			() => {
				const file = good();
				file.grades.lsb = { one_row: 1 };
				return file;
			}
		],
		[
			'config_unknown_key',
			() => {
				const file = good();
				file.grades.row_jump.three_rows = 1;
				return file;
			}
		],
		[
			'config_weight_type',
			() => {
				const file = good();
				file.grades.alternation.rewarded = 1;
				return file;
			}
		],
		[
			'config_weight_range',
			() => {
				const file = good();
				file.grades.hand_run.length_3 = 0.5;
				return file;
			}
		],
		[
			'config_weight_range',
			() => {
				const file = good();
				file.grades.distance.pinky = -1;
				return file;
			}
		],
		[
			'config_weight_type',
			() => {
				const file = good();
				file.grades.row_jump.adjacent = '1';
				return file;
			}
		],
		[
			'config_weight_type',
			() => {
				const file = good();
				file.grades.sfb = [1, 1, 1];
				return file;
			}
		],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.floors;
				return file;
			}
		],
		[
			'config_missing',
			() => {
				const file = good();
				delete file.floors.sfb;
				return file;
			}
		],
		[
			'config_unknown_key',
			() => {
				const file = good();
				file.floors.roll_in = 1;
				return file;
			}
		],
		[
			'config_weight_range',
			() => {
				const file = good();
				file.floors.sfb = -0.5;
				return file;
			}
		],
		[
			'config_weight_type',
			() => {
				const file = good();
				file.floors.sfb = '0.3';
				return file;
			}
		],
		['config_analyser', () => Object.assign(good(), { analyser: 'oxeylyzer' })],
		[
			'config_weight_type',
			() => {
				const file = good();
				file.weights.sfb = '10';
				return file;
			}
		],
		['config_weight_type', () => Object.assign(good(), { shortcuts: null })],
		[
			'config_weight_range',
			() => {
				const file = good();
				file.weights.sfb = -1;
				return file;
			}
		],
		[
			'ideal_load_sum',
			() => {
				const file = good();
				file.ideal_load.lp += 10;
				return file;
			}
		],
		[
			'shortcut_letter_value',
			() => {
				const file = good();
				file.shortcuts.letters.c = 11;
				return file;
			}
		],
		[
			'form_weights_zero',
			() => {
				const file = good();
				for (const id of Object.keys(file.form_weights)) file.form_weights[id] = 0;
				return file;
			}
		]
	];
	for (const [code, make] of refusals) {
		let caught = null;
		try {
			E.readScoreConfig(make());
		} catch (error) {
			caught = error;
		}
		check(
			caught && caught.name === 'AnalysisError' && caught.code === code,
			`score config: expected the refusal ${code}, got ${caught ? caught.code || caught.message : 'none'}`
		);
	}
	let exportRefused = false;
	try {
		E.scoreConfig(
			Object.assign({}, custom, { weights: Object.assign({}, custom.weights, { sfb: -2 }) })
		);
	} catch (error) {
		exportRefused = error.code === 'config_weight_range';
	}
	check(exportRefused, 'score config: an export of settings the import would refuse is refused');
}
const zeroAll = Object.fromEntries(Object.keys(defaults).map((m) => [m, 0]));
// All-zero weights make every total 0, QWERTY's too: no mark reads against a
// QWERTY that costs nothing, so the analysis is refused with its own code.
let zeroAllCode = null;
try {
	E.compare([byId.get('qwerty'), byId.get('ergopti')], ngrams, { weights: zeroAll });
} catch (error) {
	zeroAllCode = error.code;
}
check(
	zeroAllCode === 'mark_reference_cost',
	`analyse: all-zero weights are refused by the mark (${zeroAllCode})`
);

// ==========================
// ======= 4/ Library =======
// ==========================

check(library.length >= MIN_LIBRARY, `library: only ${library.length} layouts`);
check(byId.size === library.length, 'library: duplicate ids');
const registry = JSON.parse(fs.readFileSync(REGISTRY_INDEX, 'utf8')).layouts;
for (const entry of registry) {
	const layout = byId.get(entry.id);
	// The app holds no file of a download-only layout: the library compares its
	// credited, re-encoded arrangement instead.
	const origin = entry.distribution === 'download' ? 'library' : 'registry';
	check(layout && layout.origin === origin, `library: ${origin} layout ${entry.id} is missing`);
}
check(Object.keys(byId.get('bepo').dead).length > 0, 'library: Bépo keeps its dead keys');
// A dead key pressed in a dead state chains: Ergo-L's 1dk twice is the diaeresis.
check(
	JSON.stringify(
		E.analyse(byId.get('ergol'), E.ngramsFromText('ëË'), {}).coverage.unsupportedChars
	) === '{}',
	'library: Ergo-L types ë and Ë through 1dk 1dk'
);
check(byId.get('qwerty').rows.KeyQ[0] === 'q', 'library: QWERTY types q on KeyQ');
// An alphabetic block keeps or regains what QWERTY types outside it (Colemak's
// Quote key, the / and ? Dvorak's block displaces).
const types = (id, char) =>
	Object.values(byId.get(id).rows).some((row) => row.slice(0, 2).includes(char));
for (const [id, chars] of [
	['colemak', ["'", '"', '[', '-']],
	['dvorak', ['/', '?', ';', ':']]
])
	for (const char of chars) check(types(id, char), `library: ${id} cannot type ${char}`);
// Dvorak is the standard ANSI one (dvorak-ansi-2026-11-18): [ ] on the number
// row's right, / = after L, - after S; its alphabetic block alone left them
// where QWERTY has them.
for (const [code, base, shift] of [
	['Minus', '[', '{'],
	['Equal', ']', '}'],
	['BracketLeft', '/', '?'],
	['BracketRight', '=', '+'],
	['Quote', '-', '_'],
	['KeyQ', "'", '"'],
	['KeyZ', ';', ':']
]) {
	const row = byId.get('dvorak').rows[code];
	check(
		row[0] === base && row[1] === shift,
		`library: Dvorak's ${code} is ${row[0]} ${row[1]}, the ANSI Dvorak's ${base} ${shift}`
	);
}
// Credits: a registry layout from its meta.toml, another from layout_credits.json.
check(
	byId.get('bepo').authors[0] === 'bépo community (bepo.fr)',
	'library: bépo is not credited from its meta.toml'
);
check(byId.get('dvorak').authors.includes('August Dvorak'), 'library: Dvorak is not credited');
check(
	library.every((layout) => layout.authors.length > 0 || layout.source !== ''),
	'library: a layout has neither an author nor a source'
);
// A credit read on its author's page records the page, the date and what it
// says; Hands Down's site names « R. Alan Reiser ».
{
	const credits = JSON.parse(
		fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'layout_credits.json'), 'utf8')
	).credits;
	for (const [id, credit] of Object.entries(credits)) {
		check(
			['source', 'collection', 'knowledge'].includes(credit.basis),
			`credits: ${id} has the unknown basis ${credit.basis}`
		);
		if (credit.checked !== undefined)
			check(
				/^\d{4}-\d{2}-\d{2}$/.test(credit.checked) &&
					typeof credit.evidence === 'string' &&
					credit.evidence !== '' &&
					typeof credit.url === 'string',
				`credits: ${id} was checked but records no date, evidence or page`
			);
	}
	// One entry per arrangement: no two layouts have the same letters on the
	// same keys and the same digits (the import's duplicate rule).
	const { signature } = require('../build/imports/import-kla-layouts.cjs');
	const codes = E.typingCodes();
	const seen = new Map();
	for (const layout of library) {
		const key = signature(layout.rows, codes);
		check(!seen.has(key), `library: ${layout.id} has the keys of ${seen.get(key)}`);
		seen.set(key, layout.id);
	}
	check(
		byId.get('hands_down').authors[0] === 'R. Alan Reiser' &&
			byId.get('hands_down').url === 'https://sites.google.com/alanreiser.com/handsdown',
		'library: Hands Down is not credited from its author’s site'
	);
}
check(byId.get('azerty').rows.KeyQ[0] === 'a', 'library: AZERTY types a on KeyQ');
for (const layout of library) {
	const r = E.analyse(layout, ngrams, {});
	check(Number.isFinite(r.score.total), `library: ${layout.id} has no finite score`);
}

// =========================================
// ======= 4b/ Per-key costs (heatmap) =====
// =========================================

// (studio-key-heatmap) Each key's part of a metric adds up to the metric, so a
// key's colour and the score it costs are the metric's own numbers, split.
{
	const swann = E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8').slice(0, 20000));
	for (const id of ['azerty', 'ergopti', 'qwerty']) {
		const r = E.analyse(byId.get(id), swann, { keyGroups: true });
		for (const metric of E.KEY_COST_METRICS) {
			const sum = Object.values(r.keys).reduce((total, key) => total + key.cost[metric], 0);
			check(
				near(sum, r.metrics[metric]),
				`key costs: ${id} ${metric} keys add up to ${sum}, the metric is ${r.metrics[metric]}`
			);
		}
		const points = Object.values(E.keyScoreCost(r)).reduce((total, cost) => total + cost, 0);
		const expected = E.KEY_COST_METRICS.reduce(
			(total, metric) => total + (E.defaultWeights()[metric] || 0) * weighed(r, metric),
			0
		);
		check(
			near(points, expected),
			`key costs: ${id} score costs add up to ${points}, not ${expected}`
		);
		const doubled = E.keyScoreCost(r, { sfb: 2 * E.defaultWeights().sfb });
		const code = Object.keys(r.keys).find((c) => r.keys[c].cost.sfb > 0);
		// The key's SFB part as the score weighs it: each grade's part times its grade.
		const keySfb = E.GRADES.sfb.reduce(
			(sum, grade) => sum + E.defaultGrades().sfb[grade] * r.keys[code].grades.sfb[grade],
			0
		);
		check(
			near(doubled[code] - E.keyScoreCost(r)[code], E.defaultWeights().sfb * keySfb),
			'key costs: a weight changes the score cost by weight × the key part'
		);
	}
	// QWERTY: « ed » is a same-finger pair, « sad » a redirect without the index.
	const qwerty = byId.get('qwerty');
	const tiny = E.ngramsFromText('ed ed ed sad sad');
	const grouped = E.analyse(qwerty, tiny, { keyGroups: true }).keys;
	check(
		JSON.stringify(grouped.KeyE.worst.sfb.map(([others]) => others)) === JSON.stringify([['KeyD']]),
		`worst groups: KeyE's SFB partner is ${JSON.stringify(grouped.KeyE.worst.sfb)}`
	);
	const redirect = grouped.KeyA.worst.redirect_bad.map(([others]) => others.slice().sort());
	check(
		JSON.stringify(redirect) === JSON.stringify([['KeyD', 'KeyS']]),
		`worst groups: KeyA's bad redirect is ${JSON.stringify(redirect)}`
	);
	check(grouped.KeyA.worst.redirect_bad[0][1] > 0, 'worst groups: a group carries its share');
	const plainKeys = E.analyse(qwerty, tiny, {}).keys;
	check(plainKeys.KeyA.worst.redirect_bad.length === 0, 'worst groups: counted only when asked');
	check(plainKeys.KeyE.worst.sfb.length === 1, 'worst groups: the SFB partners are always counted');
	// The events shown but not scored split over their keys the same way.
	const r = E.analyse(byId.get('ergopti'), swann, {});
	for (const metric of E.KEY_INFO_METRICS) {
		const sum = Object.values(E.keyValues(r, metric)).reduce((total, v) => total + v, 0);
		check(near(sum, r.metrics[metric]), `key parts: ${metric} keys add up to ${sum}`);
	}
}

// ============================================
// ======= 4c/ Row jumps, pairs and words =====
// ============================================

// (row-jump) Worked by hand on QWERTY ISO, whose rows are 1 (digits) to 4
// (bottom). « qz ex ea 4d ej » has five key bigrams without a thumb (the
// space is the left thumb's): E→X (left middle then ring, 2 and 4) and 4→D
// (left index then middle, 1 and 3) jump two rows on adjacent fingers, E→A
// (middle then pinky, 2 and 3) one row on fingers one apart; Q→Z (left
// pinky, rows 2 and 4) is one finger's jump, an SFB and no row jump
// (maintainer, 2026-11-21: no double count); E→J changes hands. Row jumps
// are 3 of 5 = 60 %, each key of a jump takes half of its 20 %, and the
// score weighs them by their grades (section 16b).
{
	const qwerty = byId.get('qwerty');
	const tables = E.ngramsFromText('qz ex ea 4d ej');
	const result = E.analyse(qwerty, tables, { keyboard: 'iso', keyGroups: true });
	check(near(result.metrics.row_jump, 60), `row jumps: ${result.metrics.row_jump} %, expected 60`);
	check(E.METRICS.row_jump.better === 'lower', 'row jumps: a penalty');
	check('row_jump' in result.score.contributions, 'row jumps: part of the score');
	check(
		E.KEY_COST_METRICS.includes('row_jump') && !E.KEY_INFO_METRICS.includes('row_jump'),
		'row jumps: part of the points a key costs'
	);
	check(
		near(result.parts.row_jump.adjacent_two_rows, 40) &&
			near(result.parts.row_jump.one_apart_one_row, 20),
		`row jumps: two adjacent two-row jumps and one one-row jump ${JSON.stringify(result.parts.row_jump)}`
	);
	const parts = E.keyValues(result, 'row_jump');
	for (const [code, expected] of Object.entries({
		KeyQ: 0,
		KeyZ: 0,
		KeyE: 20,
		KeyX: 10,
		Digit4: 10,
		KeyD: 10,
		KeyA: 10,
		KeyJ: 0
	}))
		check(
			near(parts[code], expected),
			`row jumps: ${code} carries ${parts[code]}, not ${expected}`
		);
	const groups = result.topGroups.row_jump.map((g) => `${g.keys.join('+')}:${g.count}:${g.share}`);
	check(
		JSON.stringify(groups.slice().sort()) ===
			JSON.stringify(['Digit4+KeyD:1:20', 'KeyE+KeyA:1:20', 'KeyE+KeyX:1:20']),
		`row jumps: the board's jumps are ${JSON.stringify(groups)}`
	);
	// The same row, the other hand or one finger is no jump.
	const none = E.analyse(qwerty, E.ngramsFromText('sd ej rf'), { keyboard: 'iso' });
	check(none.metrics.row_jump === 0, `row jumps: « sd ej rf » has ${none.metrics.row_jump} %`);

	// (bigram-matrix) The same text, pair by pair: each pair's class from the
	// one visitor, its share of the five bigrams, and its points with the
	// default weights and grades: Q→Z a two-row SFB (grade 2), flat and by its
	// travel (Q and Z 40.691 mm apart, × 1.7 for the pinky: 69.174 mm),
	// −2 × 5 × 20 − 0.26 × 20 × 69.174 = −559.707; 4→D a full scissor, a row
	// jump on adjacent fingers (2.5 × 1) and an outward roll (−3 × 20 − 2.5 ×
	// 20 + 0.5 × 20 = −100), E→A an outward roll and a one-row jump of fingers
	// one apart (10 − 2.5 × 0.5 × 0.5 × 20 = −2.5), E→X one and a row jump
	// on adjacent fingers (10 − 50 = −40), E→J a hand change (0).
	const matrix = E.bigramMatrix(qwerty, tables, { keyboard: 'iso' });
	check(matrix.bigrams === 5, `bigram matrix: ${matrix.bigrams} bigrams, expected 5`);
	const byPair = new Map(matrix.pairs.map((p) => [p.keys.join('+'), p]));
	const expected = {
		'KeyQ+KeyZ': [['sfb'], -559.7068296797407],
		'Digit4+KeyD': [['roll_out', 'row_jump', 'scissors'], -100],
		'KeyE+KeyA': [['roll_out', 'row_jump'], -2.5],
		'KeyE+KeyX': [['roll_out', 'row_jump'], -40],
		'KeyE+KeyJ': [['hand_change'], 0]
	};
	check(matrix.pairs.length === 5, `bigram matrix: ${matrix.pairs.length} pairs, expected 5`);
	for (const [pair, [events, points]] of Object.entries(expected)) {
		const got = byPair.get(pair);
		check(got, `bigram matrix: no pair ${pair}`);
		if (!got) continue;
		check(
			JSON.stringify(got.events.slice().sort()) === JSON.stringify(events),
			`bigram matrix: ${pair} is ${got.events.join(', ')}`
		);
		check(got.count === 1 && near(got.share, 20), `bigram matrix: ${pair} share ${got.share}`);
		check(near(got.points, points), `bigram matrix: ${pair} = ${got.points} points, not ${points}`);
	}
	check(matrix.keys[0] === 'KeyE', `bigram matrix: the busiest key is ${matrix.keys[0]}`);
	check(!matrix.keys.includes('Space'), 'bigram matrix: no thumb key');
	const heavier = E.bigramMatrix(qwerty, tables, {
		keyboard: 'iso',
		weights: { sfb: 1, sfb_distance: 0 }
	});
	check(
		near(heavier.pairs.find((p) => p.keys.join('+') === 'KeyQ+KeyZ').points, -2 * 20),
		'bigram matrix: the points follow the weights'
	);
	// On a real text, the pairs add up to analyse()'s bigram metrics and their
	// part of the score. sfb_distance also counts the skipgrams, which no pair
	// holds: its weight is 0 here, and its pairs' part is checked on « ed »
	// (section « analyser-ideas »).
	const swann = E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8').slice(0, 20000));
	const pairWeights = { weights: { sfb_distance: 0 } };
	for (const id of ['azerty', 'ergopti']) {
		const r = E.analyse(byId.get(id), swann, pairWeights);
		const m = E.bigramMatrix(byId.get(id), swann, pairWeights);
		check(m.bigrams === r.coverage.bigrams, `bigram matrix: ${id} counts ${m.bigrams} bigrams`);
		const bigramMetrics = Object.keys(E.METRICS).filter((k) => E.METRICS[k].of === 'bigrams');
		for (const metric of bigramMetrics) {
			const share = m.pairs
				.filter((p) => p.events.includes(metric))
				.reduce((sum, p) => sum + p.share, 0);
			check(near(share, r.metrics[metric]), `bigram matrix: ${id} ${metric} pairs ${share}`);
		}
		const points = m.pairs.reduce((sum, p) => sum + p.points, 0);
		const scored = bigramMetrics.reduce((sum, k) => sum + (r.score.contributions[k] || 0), 0);
		check(near(points, scored), `bigram matrix: ${id} pairs give ${points} points, not ${scored}`);
	}

	// (word-effort) Words: letters and marks folded to lower case, an
	// apostrophe or a digit cuts them, one letter is no word, the most
	// frequent first and the table bounded.
	const words = E.wordsFromText("L'homme a vu l'Homme. Ça, ça 4d ÇA");
	check(
		JSON.stringify(words) === JSON.stringify({ ça: 3, homme: 2, vu: 1 }),
		`words: ${JSON.stringify(words)}`
	);
	const many = {};
	for (let i = 0; i < E.WORD_TABLE_SIZE + 50; i++)
		many[`w${String.fromCharCode(97 + (i % 26))}${i}`] = i + 1;
	const bounded = E.wordTable(many);
	check(
		Object.keys(bounded).length === E.WORD_TABLE_SIZE,
		'words: the table keeps WORD_TABLE_SIZE'
	);
	check(Object.values(bounded)[0] === E.WORD_TABLE_SIZE + 50, 'words: the most frequent first');
	check(E.countWords('ab ab', 3).ab === 6, 'words: a word list counts each word its count');
	// (word-prototype) A word named like an Object property counts from zero.
	const proto = E.wordsFromText('constructor Constructor hasOwnProperty');
	check(proto.constructor === 2 && proto.hasownproperty === 1, `words: ${JSON.stringify(proto)}`);
	// Each word measured alone, worked by hand on QWERTY with the default
	// weights and grades: « qz » is one bigram, a two-row SFB (100 % × 5 × 2 =
	// 1000 points flat, and 0.26 × 100 × 69.174 = 1798.534 by its travel: Q
	// and Z 40.691 mm apart, × 1.7 for the pinky) with a mean travel of
	// (19.636 + 21.299) / 2 mm (Q and Z from the pinky's home), × 1.7 for the
	// pinky; « ea » is a roll from the top row to home (19.636 / 2 mm of the
	// middle finger, × 1.1) and a one-row jump of fingers one apart (2.5 × 0.5
	// × 0.5 × 100 = 62.5).
	const efforts = E.wordEfforts(qwerty, { qz: 1, ea: 3, qé: 2 }, { keyboard: 'iso' });
	const board = E.keyboard('iso');
	const reach = (code) => board.reach[board.index.get(code)];
	const qz = efforts.words.find((w) => w.word === 'qz');
	const ea = efforts.words.find((w) => w.word === 'ea');
	check(near(qz.parts.sfb, 1000), `word effort: qz SFB part ${qz.parts.sfb}`);
	check(
		near(qz.parts.sfb_distance, 1798.5341483987033),
		`word effort: qz SFB travel part ${qz.parts.sfb_distance}`
	);
	check(
		near(qz.parts.distance, (1.7 * (reach('KeyQ') + reach('KeyZ'))) / 2),
		`word effort: qz travel ${qz.parts.distance}`
	);
	check(
		near(qz.effort, 1000 + 1798.5341483987033 + (1.7 * (reach('KeyQ') + reach('KeyZ'))) / 2),
		`word effort: qz ${qz.effort}`
	);
	check(near(ea.effort, (1.1 * reach('KeyE')) / 2 + 62.5), `word effort: ea ${ea.effort}`);
	check(efforts.words[0].word === 'qz', 'word effort: the hardest first');
	check(
		efforts.unsupported.length === 1 && efforts.unsupported[0].word === 'qé',
		'word effort: a word QWERTY cannot type is listed apart'
	);
	check(near(efforts.mean, (qz.effort + 3 * ea.effort) / 4), `word effort: mean ${efforts.mean}`);
	check(
		near(
			E.wordEfforts(
				qwerty,
				{ qz: 1 },
				{
					keyboard: 'iso',
					weights: { sfb: 1, sfb_distance: 0, distance: 0 }
				}
			).words[0].effort,
			2 * 100
		),
		'word effort: the weights apply'
	);
	// The distribution: two ranges from 0 to the hardest word, by occurrences.
	const bins = E.effortDistribution(efforts.words, 2);
	check(bins.length === 2 && bins[1].to === qz.effort, 'word effort: ranges up to the hardest');
	check(bins[0].count === 3 && bins[1].count === 1, `word effort: ${JSON.stringify(bins)}`);
	check(near(bins[0].share, 75) && bins[0].words === 1, 'word effort: shares of the occurrences');
	let refused = 0;
	for (const bad of [
		() => E.effortDistribution([], 0),
		() => E.wordEfforts(qwerty, { '': 1 }),
		() => E.wordEfforts(qwerty, { ab: 0 })
	])
		try {
			bad();
		} catch {
			refused++;
		}
	check(refused === 3, `word effort: ${refused} of 3 bad inputs refused`);
}

// ====================================
// ======= 5/ Incremental score =======
// ====================================

// scoreSession re-scores only the n-grams a change touches; it must give the
// full analysis's score after any change. Property: random swaps of any two
// cells (any level, dead keys and holes included), some dead-key rules
// changed, on layouts with dead keys and AltGr levels, several boards,
// formats and weights, with trials kept or dropped at random. Each trial's
// layout is compiled in part (compileCoreFrom): its ways must be those a
// whole compile gives, list for list.
{
	const SWAPS = 120;
	const SESSION_TOLERANCE = 1e-9;
	const sessionTable = E.prepareNgrams(
		E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8').slice(0, 30000))
	);
	let state = 20261116;
	const next = () => {
		state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
		return state / 4294967296;
	};
	const pick = (items) => items[Math.floor(next() * items.length)];
	// shareDead keeps the dead-key tables as one object, as the optimizer does
	// for the layouts it scores.
	const clone = (layout, shareDead) => ({
		id: layout.id,
		fingering: layout.fingering,
		rows: Object.fromEntries(Object.entries(layout.rows).map(([code, row]) => [code, row.slice()])),
		dead: shareDead
			? layout.dead
			: Object.fromEntries(
					Object.entries(layout.dead).map(([dead, rules]) => [dead, Object.assign({}, rules)])
				),
		command: Object.assign({}, layout.command)
	});
	/** A copy of layout with two cells swapped, or two dead-key outputs swapped. */
	const mutate = (layout) => {
		const editRules = next() < 0.15;
		const out = clone(layout, !editRules && next() < 0.5);
		const states = Object.keys(out.dead).filter((dead) => Object.keys(out.dead[dead]).length > 1);
		if (states.length && editRules) {
			const rules = out.dead[pick(states)];
			const [x, y] = [pick(Object.keys(rules)), pick(Object.keys(rules))];
			[rules[x], rules[y]] = [rules[y], rules[x]];
			return out;
		}
		const codes = Object.keys(out.rows);
		const [a, b] = [pick(codes), pick(codes)];
		const [i, j] = [Math.floor(next() * 4), Math.floor(next() * 4)];
		[out.rows[a][i], out.rows[b][j]] = [out.rows[b][j], out.rows[a][i]];
		return out;
	};
	const cases = [
		{ layout: 'azerty', options: { format: 'tkl' } },
		{ layout: 'ergol', options: {} },
		{ layout: 'ergopti', options: { keyboard: 'ansi', weights: { sfb: 9, distance: 0.5 } } },
		{ layout: 'bepo', options: { keyboard: 'corne', format: '60' } },
		// The weighted same-finger travel, the pinky–ring pairs and a floor (analyser-ideas).
		{
			layout: 'qwerty',
			options: { weights: { sfb_distance: 0.4, pinky_ring: 3 }, floors: { sfs: 1 } }
		},
		// q on Tab and a on Caps Lock (standard-board-character-keys-2026-11-24):
		// a swap that empties Tab keeps the session's board, and an unpressed
		// key changes no metric of the full analysis on its board without Tab.
		{ layout: 'typematrix', options: {} }
	];
	let trials = 0;
	let planned = 0;
	let worst = 0;
	// How the trials were walked: the layouts with choices must take the
	// incremental context walk, not only the whole-stream fallback.
	const walks = {};
	// How the trials were compiled ('incremental', 'whole' or 'none'), per layout.
	const compiles = {};
	// A compiled layout as text: each character's, dead state's and text's ways in order.
	const waysText = (compiled) =>
		JSON.stringify([
			[...compiled.ways].sort((a, b) => (a[0] < b[0] ? -1 : 1)),
			[...compiled.texts].sort((a, b) => (a[0] < b[0] ? -1 : 1)),
			compiled.distinct
		]);
	for (const { layout: id, options } of cases) {
		if (!byId.has(id)) {
			check(false, `incremental: the library has no ${id}`);
			continue;
		}
		let current = clone(byId.get(id));
		const session = E.scoreSession(current, sessionTable, options);
		const full = (layout) => E.analyse(layout, sessionTable, options).score.total;
		check(
			Math.abs(session.total - full(current)) <= SESSION_TOLERANCE,
			`incremental: ${id} starts at the full score`
		);
		for (let s = 0; s < SWAPS; s++) {
			const candidate = mutate(current);
			const trial = session.trial(candidate);
			walks[`${id}:${trial.walk}`] = (walks[`${id}:${trial.walk}`] || 0) + 1;
			compiles[`${id}:${trial.compile}`] = (compiles[`${id}:${trial.compile}`] || 0) + 1;
			const parsed = E.layoutFromRows(candidate);
			// The session's board: the start layout's (its fingering, its Tab key).
			const board = E.layoutKeyboard(byId.get(id), options.keyboard || 'iso');
			const whole = waysText(E.compileWays(parsed, board, null));
			if (waysText(trial.compiled) !== whole) {
				check(false, `incremental: ${id} swap ${s} compiles other ways than a whole compile`);
				break;
			}
			const analysis = E.analyse(candidate, sessionTable, options);
			// The plan made from the current one is the plan made from nothing,
			// to the last bit: each character's count per way and the chords.
			const typing = trial.typing();
			const plain = (report) => JSON.stringify([report.paths, report.chords]);
			if (plain(typing) !== plain(analysis.typing)) {
				check(false, `incremental: ${id} swap ${s} plans other ways than a plan from nothing`);
				break;
			}
			planned += 1;
			const expected = analysis.score.total;
			const gap = Math.abs(trial.total - expected);
			worst = Math.max(worst, gap);
			trials += 1;
			if (gap > SESSION_TOLERANCE * Math.max(1, Math.abs(expected))) {
				check(
					false,
					`incremental: ${id} swap ${s} scores ${trial.total}, the full score is ${expected}`
				);
				break;
			}
			if (next() < 0.5) {
				trial.commit();
				current = candidate;
				check(session.total === trial.total, `incremental: ${id} keeps a committed trial`);
				// The next trials are measured from the committed layout: the same one walks nothing.
				check(session.trial(candidate).changed === 0, `incremental: ${id} stands on its commit`);
			}
		}
	}
	check(trials >= cases.length * SWAPS, `incremental: only ${trials} trials ran`);
	check(planned === trials, `incremental: ${planned} of ${trials} plans compared`);
	// A trial's plan is written over by the next trial (the session keeps two
	// plans): committing an earlier trial must still keep its own layout.
	if (byId.has('ergol')) {
		const ergol = clone(byId.get('ergol'));
		const stale = E.scoreSession(ergol, sessionTable, {});
		const first = clone(ergol);
		[first.rows.KeyA, first.rows.KeyE] = [first.rows.KeyE, first.rows.KeyA];
		const second = clone(ergol);
		[second.rows.KeyI, second.rows.KeyU] = [second.rows.KeyU, second.rows.KeyI];
		const kept = stale.trial(first);
		const later = stale.trial(second);
		let replaced = false;
		try {
			kept.typing();
		} catch (error) {
			replaced = /later trial/.test(error.message);
		}
		check(
			replaced,
			'incremental: an earlier trial refuses to report a plan a later trial replaced'
		);
		kept.commit();
		const firstTotal = E.analyse(first, sessionTable, {}).score.total;
		check(
			Math.abs(stale.total - firstTotal) <= SESSION_TOLERANCE,
			`incremental: committing an earlier trial keeps its layout (${stale.total} vs ${firstTotal})`
		);
		check(stale.trial(first).changed === 0, 'incremental: the earlier trial is the current layout');
		const again = stale.trial(second);
		check(
			Math.abs(again.total - later.total) <= SESSION_TOLERANCE,
			'incremental: a later trial scores the same from the earlier commit'
		);
	}
	// A trial writes its compile into the session's spare maps, not into
	// copies of the current ones: two trials in a row hand out the same maps,
	// and a trial after a commit writes the other ones, leaving the committed
	// layout's maps as they were.
	if (byId.has('bepo')) {
		const bepo = clone(byId.get('bepo'), true);
		const spares = E.scoreSession(bepo, sessionTable, {});
		const swapped = (a, b) => {
			const out = clone(bepo, true);
			[out.rows[a], out.rows[b]] = [out.rows[b], out.rows[a]];
			return out;
		};
		const wholeText = (layout) => {
			const parsed = E.layoutFromRows(layout);
			const board = E.keyboard(parsed.fingering === 'angle' ? 'iso_angle' : 'iso');
			return waysText(E.compileWays(parsed, board, null));
		};
		const first = spares.trial(swapped('KeyA', 'KeyS'));
		const firstMaps = [first.compiled.ways, first.compiled.best, first.compiled.texts];
		const keptLayout = swapped('KeyF', 'KeyD');
		const second = spares.trial(keptLayout);
		check(
			first.compile === 'incremental' && second.compile === 'incremental',
			`incremental: bépo's letter swaps compile in part (${first.compile}, ${second.compile})`
		);
		check(
			second.compiled.ways === firstMaps[0] &&
				second.compiled.best === firstMaps[1] &&
				second.compiled.texts === firstMaps[2],
			'incremental: a trial reuses the spare maps of the trial before, instead of copying the current ones'
		);
		second.commit();
		const kept = second.compiled;
		const third = spares.trial(swapped('KeyE', 'KeyR'));
		check(
			third.compiled.ways !== kept.ways && third.compiled.best !== kept.best,
			'incremental: a trial after a commit writes the other spare maps'
		);
		check(
			waysText(third.compiled) === wholeText(swapped('KeyE', 'KeyR')) &&
				waysText(kept) === wholeText(keptLayout),
			"incremental: a later trial leaves the committed layout's maps as a whole compile gives them"
		);
	}
	// A trial's bookkeeping belongs to the ways and the call that build it:
	// the time a partial compile gives each joined way sits on the way, and
	// the engine's weak tables only cache what lives as long as a layout's
	// dead-key tables, a board or a table. Letter swaps on shared dead-key
	// tables, made a second time, write no weak-table entry (the times once
	// went into one, an entry per kept way, about a sixth of a bépo trial).
	if (byId.has('bepo')) {
		const weak = vm.runInContext('WeakMap.prototype', sandbox);
		const set = weak.set;
		let writes = 0;
		weak.set = function (key, value) {
			writes += 1;
			return set.call(this, key, value);
		};
		try {
			// Dead-key tables the engine has not seen: their rules are cached.
			E.scoreSession(clone(byId.get('bepo')), sessionTable, {});
			check(writes > 0, "incremental: the weak-table count sees the engine's caches");
			const bepo = clone(byId.get('bepo'), true);
			const session = E.scoreSession(bepo, sessionTable, {});
			const layouts = [
				['KeyA', 'KeyS'],
				['KeyE', 'KeyR'],
				['KeyF', 'KeyD'],
				['KeyU', 'KeyI']
			].map(([a, b]) => {
				const out = clone(bepo, true);
				[out.rows[a], out.rows[b]] = [out.rows[b], out.rows[a]];
				return out;
			});
			for (const layout of layouts) session.trial(layout);
			writes = 0;
			const compiled = layouts.map((layout) => session.trial(layout).compile);
			check(
				compiled.every((how) => how === 'incremental'),
				`incremental: bépo's repeated letter swaps compile in part (${compiled})`
			);
			check(
				writes === 0,
				`incremental: bépo's repeated letter swaps write ${writes} weak-table entries, none expected`
			);
		} finally {
			weak.set = set;
		}
	}
	// The partial compile must carry the trials, not the whole-compile fallback.
	for (const { layout: id } of cases)
		check(
			(compiles[`${id}:incremental`] || 0) >= SWAPS / 2,
			`incremental: ${id} compiles its trials in part: ${JSON.stringify(compiles)}`
		);
	for (const id of ['ergol', 'ergopti', 'bepo'])
		check(
			(walks[`${id}:context`] || 0) >= SWAPS / 2,
			`incremental: ${id} (several ways per character) re-walks its changed contexts: ${JSON.stringify(walks)}`
		);
	// Every walk is held to the full score: each must have run.
	for (const walk of ['stream', 'context', 'whole'])
		check(
			Object.keys(walks).some((key) => key.endsWith(':' + walk)),
			`incremental: no trial took the ${walk} walk: ${JSON.stringify(walks)}`
		);
	// A trial leaves the session where it was until it is committed.
	const azerty = byId.get('azerty');
	const session = E.scoreSession(azerty, sessionTable, {});
	const before = session.total;
	const moved = clone(azerty);
	[moved.rows.KeyA, moved.rows.KeyQ] = [moved.rows.KeyQ, moved.rows.KeyA];
	const trial = session.trial(moved);
	check(trial.changed > 0, 'incremental: a swap of two letters changes their sequences');
	check(session.total === before, 'incremental: an uncommitted trial changes nothing');
	check(
		Math.abs(session.trial(azerty).total - before) <= SESSION_TOLERANCE,
		'incremental: the session still stands on the first layout'
	);
	// A layout measured on another board is refused, not scored wrongly.
	let refused = false;
	try {
		session.trial(Object.assign(clone(azerty), { fingering: 'angle' }));
	} catch (error) {
		refused = /keeps the board/.test(error.message);
	}
	check(refused, 'incremental: a trial on another board is refused');
	console.log(
		`  incremental: ${trials} trials, largest gap ${worst.toExponential(1)}, compiles ${JSON.stringify(compiles)}`
	);
}

// =================================
// ======= 6/ Ways of typing =======
// =================================

// A toy layout: code → base cell (string or {dead}), or the four cells.
const toy = (id, cells, dead) =>
	E.layoutFromRows({
		id,
		rows: Object.fromEntries(
			Object.entries(cells).map(([code, cell]) => [
				code,
				Array.isArray(cell) ? cell : [cell, null, null, null]
			])
		),
		dead: dead || {}
	});
const firstStep = (result, char) => result.typing.paths[char][0].steps[0][0];
const onlyKind = (result, char) =>
	result.typing.paths[char].length === 1 ? result.typing.paths[char][0].kind : 'several';

// « a. » and « b. »: the dot on KeyE (left middle finger, like a on KeyD) and
// on KeyU (right index, like b on KeyJ). Out of context both cost one press
// (the lower key, KeyE, is the fixed way); after a, KeyE is a same-finger
// bigram, so the dot is typed on KeyU, and after b on KeyE.
{
	const layout = toy('toy_dots', { KeyD: 'a', KeyJ: 'b', KeyE: '.', KeyU: '.' });
	const afterA = E.analyse(layout, E.ngramsFromText('a.'), { keyboard: 'iso' });
	const afterB = E.analyse(layout, E.ngramsFromText('b.'), { keyboard: 'iso' });
	check(
		firstStep(afterA, '.') === 'KeyU',
		`ways: « a. » types the dot on ${firstStep(afterA, '.')}`
	);
	check(
		firstStep(afterB, '.') === 'KeyE',
		`ways: « b. » types the dot on ${firstStep(afterB, '.')}`
	);
	check(
		afterA.metrics.sfb === 0 && afterB.metrics.sfb === 0,
		'ways: neither « a. » nor « b. » is an SFB'
	);
	const fixed = E.analyse(layout, E.ngramsFromText('a.'), { keyboard: 'iso', typing: 'fixed' });
	check(fixed.metrics.sfb === 100, 'ways: the fixed path types « a. » as an SFB');
	check(afterA.typing.cost < fixed.typing.cost, 'ways: the best path of « a. » costs less');
}

// Direct, AltGr or dead key, by the documented costs (default weights:
// distance 1/mm, home_row 0.3, pinky_load 0.3, sfb 5, sfb_distance 0.26, and
// the access weights modifier_usage 0.5, altgr_usage 5, dead_key_usage 3; the
// travel's finger grades index 1, middle 1.1, pinky 1.7, thumb 1; ISO
// reaches KeyR, KeyP, KeyE 19.636 mm, AltRight 69.056 mm). In « fé » there
// are 2 characters and 1 bigram, so a pair counts 100 × 2 per point of weight:
// - é on KeyR (left index, like f): 19.636 + 5 × 200 (a one-row SFB) + 0.26 ×
//   200 × 19.636 (its travel, F to R) = 2040.723;
// - AltGr+KeyL (home): −30 (home) + 69.056 (AltRight, a thumb) + 50
//   (modifier) + 500 (AltGr layer) = 589.056;
// - dead key KeyP then e on KeyE: 1.7 × 19.636 + 30 (pinky) + 1.1 × 19.636 +
//   300 (dead key) = 384.982, both pairs changing hands.
// Alone, é is typed directly (19.636 is the least). The user's access weights
// choose too: with altgr_usage 0, AltGr costs 89.056 and wins.
{
	const cells = {
		KeyF: 'f',
		KeyR: 'é',
		KeyE: 'e',
		KeyL: [null, null, 'é', null],
		KeyP: { dead: 'acute' }
	};
	const dead = { acute: { e: 'é' } };
	const full = toy('toy_access', cells, dead);
	const alone = E.analyse(full, E.ngramsFromText('é'), { keyboard: 'iso' });
	check(onlyKind(alone, 'é') === 'direct', `ways: é alone is typed ${onlyKind(alone, 'é')}`);
	const afterF = E.analyse(full, E.ngramsFromText('fé'), { keyboard: 'iso' });
	check(onlyKind(afterF, 'é') === 'dead', `ways: « fé » types é by ${onlyKind(afterF, 'é')}`);
	// f on the home row (−30), é through the dead key (384.982), over 2 characters.
	check(
		Math.abs(afterF.typing.cost - (-30 + 384.982) / 2) < 1e-3,
		`ways: « fé » costs ${afterF.typing.cost}`
	);
	check(afterF.metrics.altgr_usage === 0, 'ways: « fé » through the dead key holds no AltGr');
	const cheapAltGr = E.analyse(full, E.ngramsFromText('fé'), {
		keyboard: 'iso',
		weights: { altgr_usage: 0 }
	});
	check(
		onlyKind(cheapAltGr, 'é') === 'altgr',
		`ways: with altgr_usage 0, « fé » types é by ${onlyKind(cheapAltGr, 'é')}`
	);
	check(
		Math.abs(cheapAltGr.typing.cost - (-30 + 89.056) / 2) < 1e-3,
		`ways: « fé » with altgr_usage 0 costs ${cheapAltGr.typing.cost}`
	);
	check(
		cheapAltGr.metrics.altgr_usage === 50 && cheapAltGr.metrics.modifier_usage === 50,
		'ways: AltGr types one character of two, counted in altgr_usage and modifier_usage'
	);
	check(
		cheapAltGr.typing.access.altgr_usage === 0 && afterF.typing.access.altgr_usage === 5,
		'ways: a result names the access weights its ways were chosen by'
	);
	// A dearer dead key sends é back to AltGr: 89.056 + 500 < 19.636 + 30 + 19.636 + 1000.
	const dearDead = E.analyse(full, E.ngramsFromText('fé'), {
		keyboard: 'iso',
		weights: { dead_key_usage: 10 }
	});
	check(
		onlyKind(dearDead, 'é') === 'altgr',
		`ways: with dead_key_usage 10, « fé » types é by ${onlyKind(dearDead, 'é')}`
	);
	const noAltGr = toy('toy_access_dead', Object.assign({}, cells, { KeyL: null }), dead);
	const deadKey = E.analyse(noAltGr, E.ngramsFromText('fé'), { keyboard: 'iso' });
	check(
		onlyKind(deadKey, 'é') === 'dead',
		`ways: without AltGr, « fé » types é by ${onlyKind(deadKey, 'é')}`
	);
	check(deadKey.metrics.dead_key_usage === 50, 'ways: the dead key types one character of two');
}

// Ergo-L types é as its one dead key (KeyO, right ring finger, top row) then
// s (KeyS). « ié »: i on KeyL (right ring, home row), so the stream is KeyL
// KeyO KeyS: KeyL → KeyO is an SFB (one finger, two keys), KeyO → KeyS changes
// hands: SFB 1 of 2 key bigrams, 50 %. « éi »: KeyO KeyS KeyL, no SFB, and the
// skipgram KeyO … KeyL is the one key trigram, SFS 100 %. The dead key's press
// is a keystroke of the stream on its own finger, both before and after.
{
	const ergol = byId.get('ergol');
	const ie = E.analyse(ergol, E.ngramsFromText('ié'), {});
	const steps = ie.typing.paths['é'];
	check(
		steps.length === 1 && steps[0].steps.map(([code]) => code).join(' ') === 'KeyO KeyS',
		`Ergo-L: « ié » types é by ${JSON.stringify(steps)}`
	);
	check(
		ie.metrics.sfb === 50,
		`Ergo-L: « ié » has SFB ${ie.metrics.sfb} %, i → dead key is one of 2`
	);
	const pairs = E.bigramMatrix(ergol, E.ngramsFromText('ié'), {}).pairs;
	const sfbPairs = pairs.filter((p) => p.events.includes('sfb')).map((p) => p.keys.join('>'));
	check(
		sfbPairs.join(' ') === 'KeyL>KeyO',
		`Ergo-L: the SFB of « ié » is i → dead key, found ${sfbPairs.join(' ')}`
	);
	const ei = E.analyse(ergol, E.ngramsFromText('éi'), {});
	check(
		ei.metrics.sfb === 0 && ei.metrics.sfs === 100,
		`Ergo-L: « éi » has SFB ${ei.metrics.sfb} % and SFS ${ei.metrics.sfs} %`
	);
	// The optimizer's session types by the same access weights as analyse().
	const text = E.ngramsFromText('ié ça, l’été où « il » a dû voir ê à è (là) !');
	for (const weights of [{}, { altgr_usage: 0, dead_key_usage: 10 }]) {
		const total = E.analyse(ergol, text, { weights }).score.total;
		const session = E.scoreSession(ergol, text, { weights }).total;
		check(
			Math.abs(total - session) < 1e-9,
			`Ergo-L: scoreSession ${session} differs from analyse ${total} with ${JSON.stringify(weights)}`
		);
	}
}

// A two-character output: AltGr+KeyR types « ab ». With a on KeyQ and b on
// KeyA (both the left pinky) the two taps cost 49.636 + 0 + 2000 (SFB), the
// chord 19.636 + 69.056 + 2 × 50 (two characters with AltGr) = 188.692: the
// chord wins. With a on KeyF and b on KeyJ the taps cost −30 − 30 = −60.
{
	const chord = [null, null, 'ab', null];
	const sfbLayout = toy('toy_chord', { KeyQ: 'a', KeyA: 'b', KeyR: chord });
	const viaChord = E.measure(sfbLayout, E.ngramsFromText('ab'), { keyboard: 'iso' });
	check(viaChord.typing.chords.ab === 1, 'chords: « ab » is typed with its chord');
	check(
		viaChord.metrics.sfb === 0 && viaChord.coverage.typed === 2,
		'chords: no SFB, two characters'
	);
	check(near(viaChord.metrics.modifier_usage, 100), 'chords: both characters typed with AltGr');
	const apart = toy('toy_chord_apart', { KeyF: 'a', KeyJ: 'b', KeyR: chord });
	const viaTaps = E.measure(apart, E.ngramsFromText('ab'), { keyboard: 'iso' });
	check(Object.keys(viaTaps.typing.chords).length === 0, 'chords: two cheap taps beat the chord');
	check(
		viaTaps.coverage.typed === 2 && viaTaps.metrics.modifier_usage === 0,
		'chords: typed by two taps'
	);
}

// One way per character: the best path is the fixed path, metric for metric.
for (const id of ['qwerty', 'azerty']) {
	const tables = E.ngramsFromText(STREAM_TEXT);
	const best = E.analyse(byId.get(id), tables, { keyboard: 'iso' });
	const fixed = E.analyse(byId.get(id), tables, { keyboard: 'iso', typing: 'fixed' });
	for (const metric of Object.keys(E.METRICS))
		check(
			best.metrics[metric] === fixed.metrics[metric],
			`ways: ${id} ${metric} moved without a choice`
		);
	// AZERTY types à, è and ù with its dead grave accent too, dearer than their own keys.
	check(
		best.typing.changed === 0 && best.typing.alternatives > 0 === (id === 'azerty'),
		`ways: ${id} changes nothing (${best.typing.alternatives} alternatives)`
	);
}
let refused = false;
try {
	E.analyse(byId.get('qwerty'), E.ngramsFromText('a'), { typing: 'fastest' });
} catch {
	refused = true;
}
check(refused, 'ways: an unknown typing mode is refused');

// Property: where the characters with several ways stand at least three
// places apart, the best path never costs more than the fixed one (random
// toy layouts and texts from a fixed seed).
{
	let seed = 20261116;
	const random = () => {
		seed = (seed + 0x6d2b79f5) | 0;
		let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
		t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
	const pick = (list) => list[Math.floor(random() * list.length)];
	const codes = E.typingCodes().filter((code) => /^Key/.test(code));
	const singles = 'abcdefghijkl'.split('');
	const multis = ['.', ',', 'é'];
	for (let trial = 0; trial < 40; trial++) {
		const free = codes.slice().sort(() => random() - 0.5);
		const rows = {};
		for (const char of singles) rows[free.pop()] = [char, null, null, null];
		for (const char of multis)
			for (let copy = 0; copy < 2 + Math.floor(random() * 2); copy++) {
				const code = free.pop();
				rows[code] = [null, null, null, null];
				rows[code][random() < 0.5 ? 0 : 2] = char;
			}
		const layout = E.layoutFromRows({ id: `toy_random_${trial}`, rows });
		let text = '';
		for (let i = 0; i < 300; i++) {
			text += pick(singles) + pick(singles) + pick(singles);
			if (random() < 0.7) text += pick(multis);
			if (random() < 0.1) text += '\n';
		}
		const tables = E.ngramsFromText(text);
		const best = E.analyse(layout, tables, { keyboard: 'iso' });
		const fixed = E.analyse(layout, tables, { keyboard: 'iso', typing: 'fixed' });
		check(
			best.typing.cost <= fixed.typing.cost + 1e-9,
			`ways: trial ${trial} best path ${best.typing.cost} above the fixed ${fixed.typing.cost}`
		);
	}
}

// ==================================================
// ======= 7/ Coverage and simplicity bonuses =======
// ==================================================

// Distinct characters: a A s S ß, à À through the dead key, c h from the
// output « ch », and " (typed for « by substitution, which does not count): 10.
{
	const layout = toy(
		'toy_coverage',
		{
			KeyA: ['a', 'A', null, null],
			KeyS: ['s', 'S', 'ß', null],
			KeyQ: { dead: 'grave' },
			KeyW: 'ch',
			KeyZ: '"'
		},
		{ grave: { a: 'à', A: 'À' } }
	);
	const result = E.analyse(layout, E.ngramsFromText('a«'), { keyboard: 'iso' });
	check(
		result.metrics.distinct_chars === 10,
		`coverage: ${result.metrics.distinct_chars} characters, not 10`
	);
	check(
		near(result.metrics.coverage_bonus, 1),
		`coverage: bonus ${result.metrics.coverage_bonus}, not 1 %`
	);
}
// Past the cap (1,000): 39 keys × 4 levels and 6 dead keys over those 156
// characters, with e and d, type 1,094 characters, a bonus of 100 %.
const bigLayout = (() => {
	const iso = E.keyboard('iso');
	const codes = E.typingCodes().filter(
		(code) => iso.index.has(code) && !['KeyE', 'KeyD', 'KeyJ', 'Space'].includes(code)
	);
	const rows = {};
	const typed = [];
	for (let i = 0; i < 39; i++) {
		rows[codes[i]] = [0, 1, 2, 3].map((level) => String.fromCodePoint(0x400 + i * 4 + level));
		typed.push(...rows[codes[i]]);
	}
	const dead = {};
	for (let j = 0; j < 6; j++) {
		rows[codes[39 + j]] = [{ dead: `s${j}` }, null, null, null];
		dead[`s${j}`] = Object.fromEntries(
			typed.map((char, i) => [char, String.fromCodePoint(0x1000 + j * 156 + i)])
		);
	}
	rows.KeyE = ['e', null, null, null];
	rows.KeyD = ['d', null, null, null];
	return E.layoutFromRows({ id: 'toy_big', rows, dead });
})();
{
	const result = E.analyse(bigLayout, E.ngramsFromText('ed'), { keyboard: 'iso' });
	check(
		result.metrics.distinct_chars === 1094,
		`coverage: big layout has ${result.metrics.distinct_chars}`
	);
	check(result.metrics.coverage_bonus === 100, 'coverage: the bonus stops at the cap');
	// e on KeyE and d on KeyD (one finger) against e and d on two hands: many
	// more characters never outweigh the SFBs.
	const small = toy('toy_small', { KeyE: 'e', KeyJ: 'd' });
	const ranked = E.compare([bigLayout, small], E.ngramsFromText('ed ed ed'), { keyboard: 'iso' });
	check(ranked[0].layout.id === 'toy_small', 'coverage: more characters do not outrank worse SFBs');
	// One point of SFB costs its flat weight and its travel, one key (19.05 mm)
	// at the least, on a finger of factor 1.
	const w = E.defaultWeights();
	const sfbPoint = w.sfb + w.sfb_distance * 19.05;
	check(
		w.coverage_bonus * 100 < sfbPoint,
		'coverage: the whole bonus is worth less than one point of SFB'
	);
	check(
		w.simplicity * 100 < sfbPoint,
		'simplicity: the whole bonus is worth less than one point of SFB'
	);
}

// Simplicity rules, each with a case that passes and one that fails.
{
	const rule = (cells, dead, id) =>
		E.analyse(toy(`toy_simple_${id}`, cells, dead), E.ngramsFromText('e'), { keyboard: 'iso' })
			.simplicity;
	const circ = { circ: { e: 'ê' } };
	check(
		rule({ KeyE: 'e', KeyQ: { dead: 'circ' } }, circ, 'dead').accents.value === 100,
		'simplicity: dead key then e for ê'
	);
	check(
		rule({ KeyE: 'e', KeyK: [null, null, 'ê', null] }, {}, 'far').accents.value === 0,
		'simplicity: ê on AltGr of another key'
	);
	check(
		rule({ KeyE: 'e', KeyK: 'ê' }, {}, 'own').accents === null,
		'simplicity: a key of its own is not measured'
	);
	check(
		rule({ KeyU: '(', KeyI: ')' }, {}, 'pair').pairs.value === 100,
		'simplicity: ( then ) on the next key'
	);
	check(
		rule({ KeyU: ')', KeyI: '(' }, {}, 'reversed').pairs.value === 50,
		'simplicity: ) before ( is half'
	);
	check(
		rule({ KeyU: ['(', ')', null, null] }, {}, 'shift').pairs.value === 50,
		'simplicity: ( and ) on one key is half'
	);
	check(rule({ KeyU: '(', KeyP: ')' }, {}, 'apart').pairs.value === 0, 'simplicity: ( and ) apart');
	const digits = (order) =>
		Object.fromEntries(order.split('').map((d, i) => [`Digit${(i + 1) % 10}`, d]));
	check(
		rule(digits('1234567890'), {}, 'digits').digits.value === 100,
		'simplicity: digits in order'
	);
	check(
		rule(digits('0987654321'), {}, 'reversed_digits').digits.value === 0,
		'simplicity: digits reversed'
	);
	const mixed = E.analyse(
		toy('toy_simple_mixed', { KeyU: '(', KeyI: ')', ...digits('0987654321') }),
		E.ngramsFromText('e'),
		{
			keyboard: 'iso'
		}
	);
	check(
		mixed.metrics.simplicity === 50,
		`simplicity: the mean of the measured rules, ${mixed.metrics.simplicity}`
	);
}

// ========================
// ======= 8/ Speed =======
// ========================

const prepared = E.prepareNgrams(E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8')));
const speed = relativeSpeed({
	items: library,
	chunk: SPEED_CHUNK,
	reference: tableWalk(prepared),
	subject: (layouts) => E.compare(layouts, prepared, {}),
	bound: SPEED_WALKS_BOUND,
	maxRounds: SPEED_ROUNDS
});
const elapsedMs = speed.subjectMs;
reportMeasured('library analysis, reference walks of the table', speed.ratio, SPEED_WALKS_BOUND);
check(
	speed.ratio <= SPEED_WALKS_BOUND,
	`speed: analysing ${library.length} layouts costs ${speed.ratio.toFixed(1)} reference walks ` +
		`of the table (bound ${SPEED_WALKS_BOUND}): ${speed.subjectMs.toFixed(0)} ms against ` +
		`${speed.referenceMs.toFixed(0)} ms, fastest chunks of ${speed.rounds} rounds`
);

// =========================
// ======= 9/ Golden =======
// =========================

vm.runInContext(fs.readFileSync(DON_QUICHOTTE_PATH, 'utf8'), sandbox, {
	filename: DON_QUICHOTTE_PATH
});
// The mark is an index on QWERTY's total: QWERTY reads 100 and the marks rank
// the layouts exactly as their totals do (the ranking before the mark).
function marksRankAsTotals(analysed, where) {
	const qwerty = analysed.find((r) => r.layout.id === 'qwerty');
	check(qwerty && qwerty.score.mark === 100, `mark: QWERTY on ${where} reads 100`);
	const byTotal = analysed.slice().sort((a, b) => b.score.total - a.score.total);
	check(
		byTotal.every(
			(r, i) =>
				i === 0 ||
				Math.sign(byTotal[i - 1].score.mark - r.score.mark) ===
					Math.sign(byTotal[i - 1].score.total - r.score.total)
		),
		`mark: the marks on ${where} rank the layouts as their totals do`
	);
}
const goldenCorpora = {
	corpus_nemolivier: prepared,
	fr_don_quichotte: E.prepareNgrams(
		vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox).fr_don_quichotte
	)
};
const metricIds = Object.keys(E.METRICS);
const measured = {};
for (const [corpus, table] of Object.entries(goldenCorpora)) {
	measured[corpus] = {};
	const analysedHere = [];
	for (const layout of library) {
		const analysed = E.analyse(layout, table, {});
		measured[corpus][layout.id] = metricIds.map((id) => analysed.metrics[id]);
		analysedHere.push(analysed);
	}
	marksRankAsTotals(analysedHere, corpus);
}
// QWERTY reads 100 on every built-in corpus, each one costing QWERTY points:
// the mark is readable on all of them with the default settings.
{
	const generated = path.dirname(DON_QUICHOTTE_PATH);
	const corpora = {};
	vm.createContext(corpora);
	const files = fs.readdirSync(generated).filter((name) => /^corpus_.+\.js$/.test(name));
	for (const name of files)
		vm.runInContext(fs.readFileSync(path.join(generated, name), 'utf8'), corpora, {
			filename: name
		});
	const tables = corpora.LAYOUT_ANALYSIS_CORPORA;
	check(
		files.length >= 50 && Object.keys(tables).length === files.length,
		`mark: ${files.length} corpus files hold ${Object.keys(tables).length} corpora`
	);
	for (const [id, table] of Object.entries(tables)) {
		const qwerty = E.analyse(byId.get('qwerty'), table, {});
		check(
			qwerty.score.mark === 100 && qwerty.score.reference < 0,
			`mark: QWERTY on ${id} reads ${qwerty.score.mark} (it costs ${-qwerty.score.reference} points)`
		);
	}
}
// The layouts with a thumb letter on the boards whose thumb keys they use:
// on the default keyboard they are incomplete, which pins little of them.
const THUMB_GOLDEN_BOARD = 'ergodox';
const thumbLayouts = library.filter((layout) =>
	E.thumbKeys().some((code) => (layout.rows[code] || []).some((cell) => cell !== null))
);
const measuredThumbs = {};
for (const [corpus, table] of Object.entries(goldenCorpora)) {
	measuredThumbs[corpus] = {};
	for (const layout of thumbLayouts) {
		const analysed = E.analyse(layout, table, { keyboard: THUMB_GOLDEN_BOARD });
		measuredThumbs[corpus][layout.id] = metricIds.map((id) => analysed.metrics[id]);
		check(
			near(analysed.score.mark, 100 * (2 - analysed.score.total / analysed.score.reference)),
			`mark: ${layout.id} on ${corpus} on ${THUMB_GOLDEN_BOARD} reads its index on QWERTY there`
		);
	}
}
let goldenValues = 0;
let goldenGap = 0;
if (UPDATE_GOLDEN) {
	const golden = {
		_description:
			'Every metric of every library layout on both French corpora, on the default keyboard, and of the layouts with a thumb letter on the board of thumb_board (thumb_layouts), as analyse() gives them ({tools.test}/test-layout-analysis-engine.cjs, section 9): a speed-up of the engine must leave them unchanged. Values follow the order of metrics. Recorded again with node {tools.test}/test-layout-analysis-engine.cjs --update-golden only when a definition, a layout or a corpus changes on purpose.',
		metrics: metricIds,
		corpora: measured,
		thumb_board: THUMB_GOLDEN_BOARD,
		thumb_layouts: measuredThumbs
	};
	fs.writeFileSync(GOLDEN_PATH, `${JSON.stringify(golden, null, '\t')}\n`);
	// The repository's formatter packs the number arrays: the file keeps its style.
	const formatted = spawnSync(
		process.execPath,
		[require.resolve('prettier/bin/prettier.cjs'), '--write', GOLDEN_PATH],
		{ stdio: 'inherit' }
	);
	check(formatted.status === 0, `golden: prettier could not format ${GOLDEN_PATH}`);
	console.log(`test-layout-analysis-engine: golden recorded in ${GOLDEN_PATH}`);
} else {
	const golden = JSON.parse(fs.readFileSync(GOLDEN_PATH, 'utf8'));
	const update = 'record them with --update-golden if the change is deliberate';
	check(
		JSON.stringify(golden.metrics) === JSON.stringify(metricIds),
		`golden: metrics ${golden.metrics.join(' ')} differ from the engine's; ${update}`
	);
	check(
		golden.thumb_board === THUMB_GOLDEN_BOARD,
		`golden: the thumb layouts are recorded on ${golden.thumb_board}; ${update}`
	);
	for (const [section, corpus, layouts, expected] of Object.entries(measured)
		.map(([corpus, layouts]) => ['', corpus, layouts, golden.corpora[corpus] || {}])
		.concat(
			Object.entries(measuredThumbs).map(([corpus, layouts]) => [
				`${THUMB_GOLDEN_BOARD} `,
				corpus,
				layouts,
				(golden.thumb_layouts || {})[corpus] || {}
			])
		)) {
		check(
			Object.keys(expected).length === Object.keys(layouts).length,
			`golden: ${section}${corpus} has ${Object.keys(expected).length} layouts, the library ` +
				`${Object.keys(layouts).length}; ${update}`
		);
		for (const [id, values] of Object.entries(layouts)) {
			const want = expected[id];
			if (!want) {
				check(false, `golden: ${section}${corpus} lacks ${id}; ${update}`);
				continue;
			}
			values.forEach((value, i) => {
				const gap = Math.abs(value - want[i]) / Math.max(1, Math.abs(want[i]));
				goldenGap = Math.max(goldenGap, gap);
				goldenValues++;
				check(
					gap <= GOLDEN_TOLERANCE,
					`golden: ${section}${corpus} ${id} ${golden.metrics[i]} = ${value}, recorded ${want[i]}`
				);
			});
		}
	}
}

// ======================================
// ======= 10/ Incomplete layouts =======
// ======================================

{
	const french = goldenCorpora.fr_don_quichotte;
	/** A copy of a library layout with some characters taken off every level. */
	const without = (id, chars, newId) => {
		const layout = byId.get(id);
		const rows = Object.fromEntries(
			Object.entries(layout.rows).map(([code, row]) => [
				code,
				row.map((cell) => (typeof cell === 'string' && chars.includes(cell) ? null : cell))
			])
		);
		return Object.assign({}, layout, { id: newId, name: newId, rows });
	};
	const required = Array.from(
		vm.runInContext('LAYOUT_ANALYSIS_DATA', sandbox).model.required_characters
	);
	check(required.length === 53, `incomplete: ${required.length} required characters, expected 53`);
	// English layouts lack the French accents: unsupported, never incomplete.
	for (const id of ['qwerty', 'colemak']) {
		const result = E.analyse(byId.get(id), french, {});
		check(
			result.incomplete === false && result.coverage.missingRequired.length === 0,
			`incomplete: ${id} on Don Quichotte is flagged incomplete (${result.coverage.missingRequired.join('')})`
		);
		check(result.metrics.unsupported > 0, `incomplete: ${id} types every French character`);
	}
	const noK = without('ergopti', ['k', 'K'], 'ergopti_no_k');
	const noKResult = E.analyse(noK, french, {});
	check(
		noKResult.incomplete === true && noKResult.coverage.missingRequired.join('') === 'kK',
		`incomplete: Ergopti without k lacks ${JSON.stringify(noKResult.coverage.missingRequired)}`
	);
	const noSpace = without('qwerty', [' '], 'qwerty_no_space');
	const noSpaceResult = E.analyse(noSpace, french, {});
	check(
		noSpaceResult.incomplete === true && noSpaceResult.coverage.missingRequired.join('') === ' ',
		`incomplete: QWERTY without Space lacks ${JSON.stringify(noSpaceResult.coverage.missingRequired)}`
	);
	// « a » on its key but no « A » on the Shift level: each case is checked.
	const noCapital = without('qwerty', ['A'], 'qwerty_no_capital_a');
	const noCapitalResult = E.analyse(noCapital, french, {});
	check(
		noCapitalResult.incomplete === true &&
			noCapitalResult.coverage.missingRequired.join('') === 'A',
		`incomplete: QWERTY without « A » lacks ${JSON.stringify(noCapitalResult.coverage.missingRequired)}`
	);
	// The unusable Ergopti outscores QWERTY, and still ranks after it.
	const qwerty = E.analyse(byId.get('qwerty'), french, {});
	check(
		noKResult.score.total > qwerty.score.total,
		'incomplete: the test needs an incomplete layout that outscores a complete one'
	);
	const ranked = E.compare([noK, byId.get('qwerty'), noSpace, byId.get('ergopti')], french, {});
	check(
		ranked.map((r) => r.layout.id).join(' ') === 'ergopti qwerty ergopti_no_k qwerty_no_space' &&
			ranked.map((r) => r.rank).join(' ') === '1 2 3 4',
		`incomplete: ranking ${ranked.map((r) => `${r.rank}:${r.layout.id}`).join(' ')}`
	);
	const rescored = E.rescore(ranked, { sfb: 0 });
	check(
		rescored.slice(0, 2).every((r) => !r.incomplete) &&
			rescored.slice(2).every((r) => r.incomplete),
		'incomplete: a re-score keeps the complete layouts first'
	);
	check(
		E.rankOrder(qwerty, noKResult) < 0 && E.rankOrder(noKResult, qwerty) > 0,
		'incomplete: rankOrder puts the complete layout first'
	);
	let refused = false;
	try {
		E.rankOrder({ score: { total: 1 } }, qwerty);
	} catch {
		refused = true;
	}
	check(refused, 'incomplete: rankOrder refuses a result that does not say whether it is complete');
}

// =============================================
// ======= 11/ Whole French layouts type French =======
// =============================================

{
	// (optimot-unsupported) The library held Optimot as Oxeylyzer's letter block,
	// completed with the US number row: no à, è, ç, ê, ?, and 1.28 % of Don
	// Quichotte « unsupported ». It is now the whole layout with its dead ^ and
	// ¨, as are the other whole layouts whose accents only a dead key types.
	const french = goldenCorpora.fr_don_quichotte;
	for (const id of ['optimot', 'bvofrak1', 'qwerty_spanish']) {
		const layout = byId.get(id);
		const result = E.analyse(layout, french, {});
		check(
			result.metrics.unsupported < 0.05,
			`dead keys: ${id} leaves ${result.metrics.unsupported.toFixed(3)} % of Don Quichotte unsupported (${Object.keys(result.coverage.unsupportedChars).join('')})`
		);
	}
	const optimot = byId.get('optimot');
	const deadCells = Object.values(optimot.rows)
		.flat()
		.filter((cell) => cell && typeof cell === 'object')
		.map((cell) => cell.dead)
		.sort();
	// (official-layouts-2026-11-18) Optimot 1.8.0's thirteen dead keys.
	check(
		deadCells.join(' ') ===
			'abovedot abovering acute breve caron cedilla circumflex currency diaeresis grave horn macron tilde',
		`dead keys: Optimot's dead keys are ${deadCells.join(' ')}`
	);
	check(
		(optimot.dead.circumflex || {}).e === 'ê' && (optimot.dead.diaeresis || {}).i === 'ï',
		'dead keys: Optimot composes ê and ï'
	);
	check(
		E.analyse(optimot, E.ngramsFromText('être où ça ? Noël'), {}).metrics.unsupported === 0,
		'dead keys: Optimot types « être où ça ? Noël »'
	);
}

// ==================================================
// ======= 12/ Layouts as their official files ======
// ==================================================

{
	// (official-layouts-2026-11-18) Each fact below is read in the layout's
	// official file: Ergo-L's Kalamine TOML (ergol-v1.0.2), Optimot 1.8.0's
	// Linux XKB and XCompose (optimot.fr), xkeyboard-config's symbols/de and
	// symbols/es, dl.neo-layout.org/mine_2.39 and Engram-es's README. The
	// library held letter blocks completed with the US rows, KLA files without
	// their dead keys or AltGr level, and Mine as it was before April 2022.
	const cell = (id, code, level) => {
		const layout = byId.get(id);
		const row = layout && layout.rows[code];
		const value = row ? row[level] : undefined;
		return value && typeof value === 'object' ? `dead:${value.dead}` : value;
	};
	const rule = (id, state, typed) => ((byId.get(id) || { dead: {} }).dead[state] || {})[typed];
	const official = [
		// Ergo-L: the 1DK is the base of the key right of D, and 1DK + s is é.
		['ergol', 'KeyO', 0, 'dead:1dk'],
		['ergol', 'KeyO', 1, '!'],
		// Optimot 1.8.0: ^ ! ¨ ¡ on the key right of N, the AltGr arrows of 1.8.
		['optimot', 'Quote', 0, 'dead:circumflex'],
		['optimot', 'Quote', 2, 'dead:diaeresis'],
		['optimot', 'KeyR', 2, 'dead:acute'],
		['optimot', 'KeyS', 2, '↓'],
		['optimot', 'KeyD', 2, '↑'],
		['optimot', 'KeyX', 2, 'dead:grave'],
		['optimot', 'Backquote', 2, 'dead:currency'],
		// Neo 2: ; ? ! on level 3, the dead ^ ` ´ on level 1.
		['neo2_new', 'Slash', 2, ';'],
		['neo2_new', 'KeyH', 2, '?'],
		['neo2_new', 'KeyY', 2, '!'],
		['neo2_new', 'Backquote', 0, 'dead:circumflex'],
		['neo2_new', 'Equal', 0, 'dead:grave'],
		['neo2_new', 'BracketRight', 0, 'dead:acute'],
		// Bone, KOY, AdNW, Noted, Mine: their own 31st and 32nd keys.
		['bone', 'Quote', 0, 'q'],
		['bone', 'BracketLeft', 0, 'ß'],
		['koy', 'Quote', 0, 'f'],
		['koy', 'Slash', 0, 'j'],
		['koy', 'BracketLeft', 0, 'z'],
		['adnw', 'KeyP', 0, 'j'],
		['adnw', 'BracketLeft', 0, 'f'],
		['adnw', 'Quote', 0, 'ß'],
		['noted', 'Backslash', 0, 'dead:acute'],
		['mine', 'KeyQ', 0, 'j'],
		['mine', 'KeyT', 0, 'q'],
		['mine', 'BracketLeft', 0, 'z'],
		['mine', 'KeyL', 0, 's'],
		['mine', 'Semicolon', 0, 'h'],
		['mine', 'Backslash', 0, 'dead:acute'],
		// German QWERTZ: ü ö ä ß, the dead ^ and ´, Shift+7 is /.
		['qwertz', 'BracketLeft', 0, 'ü'],
		['qwertz', 'Semicolon', 0, 'ö'],
		['qwertz', 'Quote', 0, 'ä'],
		['qwertz', 'Minus', 0, 'ß'],
		['qwertz', 'Digit7', 1, '/'],
		['qwertz', 'Backquote', 0, 'dead:circumflex'],
		['qwertz', 'Equal', 0, 'dead:acute'],
		// Spanish QWERTY: Shift+7 is /, Shift+8 is (, the dead ´ right of ñ.
		['qwerty_spanish', 'Digit7', 1, '/'],
		['qwerty_spanish', 'Digit8', 1, '('],
		['qwerty_spanish', 'Semicolon', 0, 'ñ'],
		['qwerty_spanish', 'Quote', 0, 'dead:acute'],
		// Spanish Dvorak (xkeyboard-config): the dead ´ and ` and its R-H exchange.
		['spanish_dvorak', 'Quote', 0, 'dead:acute'],
		['spanish_dvorak', 'BracketLeft', 0, 'dead:grave'],
		['spanish_dvorak', 'KeyO', 0, 'h'],
		['spanish_dvorak', 'KeyJ', 0, 'r'],
		// Engram-es: ☆ in the middle of the home row, ¿¡ and ?! below it.
		['engram_es', 'KeyH', 0, 'dead:engram_star'],
		['engram_es', 'KeyB', 0, '¿'],
		['engram_es', 'KeyN', 1, '!'],
		['engram_es', 'BracketLeft', 0, 'w']
	];
	for (const [id, code, level, expected] of official)
		check(
			cell(id, code, level) === expected,
			`official layouts: ${id} ${code} level ${level} is ${cell(id, code, level)}, its official file has ${expected}`
		);
	for (const [id, state, typed, expected] of [
		['ergol', '1dk', 's', 'é'],
		['ergol', '1dk', 'e', 'è'],
		['ergol', '1dk', 'a', 'à'],
		['ergol', '1dk', 'n', 'ê'],
		['ergol', '1dk', 'c', 'ç'],
		// Optimot's own ^ and ¨ tables (its XCompose), not the plain accents.
		['optimot', 'circumflex', 'p', '|'],
		['optimot', 'circumflex', 'k', '='],
		['optimot', 'circumflex', 'n', 'ñ'],
		['optimot', 'circumflex', 'm', 'ç'],
		['optimot', 'circumflex', "'", '['],
		['optimot', 'diaeresis', 't', 'þ'],
		['optimot', 'currency', '$', '£'],
		['neo2_new', 'circumflex', 'e', 'ê'],
		['neo2_new', 'caron', 's', 'š'],
		['qwerty_spanish', 'acute', 'e', 'é'],
		['spanish_dvorak', 'acute', 'o', 'ó'],
		['engram_es', 'engram_star', 'a', 'á'],
		['engram_es', 'engram_star', 'n', 'ñ']
	])
		check(
			rule(id, state, typed) === expected,
			`official layouts: ${id} ${state} + ${typed} is ${rule(id, state, typed)}, its official file gives ${expected}`
		);
	// (neo-levels-2026-11-20) The Neo family's own levels (Mod3, Mod4,
	// Mod3+Mod4) and the dead-key sequences of three keys or more (Neo's
	// « ´ ^ a », Optimot 1.8's « ^ ^ u » and « ^ à e »), read in the same
	// files by tools/build/imports/import-xkb-layouts.cjs; before, the library had four
	// levels and two-key rules, so Neo lost ¿ ¡ and its Mod4 dead ¨.
	for (const [id, code, level, expected] of [
		['neo2_new', 'KeyH', 4, '¿'],
		['neo2_new', 'KeyY', 4, '¡'],
		['neo2_new', 'Equal', 4, 'dead:diaeresis'],
		['neo2_new', 'KeyK', 6, 'ℝ'],
		['bone', 'KeyH', 4, '¿'],
		['mine', 'KeyH', 4, '¿']
	])
		check(
			cell(id, code, level) === expected,
			`official layouts: ${id} ${code} level ${level} is ${cell(id, code, level)}, its official file has ${expected}`
		);
	for (const [id, mod3] of [
		['neo2_new', ['Backslash', 'CapsLock']],
		['koy', ['Backslash', 'CapsLock']],
		['noted', ['Quote', 'CapsLock']],
		['mine', ['Quote', 'CapsLock']]
	]) {
		const layout = byId.get(id);
		const modifiers = (layout && layout.modifiers) || {};
		check(
			JSON.stringify((modifiers.mod3 || {}).for_left_hand) === JSON.stringify(mod3) &&
				JSON.stringify((modifiers.mod4 || {}).for_left_hand) ===
					JSON.stringify(['AltRight', 'IntlBackslash']),
			`official layouts: ${id} holds Mod3 and Mod4 on ${JSON.stringify(modifiers)}`
		);
	}
	for (const [id, keys, expected] of [
		['neo2_new', ['acute', 'dead:circumflex', 'a'], 'ấ'],
		['neo2_new', ['stroke', 'p', 'h'], 'ℏ'],
		['optimot', ['circumflex', 'dead:circumflex', 'u'], 'ü'],
		['optimot', ['circumflex', 'à', 'e'], 'è']
	]) {
		const layout = byId.get(id) || { dead: {} };
		let state = keys[0];
		let typed;
		for (const key of keys.slice(1)) {
			typed = (layout.dead[state] || {})[key];
			if (typed && typeof typed === 'object') state = typed.dead;
		}
		check(
			typed === expected,
			`official layouts: ${id} ${keys.join(' + ')} types ${JSON.stringify(typed)}, its XCompose gives ${expected}`
		);
	}
	// The sequence is typed: three presses, no AltGr, for ü on Optimot.
	{
		const result = E.analyse(byId.get('optimot'), E.ngramsFromText('über über'), {});
		check(
			result.metrics.unsupported === 0 &&
				result.metrics.altgr_usage === 0 &&
				result.metrics.dead_key_usage > 0,
			`official layouts: Optimot types « über » with AltGr ${result.metrics.altgr_usage} % or ` +
				`${result.metrics.unsupported} % unsupported, not through ^ ^ u`
		);
	}
	// AdNW is one layout: KLA's copy of it is left out as a duplicate.
	check(!byId.has('adnw_kla'), 'official layouts: AdNW is in the library twice');
	// Each types its language's text in full.
	for (const [ids, text] of [
		[
			['neo2_new', 'bone', 'koy', 'adnw', 'noted', 'mine', 'qwertz'],
			'Größe, Übung; ändern? Ja! Öl: „Straße“ – (Fuß) @ 3 € mögen.'
		],
		[
			// The Neo family types ¿ and ¡ on Mod4.
			[
				'qwerty_spanish',
				'spanish_dvorak',
				'engram_es',
				'neo2_new',
				'bone',
				'bone_eszett_home',
				'koy',
				'adnw',
				'noted',
				'mine'
			],
			'¿Qué pasó, niño? ¡Ánimo, pingüino! Él lo dijo: «sí».'
		],
		[['optimot'], 'Ça ! Où ? « Noël » : être, naïf, cœur — [x] {y} | 1 = 2, ñ.']
	])
		for (const id of ids) {
			const result = E.analyse(byId.get(id), E.ngramsFromText(text), {});
			check(
				result.metrics.unsupported === 0,
				`official layouts: ${id} cannot type ${Object.keys(result.coverage.unsupportedChars).join('')}`
			);
		}
}

{
	// (library-block-own-letters-2026-11-22) A letter block types every letter
	// of its language. The library held Oxeylyzer's 30-key Morgenstern, whose
	// file drops the authors' eleventh home-row key: no b, 2 % of a German text
	// unsupported. It is now cmini's block, b right of w, . and ' above it.
	const LETTERS = { de: 'äöüß', en: '', es: 'ñ', fr: 'éèàçêù' };
	// No fuller source of BEO could be found (Oxeylyzer's beo.dof, copied by
	// its forks, is the only file): its block leaves è ç ê ù to no key.
	const KNOWN_GAPS = { beo: 'çèêù' };
	const blocks = JSON.parse(
		fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json'), 'utf8')
	).layouts.filter((entry) => entry.keys && entry.language in LETTERS);
	check(blocks.length >= MIN_LIBRARY, `block letters: only ${blocks.length} letter blocks`);
	for (const entry of blocks) {
		const letters = `abcdefghijklmnopqrstuvwxyz${LETTERS[entry.language]}`;
		// A thumb letter is typed on JIS, whose board has the three thumb keys.
		const thumbs = ['NonConvert', 'Convert', 'KanaMode'].some((code) => code in entry.keys);
		const result = E.analyse(
			byId.get(entry.id),
			E.ngramsFromText(letters),
			thumbs ? { keyboard: 'jis' } : {}
		);
		const missing = letters
			.split('')
			.filter((letter) => letter in result.coverage.unsupportedChars)
			.sort()
			.join('');
		check(
			missing === (KNOWN_GAPS[entry.id] || ''),
			`block letters: ${entry.id} (${entry.source}) leaves « ${missing} » to no key, expected « ${KNOWN_GAPS[entry.id] || ''} »`
		);
	}
	const morgenstern = byId.get('morgenstern');
	check(
		['Quote', 'BracketLeft', 'BracketRight'].map((code) => morgenstern.rows[code][0]).join(' ') ===
			"b . '",
		"block letters: Morgenstern lacks its b, . and ' right of w and p"
	);
}

// =========================================
// ======= 13/ Similarity of layouts =======
// =========================================

// How alike two layouts type a corpus (layoutSimilarity): the optimizer's
// « an existing layout would do the job ».
check(typeof E.layoutSimilarity === 'function', 'similarity: the engine has no layoutSimilarity');
check(typeof E.similarMarkGap === 'function', 'similarity: the engine has no similarMarkGap');
if (typeof E.layoutSimilarity === 'function' && typeof E.similarMarkGap === 'function') {
	const azerty = byId.get('azerty');
	const counts = E.ngramsFromText(
		'Tarte et ratatouille, le rat trotte sur la terre. Elle a vu un kiwi, Waouh, et un xylophone ! '.repeat(
			3
		)
	);
	const uni = new Map(E.prepareNgrams(counts).uni);
	// Every character of the text but the space, each counted by its occurrences.
	const typed = [...uni.keys()].filter((char) => char !== ' ');
	const occurrences = typed.reduce((sum, char) => sum + uni.get(char), 0);
	const shares = (moved) => ({
		weighted: 100 * (1 - moved.reduce((sum, char) => sum + (uni.get(char) || 0), 0) / occurrences),
		unweighted: 100 * (1 - moved.filter((char) => uni.has(char)).length / typed.length)
	});
	const swapped = (layout, a, b) => {
		const rows = Object.assign({}, layout.rows, { [a]: layout.rows[b], [b]: layout.rows[a] });
		return Object.assign({}, layout, { id: `${layout.id}_${a}_${b}`, rows });
	};
	const same = E.layoutSimilarity(azerty, JSON.parse(JSON.stringify(azerty)), counts, {});
	for (const [kind, value] of [
		['weighted.sameKey', same.weighted.sameKey],
		['weighted.sameFingerRow', same.weighted.sameFingerRow],
		['unweighted.sameKey', same.unweighted.sameKey],
		['unweighted.sameFingerRow', same.unweighted.sameFingerRow]
	])
		check(value === 100, `similarity: a layout and its copy are ${value} % alike (${kind})`);
	check(
		same.chars === typed.length && same.occurrences === occurrences,
		`similarity: ${same.chars} characters and ${same.occurrences} occurrences compared, the text has ${typed.length} and ${occurrences} without its spaces`
	);
	// R and T: the left index on the top row, both of them. A swap moves r, R,
	// t and T to another key, never to another finger or row.
	const rt = E.layoutSimilarity(azerty, swapped(azerty, 'KeyR', 'KeyT'), counts, {});
	const rtExpected = shares(['r', 'R', 't', 'T']);
	check(
		near(rt.weighted.sameKey, rtExpected.weighted) &&
			near(rt.unweighted.sameKey, rtExpected.unweighted),
		`similarity: one swap of R and T gives ${rt.weighted.sameKey} / ${rt.unweighted.sameKey} %, expected ${rtExpected.weighted} / ${rtExpected.unweighted}`
	);
	check(
		rt.weighted.sameFingerRow === 100 && rt.unweighted.sameFingerRow === 100,
		`similarity: R and T keep their finger and row, yet ${rt.weighted.sameFingerRow} %`
	);
	// E (middle finger) and R (index): another finger, so both measures fall alike.
	const er = E.layoutSimilarity(azerty, swapped(azerty, 'KeyE', 'KeyR'), counts, {});
	const erExpected = shares(['e', 'E', 'r', 'R']);
	check(
		near(er.weighted.sameFingerRow, erExpected.weighted) &&
			near(er.weighted.sameKey, erExpected.weighted),
		`similarity: E and R on two fingers give ${er.weighted.sameFingerRow} %, expected ${erExpected.weighted}`
	);
	const back = E.layoutSimilarity(swapped(azerty, 'KeyE', 'KeyR'), azerty, counts, {});
	check(JSON.stringify(back) === JSON.stringify(er), 'similarity: the measure is not symmetric');
	// The weighting: moving the frequent « e » with « k » and moving the rare
	// « w » with « x » move as many characters, far from as many occurrences.
	const frequent = E.layoutSimilarity(azerty, swapped(azerty, 'KeyE', 'KeyK'), counts, {});
	const rare = E.layoutSimilarity(azerty, swapped(azerty, 'KeyZ', 'KeyX'), counts, {});
	const frequentExpected = shares(['e', 'E', 'k', 'K']);
	const rareExpected = shares(['w', 'W', 'x', 'X']);
	check(
		near(frequent.weighted.sameKey, frequentExpected.weighted) &&
			near(rare.weighted.sameKey, rareExpected.weighted),
		`similarity: the weighted shares are ${frequent.weighted.sameKey} and ${rare.weighted.sameKey}, expected ${frequentExpected.weighted} and ${rareExpected.weighted}`
	);
	check(
		frequent.unweighted.sameKey === rare.unweighted.sameKey &&
			frequent.weighted.sameKey < rare.weighted.sameKey - 10,
		`similarity: moving « e » weighs ${frequent.weighted.sameKey} %, moving « w » ${rare.weighted.sameKey} %, unweighted ${frequent.unweighted.sameKey} and ${rare.unweighted.sameKey}`
	);
	// Levels and dead keys, as the engine types them: « a » moved from the
	// base to AltGr of its own key moves; « ê » moves with its dead key.
	const toy = (deadCode, aRow) => ({
		id: `toy_${deadCode}`,
		rows: Object.assign(
			{ KeyE: ['e', 'E', null, null], KeyA: aRow, Space: [' ', ' ', null, null] },
			{ [deadCode]: [{ dead: 'circ' }, null, null, null] }
		),
		dead: { circ: { e: 'ê', ' ': '^' } }
	});
	const toyCounts = E.ngramsFromText('ê e a ee aa');
	const toyUni = new Map(E.prepareNgrams(toyCounts).uni);
	const toyTotal = toyUni.get('ê') + toyUni.get('e') + toyUni.get('a');
	const dead = E.layoutSimilarity(
		toy('KeyQ', ['a', 'A', null, null]),
		toy('KeyW', ['a', 'A', null, null]),
		toyCounts,
		{}
	);
	check(
		near(dead.weighted.sameKey, (100 * (toyTotal - toyUni.get('ê'))) / toyTotal) &&
			near(dead.unweighted.sameKey, (100 * 2) / 3),
		`similarity: a moved dead key moves « ê » only: ${dead.weighted.sameKey} / ${dead.unweighted.sameKey} %`
	);
	const level = E.layoutSimilarity(
		toy('KeyQ', ['a', 'A', null, null]),
		toy('KeyQ', [null, 'A', 'a', null]),
		toyCounts,
		{}
	);
	check(
		near(level.weighted.sameFingerRow, (100 * (toyTotal - toyUni.get('a'))) / toyTotal),
		`similarity: « a » moved to AltGr of its own key stays alike: ${level.weighted.sameFingerRow} %`
	);
	let empty = null;
	try {
		E.layoutSimilarity(azerty, azerty, E.ngramsFromText('    '), {});
	} catch (error) {
		empty = error.code;
	}
	check(empty === 'similarity_empty', `similarity: a corpus of spaces gives ${empty}`);
	const gap = E.similarMarkGap();
	check(
		Number.isFinite(gap) && gap >= 0 && gap === sandbox.LAYOUT_ANALYSIS_DATA.model.similar_mark_gap,
		`similarity: the small mark gap is ${gap} %`
	);

	// The weighting the optimizer's change penalty shares: each character's
	// occurrences, the space left out, the numbers the weighted shares use.
	const weights = E.similarityWeights(counts);
	check(
		typeof weights.get === 'function' &&
			!weights.has(' ') &&
			weights.size === typed.length &&
			typed.every((char) => weights.get(char) === uni.get(char)) &&
			[...weights.values()].reduce((sum, n) => sum + n, 0) === same.occurrences,
		`similarity: the weights ${JSON.stringify([...weights])} are not the corpus's own`
	);
	const tinyWeights = E.similarityWeights(E.ngramsFromText('ee e a'));
	check(
		JSON.stringify([...tinyWeights]) ===
			JSON.stringify([
				['e', 3],
				['a', 1]
			]),
		`similarity: « ee e a » weighs ${JSON.stringify([...tinyWeights])}`
	);
	const subs = E.substitutions();
	subs['…'] = 'changed';
	check(
		E.substitutions()['…'] === sandbox.LAYOUT_ANALYSIS_DATA.model.substitutions['…'],
		'similarity: substitutions() hands out the model itself'
	);
	// The change penalty's settings (score_weights.json change_penalty).
	const penalty = E.changePenalty();
	const rawPenalty = sandbox.LAYOUT_ANALYSIS_DATA.change_penalty;
	check(
		penalty.maxWeight === rawPenalty.max_weight &&
			penalty.defaultPreset === rawPenalty.default_preset &&
			penalty.defaultLimit === rawPenalty.default_limit &&
			Number.isInteger(penalty.defaultLimit) &&
			JSON.stringify(penalty.presets) === JSON.stringify(rawPenalty.presets) &&
			penalty.presets.free === 0 &&
			penalty.presets.few > penalty.presets.balanced &&
			penalty.presets.balanced > 0 &&
			Object.values(penalty.presets).every((w) => w >= 0 && w <= penalty.maxWeight),
		`similarity: the change penalty reads ${JSON.stringify(penalty)}`
	);
}

// ===============================================
// ======= 14/ Collections of the library ========
// ===============================================

{
	// (layout-collections-2026-11-19) The library only grows: a regenerated
	// collection that lost layouts must fail here, not read as a pass.
	check(
		library.length >= LIBRARY_COUNT,
		`collections: the library holds ${library.length} layouts, fewer than its ${LIBRARY_COUNT}`
	);
	const libraryFile = JSON.parse(
		fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json'), 'utf8')
	);
	const credits = JSON.parse(
		fs.readFileSync(repoPaths.abs('analyzer', 'catalog', 'common', 'layout_credits.json'), 'utf8')
	).credits;
	// Every entry names its collection and file; an entry of a collection
	// imported from its author's own files is credited to its author, with the
	// page, the date it was read and what it says.
	for (const entry of libraryFile.layouts) {
		const source = libraryFile.sources[entry.source];
		check(
			source !== undefined && typeof entry.source_path === 'string' && entry.source_path !== '',
			`collections: ${entry.id} names no known source and file`
		);
		check(
			source === undefined || Boolean(source.commit || source.version || source.date),
			`collections: the source ${entry.source} of ${entry.id} has no commit, version or date`
		);
		if (!CREDITED_SOURCES.includes(entry.source)) continue;
		const credit = credits[entry.id];
		check(
			credit !== undefined &&
				credit.authors.length > 0 &&
				typeof credit.url === 'string' &&
				(credit.basis === 'knowledge' || typeof credit.checked === 'string'),
			`collections: ${entry.id} (${entry.source}) has no credit with an author and a page, checked unless « knowledge »`
		);
	}
	// (neo2-credit-2026-11-24) KLA's « author » of Neo 2, Julian Asamer, is in
	// no Neo page: neo-layout.org's history names Hanno Behrens (Neo 1),
	// Benjamin Kellermann and the community (Neo 2).
	check(
		credits.neo2_new.basis === 'source' &&
			credits.neo2_new.authors.includes('Hanno Behrens') &&
			!credits.neo2_new.authors.includes('Julian Asamer'),
		`collections: Neo 2 is credited to ${credits.neo2_new.authors.join(', ')} (${credits.neo2_new.basis})`
	);
	// (klausler-credit-2026-12-09) KLA's « author » of Klausler, Kaimakides,
	// is not on Peter Klausler's « Evolved » page, whose best layout it is.
	check(
		credits.klausler.basis === 'source' &&
			credits.klausler.authors.join() === 'Peter Klausler' &&
			typeof credits.klausler.checked === 'string',
		`collections: Klausler is credited to ${credits.klausler.authors.join(', ')} (${credits.klausler.basis})`
	);
	// Key cells as each collection's official file states them.
	const cell = (id, code, level) => {
		const layout = byId.get(id);
		const row = layout && layout.rows[code];
		const value = row ? row[level] : undefined;
		return value && typeof value === 'object' ? `dead:${value.dead}` : value;
	};
	const official = [
		// moutis/HandsDown JSON/: Alt « wchfv/yujq rsntgkieoa xmldbzp',. ».
		['hands_down_alt', 'KeyQ', 0, 'w'],
		['hands_down_alt', 'KeyY', 0, '/'],
		['hands_down_alt', 'KeyH', 0, 'k'],
		['hands_down_alt', 'Semicolon', 0, 'a'],
		['hands_down_alt', 'KeyN', 0, 'z'],
		// Extreme « xchgzkyoj/ rsntpwueia 'mldbvfq,. ».
		['hands_down_extreme', 'KeyQ', 0, 'x'],
		['hands_down_extreme', 'KeyZ', 0, "'"],
		['hands_down_extreme', 'KeyM', 0, 'f'],
		// XKCD « qmhgzyfob' srntpwueia » on its ErgoDox number row 7 5 3 1 9.
		['hands_down_xkcd', 'KeyA', 0, 's'],
		['hands_down_xkcd', 'KeyS', 0, 'r'],
		['hands_down_xkcd', 'Digit1', 0, '7'],
		// The sym (angle) files: Polyglot « wgmfq'uokx rsntbyieah cldvzjp,./ ».
		['hands_down_polyglot_sym', 'KeyP', 0, 'x'],
		['hands_down_polyglot_sym', 'KeyZ', 0, 'c'],
		['hands_down_ref_sym', 'KeyQ', 0, 'q'],
		['hands_down_alt_sym', 'KeyH', 0, 'y'],
		// Reiser's other layouts: Notarise « qwfdpyulk' asetghnoir », Heads Up
		// « qwdgmyukl' rsetfhnioa », Hands On « wgldjykuq' rsntpfieoa ».
		['notarise', 'KeyD', 0, 'e'],
		['notarise', 'Semicolon', 0, 'r'],
		['heads_up', 'KeyL', 0, 'o'],
		['hands_on', 'KeyT', 0, 'j'],
		['hands_on_sym', 'KeyB', 0, 'j'],
		// KLAnext's layouts/ files (2026-11-19): Fargas (ISO), Navarre's 1907
		// French layout, SteveP's ISO Colemak-DH on the angle mod, Alphametric.
		['fargas', 'KeyQ', 0, '$'],
		['fargas', 'KeyW', 0, 'l'],
		['fargas', 'IntlBackslash', 0, 'q'],
		['fargas', 'KeyB', 0, '['],
		['zhjayscpg_1907_fr', 'KeyQ', 0, 'à'],
		['zhjayscpg_1907_fr', 'KeyA', 0, '-'],
		['zhjayscpg_1907_fr', 'IntlBackslash', 0, '<'],
		['zhjayscpg_1907_fr', 'KeyB', 0, 'o'],
		['colemak_mod_dh', 'IntlBackslash', 0, 'z'],
		['colemak_mod_dh', 'KeyB', 0, '\\'],
		['alphametric', 'KeyQ', 0, '/'],
		['alphametric', 'KeyA', 0, 'a'],
		['alphametric', 'KeyZ', 0, "'"],
		// xkeyboard-config symbols/fr (f4d3ed8b): the AFNOR AZERTY (NF Z71-300)
		// « @ # ◌̆ ◌̑ », « à 1 § À », « - – − ‑ », « / \ ÷ √ »; Dvorak-fr's
		// « : ? æ Æ » and « à ç » left of Z; the ISO Ergo-L with z left of x.
		['azerty_afnor', 'Backquote', 0, '@'],
		['azerty_afnor', 'Backquote', 2, 'dead:breve'],
		['azerty_afnor', 'Digit1', 0, 'à'],
		['azerty_afnor', 'BracketLeft', 0, '-'],
		['azerty_afnor', 'Quote', 3, '√'],
		['azerty_afnor', 'Equal', 0, 'dead:circumflex'],
		['dvorak_fr', 'KeyQ', 0, ':'],
		['dvorak_fr', 'KeyA', 0, 'o'],
		['dvorak_fr', 'IntlBackslash', 1, 'ç'],
		['dvorak_fr', 'BracketLeft', 0, 'z'],
		['ergol_iso', 'IntlBackslash', 0, 'z'],
		['ergol_iso', 'KeyZ', 0, 'x'],
		['ergol_iso', 'KeyO', 0, 'dead:1dk'],
		['azerty_latin9', 'Backquote', 0, 'œ'],
		['azerty_mac', 'Backquote', 0, '@'],
		// Nuclear-Squid/ergol keymaps/ (03c6c7c8b3), Kalamine JSON: Bépolar's
		// 1DK right of B, Erglace's left of O, Ergaie's right of I, Kazerty's
		// on the key right of M, and Béopy's « b é p o ».
		['bepolar', 'KeyQ', 0, 'b'],
		['bepolar', 'KeyN', 0, 'dead:odk'],
		['erglace', 'KeyQ', 0, 'y'],
		['erglace', 'KeyW', 0, 'dead:odk'],
		['ergaie', 'KeyO', 0, 'dead:odk'],
		['ergaie', 'KeyN', 0, 'z'],
		['kazerty', 'Quote', 0, 'dead:odk'],
		['beopy', 'KeyW', 0, 'é'],
		// (ergol-family-2026-11-25) The versions the authors' repositories and
		// the Ergo-L history keep: Erglace (JF) 0.6.19's « y p » in the home
		// row (0.6.17: « , p »), 0.6.14's z right of f, 0.6.13's x first,
		// Lysquid's 0.1.0 « b » right of k; Ergaie (miroir) « j ** o f k »;
		// Ergo-L 0.7 LTS « q c o p w j », 0.5 « q g o w k b », 0.4 « q m u l
		// w b », 0.2 « q o u d w b », 0.1 « q o u p w j »; Optergol « k y o p
		// w », Ergopti 2.1.2 (1DK) « z y o w b », HyperTexte 1DFH « z y o w ».
		['erglace_jf', 'KeyG', 0, 'y'],
		['erglace_jf', 'KeyH', 0, 'p'],
		['erglace_jf_0_6_17', 'KeyG', 0, ','],
		['erglace_jf_0_6_14', 'KeyT', 0, 'z'],
		['erglace_jf_0_6_13', 'KeyQ', 0, 'x'],
		['erglace_0_1', 'KeyY', 0, 'b'],
		// cyxae's Erglace-ng 0.9.0 « q c l d w » and its Hummingbird 0.10.0
		// « w c l d b » on the top row (2026-12-09).
		['erglace_ng', 'KeyQ', 0, 'q'],
		['erglace_ng', 'KeyT', 0, 'w'],
		['erglace_ng_hummingbird', 'KeyQ', 0, 'w'],
		['erglace_ng_hummingbird', 'KeyT', 0, 'b'],
		['ergaie_miroir', 'KeyW', 0, 'dead:odk'],
		['ergaie_miroir', 'KeyR', 0, 'f'],
		['ergol_0_7', 'KeyW', 0, 'c'],
		['ergol_0_7', 'KeyY', 0, 'j'],
		['ergol_0_5', 'KeyW', 0, 'g'],
		['ergol_0_4', 'KeyW', 0, 'm'],
		['ergol_0_2', 'KeyR', 0, 'd'],
		['ergol_0_1', 'KeyR', 0, 'p'],
		['optergol', 'KeyQ', 0, 'k'],
		['ergopti_2_1_2_1dk', 'KeyQ', 0, 'z'],
		['hypertexte_1dfh', 'KeyR', 0, 'w'],
		// This repository's old/kalamine builds: Ergopti 2.0.0 « è y o w b f c
		// h g x », 1.1.3 « … f d l p ' z », 2.0.0 (1DK) « z y o w b f c h »;
		// x-keyboard's Belgian AZERTY (« & 1 | » left of é) and Swiss French
		// QWERTZ (« è ü [ » right of p).
		['ergopti_2_0_0', 'KeyU', 0, 'c'],
		['ergopti_1_1_3', 'KeyU', 0, 'd'],
		['ergopti_2_0_0_1dk', 'KeyU', 0, 'c'],
		['ergopti_2_0_0_1dk', 'KeyQ', 0, 'z'],
		['azerty_be', 'Digit1', 2, '|'],
		['azerty_be', 'BracketLeft', 0, 'dead:circumflex'],
		['qwertz_ch_fr', 'BracketLeft', 0, 'è'],
		['qwertz_ch_fr', 'KeyY', 0, 'z'],
		// x-keyboard's other national layouts (2026-12-09): Swiss German « ü è »
		// right of p, Italian « ò ç @ » right of l and « ù » (xkeyboard-config's:
		// x-keyboard's file types « û » there), Norwegian « ø » and Swedish
		// « ö » right of l, Portuguese « ç », and the Brazilian ABNT2's « / » on
		// Ro, the ABNT board's own key.
		['qwertz_ch', 'BracketLeft', 0, 'ü'],
		['qwertz_ch', 'BracketLeft', 1, 'è'],
		['qwerty_it', 'Semicolon', 2, '@'],
		['qwerty_it', 'Backslash', 0, 'ù'],
		['qwerty_no', 'Semicolon', 0, 'ø'],
		['qwerty_se', 'Semicolon', 0, 'ö'],
		['qwerty_pt', 'Semicolon', 0, 'ç'],
		['qwerty_br', 'IntlRo', 0, '/'],
		// Colemak French Touch 0.4 (its author's): AltGr dead caron on A.
		['colemak_french_touch', 'KeyA', 3, 'dead:caron'],
		// cyanophage.github.io (b02780b39d), its 3 × 11 strings: Gallium
		// « bldcvzyou,- nrtsgphaei/ », Neu « wfmpv/.q;'z rsntb,aeihj », Pine v4.
		['gallium', 'KeyQ', 0, 'b'],
		['gallium', 'Quote', 0, '/'],
		['handsdown_neu', 'BracketLeft', 0, 'z'],
		['handsdown_neu', 'Quote', 0, 'j'],
		['pine_v4', 'KeyP', 0, 'y'],
		['beakl19bis', 'KeyA', 0, 'h'],
		// xkeyboard-config symbols/us, de, es (f4d3ed8b): the classic Dvorak's
		// « [ 7 5 3 1 » number row, Colemak-DH Wide ISO's z left of x and \ on
		// B, Carpalx's « qgmlwb », the ʻokina, ä right of ö, ß in Bone's home row.
		['dvorak_classic', 'Digit1', 0, '['],
		['dvorak_classic', 'Digit2', 0, '7'],
		['colemak_dh_wide_iso', 'IntlBackslash', 0, 'z'],
		['colemak_dh_wide_iso', 'KeyB', 0, '\\'],
		['carpalx_full', 'KeyW', 0, 'g'],
		['qwerty_hawaiian', 'Quote', 0, 'ʻ'],
		['qwerty_german', 'Quote', 0, 'ä'],
		['bone_eszett_home', 'Quote', 0, 'ß'],
		['bone_eszett_home', 'KeyQ', 0, 'j'],
		// KLAnext's janiso board (2026-11-19), read from its QWERTY on it:
		// uciea-vanilla.za « [ { » left of p, « c C ç » first on the home row,
		// v right of r, q right of j; poqdea.es « w » first on the top row,
		// « ' " ´ » right of i, « / ? ¿ » right of the bottom row.
		['uciea_vanilla', 'BracketLeft', 0, '['],
		['uciea_vanilla', 'KeyQ', 0, 'p'],
		['uciea_vanilla', 'KeyA', 2, 'ç'],
		['uciea_vanilla', 'Minus', 0, 'v'],
		['uciea_vanilla', 'Quote', 0, 'q'],
		['poqdea_es', 'KeyQ', 0, 'w'],
		['poqdea_es', 'Semicolon', 0, 'i'],
		['poqdea_es', 'Minus', 2, '´'],
		['poqdea_es', 'Quote', 2, '¿'],
		// moutis/HandsDown Hands_Down_neu.en.janiso.json: « ` ~ » on the left
		// outer column's number-row key (1), q on 43, z on 29, j on 40;
		// KLAnext's hands-down-neu.en.janiso.json, an earlier Neu, q on 23.
		['hands_down_neu_janiso', 'LeftOuterNumber', 0, '`'],
		['hands_down_neu_janiso', 'LeftOuterNumber', 1, '~'],
		['hands_down_neu_janiso', 'Backquote', 0, 'q'],
		['hands_down_neu_janiso', 'Backslash', 0, 'z'],
		['hands_down_neu_janiso', 'Minus', 0, 'j'],
		['hands_down_neu_janiso_klanext', 'LeftOuterNumber', 0, '`'],
		['hands_down_neu_janiso_klanext', 'KeyI', 0, 'q'],
		// moutis/HandsDown's ortho files on KLAnext's ergolinear board, by
		// position: Alt « wchmv"kujq rsntgyieoa xbldfzp,./ », Alt-x « m v »
		// on the top row's 4th and 5th keys, Polyglot « k j » ending it, Ref
		// « q » first and « z » 5th, Hands On « p » 5th on the home row; Alt-ex
		// « k K q Q » 7th on the top row and its thumb « e E », Alt-nx's « n »
		// and Alt-tx's « t » on the left thumb.
		['hands_down_alt_ortho', 'KeyR', 0, 'm'],
		['hands_down_alt_ortho', 'KeyY', 0, '"'],
		['hands_down_alt_ortho', 'Semicolon', 0, 'a'],
		['hands_down_alt_ortho', 'KeyZ', 2, '7'],
		['hands_down_alt_x_ortho', 'KeyR', 0, 'm'],
		['hands_down_alt_x_ortho', 'KeyT', 0, 'v'],
		['hands_down_polyglot_ortho', 'KeyO', 0, 'k'],
		['hands_down_polyglot_ortho', 'KeyP', 0, 'j'],
		['hands_down_ref_ortho', 'KeyQ', 0, 'q'],
		['hands_down_ref_ortho', 'KeyT', 0, 'z'],
		['hands_on_ortho', 'KeyG', 0, 'p'],
		['hands_down_alt_ex_ortho', 'KeyU', 2, 'q'],
		['hands_down_alt_ex_ortho', 'NonConvert', 1, 'E'],
		['hands_down_alt_ex_ortho', 'Convert', 0, ' '],
		['hands_down_alt_nx_ortho', 'NonConvert', 0, 'n'],
		['hands_down_alt_nx_ortho', 'KeyD', 0, 't'],
		['hands_down_alt_tx_ortho', 'NonConvert', 0, 't'],
		['hands_down_alt_tx_ortho', 'KeyD', 0, 'n']
	];
	for (const [id, code, level, expected] of official)
		check(
			cell(id, code, level) === expected,
			`collections: ${id} ${code} level ${level} is ${cell(id, code, level)}, its official file has ${expected}`
		);
	// Every ErgoDox key (ergodox-keys-2026-11-19): a cell of each file the
	// model's board-only keys brought in, and of each library layout read
	// again from its ErgoDox file, as the file states it at its KLA key index
	// (KLA's ErgoDox QWERTY: 0 left of 1, 14 left of Q, 28 left of A, 39 right
	// of the home row, 40 and 53 the Shift keys, 21 the right inner upper key,
	// 56 to 59 the row below the letters).
	const ergodoxKeys = [
		// ergodox.buteck key 14
		['buteck', 'LeftOuterTop', 0, 'ß'],
		// ergodox.colemakcub key 0
		['colemakcub', 'LeftOuterNumber', 0, '~'],
		// ergodox.gelatin key 28
		['gelatin', 'LeftOuterHome', 0, "'"],
		// ergodox.jeff key 0
		['jeff', 'LeftOuterNumber', 0, '`'],
		// ergodox.kinesis-asr key 56
		['kinesis_asr', 'LeftLowerRing', 0, 'ö'],
		// ergodox.modified-upd key 40
		['modified_upd', 'LeftOuterBottom', 0, 'ö'],
		// ergodox.neo2_inprogress key 46
		['neo2_inprogress', 'LeftInnerBottom', 0, 'z'],
		// ergodox.qgmlwbcub key 0
		['qgmlwbcub', 'LeftOuterNumber', 0, '~'],
		// ergodox.qgmlwycub key 0
		['qgmlwycub', 'LeftOuterNumber', 0, '~'],
		// ergodox.taserfr key 14
		['taserfr', 'LeftOuterTop', 0, '['],
		// ergodox.workman key 0
		['workman_kla', 'LeftOuterNumber', 0, '~'],
		// JSON/HandsDownNeu/Hands_Down_platinum.ergo.json key 57
		['hands_down_platinum', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownNeu/hands-down-promethium.ts.eu.ergodox.json key 39
		['hands_down_promethium', 'RightOuterHome', 0, 'z'],
		// JSON/HandsDownNeu/Hands_Down_dash_ergo.json key 57
		['hands_down_dash', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownArchive/Hands_Down_elan_ergo.json key 57
		['hands_down_elan', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownAlt/Hands_Down_alt-ex_ergo.json key 57
		['hands_down_alt_ex', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownAlt/Hands_Down_alt-nx_ergo.json key 57
		['hands_down_alt_nx', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownAlt/Hands_Down_alt-tx_ergo.json key 57
		['hands_down_alt_tx', 'LeftLowerMiddle', 0, 'z'],
		// JSON/hd-unobtanium.ts.eu.json key 28
		['hands_down_unobtanium', 'LeftOuterHome', 0, 'z'],
		// JSON/HandsDownArchive/Hands_Down_polyglot_ergo.json key 57
		['hands_down_polyglot_archive_ergodox', 'LeftLowerMiddle', 0, 'z'],
		// JSON/HandsDownArchive/Hands_Down_ref_ergo.json key 0
		['hands_down_reference_ergodox', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-neu.ts.eu.ergodox.json key 28
		['hands_down_neu_ergodox', 'LeftOuterHome', 0, 'z'],
		// JSON/MiscLayouts/Hands_On_ergo.json key 0
		['hands_on_ergodox', 'LeftOuterNumber', 0, '`'],
		// JSON/MiscLayouts/neauwr-bits_ergo_ts.json key 0
		['neauwr_bits', 'LeftOuterNumber', 0, '`'],
		// adextre.fr.ergodox.json key 59
		['adextre_fr', 'RightLowerIndex', 0, 'z'],
		// adore.en.ergodox.json key 14
		['adore', 'LeftOuterTop', 0, '\\'],
		// arensito-kinesis.en.ergodox.json key 28
		['arensito_kinesis', 'LeftOuterHome', 0, "'"],
		// ashe.en.ergodox.json key 14
		['ashe', 'LeftOuterTop', 0, '`'],
		// balanced-v.en.ergodox.json key 14
		['balanced_v', 'LeftOuterTop', 0, 'z'],
		// beakl-4-mod-ian-1.en.ergodox.json key 14
		['beakl_4_mod_ian_1', 'LeftOuterTop', 0, '['],
		// beakl-mod-ctgap.en.ergodox.json key 28
		['beakl_mod_ctgap', 'LeftOuterHome', 0, '`'],
		// beakl-opted36.en.ergodox.json key 14
		['beakl_opted36', 'LeftOuterTop', 0, 'q'],
		// beakrak-mod-ian.en.ergodox.json key 40
		['beakrak_mod_ian', 'LeftOuterBottom', 0, 'q'],
		// beakrak.en.ergodox.json key 40
		['beakrak', 'LeftOuterBottom', 0, 'q'],
		// benkeyless.en.ergodox.json key 40
		['benkeyless', 'LeftOuterBottom', 0, '\\'],
		// bepo.fr.ergodox.json key 39
		['bepo_fr', 'RightOuterHome', 0, 'm'],
		// bl13-2.en.ergodox.json key 39
		['bl13_2', 'RightOuterHome', 0, 'k'],
		// bl13.en.ergodox.json key 39
		['bl13', 'RightOuterHome', 0, 'q'],
		// brown.en.ergodox.json key 59
		['brown', 'RightLowerIndex', 0, 'j'],
		// ctgap-2.en.ergodox.json key 28
		['ctgap_2', 'LeftOuterHome', 0, '`'],
		// dnat.en.ergodox.json key 14
		['dnat', 'LeftOuterTop', 0, '\\'],
		// dsend-thumbshift.en.ergodox.json key 14
		['dsend_thumbshift', 'LeftOuterTop', 0, '`'],
		// dvorak-mod-kengo.en.ergodox.json key 28
		['dvorak_mod_kengo', 'LeftOuterHome', 0, 'k'],
		// full-maks.en.ergodox.json key 21
		['full_maks', 'RightInnerTop', 0, 'q'],
		// gg-beakl-15.en.ergodox.json key 28
		['gg_beakl_15', 'LeftOuterHome', 0, ';'],
		// gg-beakl-19.en.ergodox.json key 28
		['gg_beakl_19', 'LeftOuterHome', 0, '-'],
		// hands-down-alt-ts.en.ergodox.json key 0
		['hands_down_alt_ts', 'LeftOuterNumber', 0, '`'],
		// hands-down-bronze-ts.eu.ergodox.json key 28
		['hands_down_bronze_ts', 'LeftOuterHome', 0, 'z'],
		// hands-down-gold-ts.eu.ergodox.json key 28
		['hands_down_gold_ts', 'LeftOuterHome', 0, 'z'],
		// hands-down-rhodium-ts.eu.ergodox.json key 28
		['hands_down_rhodium_ts', 'LeftOuterHome', 0, 'z'],
		// hands-down-silver-ts.eu.ergodox.json key 28
		['hands_down_silver_ts', 'LeftOuterHome', 0, 'z'],
		// hands-down-titanium-ts.eu.ergodox.json key 28
		['hands_down_titanium_ts', 'LeftOuterHome', 0, 'z'],
		// hands-down-vibranium-ts.en.ergodox.json key 57
		['hands_down_vibranium_ts', 'LeftLowerMiddle', 0, 'z'],
		// hands-down-vibranium-vb.ts.eu.ergodox.json key 28
		['hands_down_vibranium_vb_klanext', 'LeftOuterHome', 0, 'z'],
		// hands-down-vibranium-vf.ts.eu.ergodox.json key 28
		['hands_down_vibranium_vf_klanext', 'LeftOuterHome', 0, 'z'],
		// hands-down-vibranium-vp.ts.eu.ergodox.json key 28
		['hands_down_vibranium_vp_klanext', 'LeftOuterHome', 0, 'z'],
		// harmony.en.ergodox.json key 0
		['harmony', 'LeftOuterNumber', 0, '`'],
		// hs-indeks-ex.en.ergodox.json key 39
		['hs_indeks_ex', 'RightOuterHome', 0, 'z'],
		// hs-indeks.en.ergodox.json key 21
		['hs_indeks', 'RightInnerTop', 0, 'j'],
		// iena.en.ergodox.json key 14
		['iena', 'LeftOuterTop', 0, '`'],
		// lsnt.en.ergodox.json key 28
		['lsnt', 'LeftOuterHome', 0, '-'],
		// maks-ex.en.ergodox.json key 59
		['maks_ex', 'RightLowerIndex', 0, 'z'],
		// maks-sx.en.ergodox.json key 59
		['maks_sx', 'RightLowerIndex', 0, 'q'],
		// marsan-english.en.ergodox.json key 39
		['marsan_english', 'RightOuterHome', 0, 'b'],
		// mithril-ts.eu.ergodox.json key 28
		['mithril_ts', 'LeftOuterHome', 0, 'q'],
		// neo2-us.en.ergodox.json key 39
		['neo2_us', 'RightOuterHome', 0, 'y'],
		// optimot.fr.ergodox.json key 0
		['optimot_fr', 'LeftOuterNumber', 0, '#'],
		// smartly-modified-dvorak.en.ergodox.json key 0
		['smartly_modified_dvorak', 'LeftOuterNumber', 0, '='],
		// t-ht01-75-54.en.ergodox.json key 53
		['t_ht01_75_54', 'RightOuterBottom', 0, 'z'],
		// uciea-vanilla.en.ergodox.json key 39
		['uciea_vanilla_klanext', 'RightOuterHome', 0, 'j'],
		// x1.en.ergodox.json key 39
		['x1', 'RightOuterHome', 0, 'v'],
		// x1_atreus-44-keys.en.ergodox.json key 21
		['x1_atreus_44_keys', 'RightInnerTop', 2, '⌦'],
		// x6-mod-sc0ty-nongr.en.ergodox.json key 39
		['x6_mod_sc0ty_nongr', 'RightOuterHome', 0, 'z'],
		// JSON/HandsDownNeu/hands-down-gold-ts.eu.ergodox.json key 0
		['hands_down_gold', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-silver-ts.eu.ergodox.json key 0
		['hands_down_silver', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-bronze-ts.eu.ergodox.json key 0
		['hands_down_bronze', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-titanium-ts.eu.ergodox.json key 0
		['hands_down_titanium', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-rhodium-ts.eu.ergodox.json key 0
		['hands_down_rhodium', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-vibranium-vb.ts.eu.ergodox.json key 0
		['hands_down_vibranium_vb', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-vibranium-vf.ts.eu.ergodox.json key 0
		['hands_down_vibranium_vf', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-vibranium-vp.ts.eu.ergodox.json key 0
		['hands_down_vibranium_vp', 'LeftOuterNumber', 0, '`'],
		// JSON/HandsDownNeu/hands-down-vibranium-vv.ts.eu.ergodox.json key 0
		['hands_down_vibranium_vv', 'LeftOuterNumber', 0, '`'],
		// cole-shift-e.en.ergodox.json key 0
		['cole_shift_e', 'LeftOuterNumber', 0, '1'],
		// enne_p_111_69.en.ergodox.json key 0
		['enne_p_111_69', 'LeftOuterNumber', 0, '⌦'],
		// lydell-anishtro.en.ergodox.json key 0
		['lydell_anishtro', 'LeftOuterNumber', 0, '`'],
		// maltron-us-90-mod-andreas.en.ergodox.json key 0
		['maltron_us_90_mod_andreas', 'LeftOuterNumber', 0, '1'],
		// maltron-us-90.en.ergodox.json key 0
		['maltron_us_90', 'LeftOuterNumber', 0, '1'],
		// proxkb-thumbshift.en.ergodox.json key 28
		['proxkb_thumbshift', 'LeftOuterHome', 0, '`']
	];
	for (const [id, code, level, expected] of ergodoxKeys)
		check(
			cell(id, code, level) === expected,
			`collections: ${id} ${code} level ${level} is ${cell(id, code, level)}, its ErgoDox file has ${expected}`
		);
	for (const id of [
		'hands_down_polyglot_sym',
		'hands_down_ref_sym',
		'hands_on_sym',
		'colemak_mod_dh',
		'ergol_iso'
	])
		check(byId.get(id).fingering === 'angle', `collections: ${id} is not on the angle fingering`);
	// What a collection leaves out says why. The thumb-letter variants are in
	// (thumb keys, 2026-11-19), and so is Promethium, whose ErgoDox file puts
	// z right of the home row and q on the right Shift key, typed when tapped
	// (every ErgoDox key, 2026-11-19).
	const left = new Map(libraryFile.not_imported.map((entry) => [entry.source_path, entry]));
	check(
		!left.has('JSON/HandsDownNeu/hands-down-gold-ts.eu.ergodox.json') &&
			byId.get('hands_down_gold') !== undefined,
		'collections: Hands Down Gold is still left out'
	);
	check(
		!left.has('JSON/HandsDownNeu/hands-down-promethium.ts.eu.ergodox.json') &&
			cell('hands_down_promethium', 'RightOuterHome', 0) === 'z' &&
			cell('hands_down_promethium', 'RightOuterBottom', 0) === 'q',
		'collections: Hands Down Promethium does not type z and q on its ErgoDox keys'
	);
	// An ErgoDox file is left out only for a letter on the right big outer
	// thumb key, which holds the board's AltGr, as a duplicate, or when
	// KLAnext does not serve it; a letter on the left one is typed on Space
	// (ergodox-left-outer-thumb-letter-2026-11-24).
	for (const entry of libraryFile.not_imported) {
		if (!/ergodox|_ergo/.test(entry.source_path) || entry.same_as) continue;
		check(
			/right 2-unit outer thumb key|answers 404/.test(entry.reason) ||
				/^layouts\/ergodox\./.test(entry.source_path),
			`collections: ${entry.source_path} is still left out: ${entry.reason}`
		);
	}
	check(
		libraryFile.not_imported.every(
			(entry) => !/^layouts\/ergodox\./.test(entry.source_path) || entry.same_as
		),
		'collections: a KLA ErgoDox file is still left out but as a duplicate'
	);
	check(
		libraryFile.not_imported.every(
			(entry) => !/only the space bar for the thumbs/.test(entry.reason)
		),
		'collections: a file is still left out for want of thumb keys'
	);
	// The KLAnext boards the reader places (janiso, ergolinear) leave no file
	// out for the board itself (klanext-janiso-ergolinear-2026-11-19).
	check(
		libraryFile.not_imported.every((entry) => !/janiso|ergolinear/.test(entry.reason)),
		'collections: a file is still left out for its janiso or ergolinear board'
	);
	// Nor for a janiso key its QWERTY leaves empty (janiso-left-outer-number-2026-11-24):
	// a janiso file is left out only as a duplicate.
	for (const entry of libraryFile.not_imported)
		check(
			!/janiso/.test(entry.source_path) || entry.same_as,
			`collections: ${entry.source_path} is still left out: ${entry.reason}`
		);
	// Thumb keys as the official files state them. moutis/HandsDown: Gold's
	// key 67 « t » (finger 5) and 69 « T », 74 « ␣ _ » (finger 6); Silver's
	// 67 « n ñ » and 69 « N Ñ »; Alt-ex (matrix) 56 « ␣ » and 59 « e » with
	// « E » on AltGr; Élan (matrix) « , » with « . » on AltGr. KLAnext:
	// maltron-us-90 66 « e E » (finger 5), 75 « ␣ »; rsthd-2 (matrix) 61 « e E ».
	// cyanophage: Maltron « qpycbvmuzl= anisfdthor' ,.jg;/wk-x » and « e » on
	// its thumb key (row 3, column 4: the left thumb; the space on the right),
	// Nordrassil's « t », Hands Down Gold « jfmpvzuoyk- » and « t ».
	for (const [id, code, level, expected] of [
		['hands_down_gold', 'NonConvert', 0, 't'],
		['hands_down_gold', 'NonConvert', 1, 'T'],
		['hands_down_gold', 'Convert', 0, ' '],
		['hands_down_gold', 'Convert', 1, '_'],
		['hands_down_gold', 'KeyQ', 0, 'j'],
		['hands_down_gold', 'KeyA', 0, 'r'],
		['hands_down_silver', 'NonConvert', 2, 'ñ'],
		['hands_down_silver', 'NonConvert', 3, 'Ñ'],
		['hands_down_alt_ex_matrix', 'NonConvert', 0, ' '],
		['hands_down_alt_ex_matrix', 'Convert', 2, 'E'],
		['hands_down_elan_matrix', 'NonConvert', 0, ','],
		['hands_down_elan_matrix', 'NonConvert', 2, '.'],
		['maltron_us_90', 'NonConvert', 1, 'E'],
		['maltron_us_90', 'Convert', 0, ' '],
		['rsthd_2', 'NonConvert', 0, 'e'],
		['maltron', 'NonConvert', 0, 'e'],
		['maltron', 'Convert', 0, ' '],
		['maltron', 'KeyQ', 0, 'q'],
		['maltron', 'BracketLeft', 0, '='],
		['maltron', 'Slash', 0, 'x'],
		['nordrassil', 'NonConvert', 0, 't'],
		['handsdown_gold', 'NonConvert', 0, 't'],
		['handsdown_gold', 'KeyW', 0, 'f'],
		// layouts/hd/cr-config.h, its playground link « layout=xbmgj;.'=/zrsntk,… c ».
		['hands_down_chromium', 'KeyQ', 0, 'x'],
		['hands_down_chromium', 'KeyA', 0, 'r'],
		['hands_down_chromium', 'NonConvert', 0, 'c'],
		['hands_down_chromium', 'Convert', 0, ' ']
	])
		check(
			cell(id, code, level) === expected,
			`collections: ${id} ${code} level ${level} is ${cell(id, code, level)}, its official file has ${expected}`
		);
	// A thumb-letter layout types its space on its own thumb, never the shared
	// bar; the ErgoDox's left big outer key, Space, may hold a letter.
	for (const layout of library)
		if (E.thumbKeys().some((code) => layout.rows[code]))
			check(
				!(layout.rows.Space || []).includes(' '),
				`collections: ${layout.id} has thumb keys and types its space on the space bar`
			);
	// KLAnext's Einbinder Orthogonal: « u » on the left big outer key (66), its
	// space on the inner one (67); Yp Hina Fu: « e » on 66, « o » on 67, the
	// space on the right big outer key (75). The ErgoDox's left thumb types on
	// both 2-unit keys together (maintainer, 2026-11-24: 66 is where Alt, or Cmd
	// on macOS, sits), so both are complete there: they lacked the letter of 66
	// while the left thumb typed on one key.
	for (const [id, code, level, expected] of [
		['einbinder_orthogonal', 'Space', 0, 'u'],
		['einbinder_orthogonal', 'NonConvert', 0, ' '],
		['einbinder_orthogonal', 'Convert', 0, 'n'],
		['yp_hina_fu', 'Space', 0, 'e'],
		['yp_hina_fu', 'NonConvert', 0, 'o'],
		['yp_hina_fu', 'Convert', 0, ' ']
	])
		check(
			cell(id, code, level) === expected,
			`collections: ${id} ${code} level ${level} is ${cell(id, code, level)}, its KLAnext file has ${expected}`
		);
	for (const id of ['einbinder_orthogonal', 'yp_hina_fu']) {
		const result = E.analyse(byId.get(id), prepared, { keyboard: 'ergodox' });
		check(
			!result.incomplete && result.coverage.missingRequired.length === 0,
			`collections: ${id} on the ErgoDox lacks ${result.coverage.missingRequired.join('')}`
		);
		// The letter of 66 is typed by the left thumb and counted in its pairs.
		const letter = cell(id, 'Space', 0);
		check(
			result.keys.Space &&
				result.keys.Space.presses > 0 &&
				E.spareThumbKeys(byId.get(id), 'ergodox').length === 0,
			`collections: ${id} does not type « ${letter} » on the ErgoDox's outer 2-unit key`
		);
	}
	check(
		(left.get('JSON/HandsDownArchive/Hands_Down_ref_ansi.json') || {}).same_as === 'hands_down',
		'collections: Hands Down Reference is not the library’s hands_down'
	);
	// bépo's xkeyboard-config variants (1.0rc2, its Latin-9 subset, AFNOR) share the
	// registry bépo's letters and digits: held once.
	for (const variant of ['bepo', 'bepo_latin9', 'bepo_afnor'])
		check(
			(left.get(`symbols/fr, ${variant}`) || {}).same_as === 'bepo',
			`collections: fr(${variant}) is not held as the registry bépo`
		);
	// (kalamine-chain-2026-11-25) The 1DK typed twice enters the diaeresis
	// (Bépolar, Erglace: « ** ** e » → ë), and Erglace's 1DK then g enters
	// its Greek table: the import kept only the cells' own tables before.
	for (const [id, typed, state] of [
		['bepolar', 'dead:odk', 'diaeresis'],
		['erglace', 'dead:odk', 'diaeresis'],
		['erglace', 'g', 'greek'],
		['beopy_1dfh', 'b', 'greek']
	]) {
		const layout = byId.get(id) || { dead: {} };
		check(
			((layout.dead.odk || {})[typed] || {}).dead === state &&
				Object.keys(layout.dead[state] || {}).length > 0,
			`collections: ${id} 1DK + ${typed} does not enter ${state} with its rules`
		);
	}
	check(
		((byId.get('erglace') || { dead: {} }).dead.diaeresis || {}).e === 'ë',
		'collections: Erglace types no ë through its 1DK twice'
	);
	// Their 1DK tables, as the files' « deadkeys » state them.
	for (const [id, typed, expected] of [
		['bepolar', '1', '&'],
		['erglace', '2', '°'],
		['kazerty', 'z', 'é'],
		['kazerty', 'a', 'à']
	])
		check(
			((byId.get(id) || { dead: {} }).dead.odk || {})[typed] === expected,
			`collections: ${id} 1DK + ${typed} is not ${expected}, as its keymap states`
		);
	// The French layouts type French with their dead keys. The ë and ï of the
	// ISO Ergo-L are its 1DK typed twice, which its XKB file types through
	// ISO_Level5 (a chain the XKB import does not read); the Kalamine layouts
	// type theirs so since 2026-11-25 (their 1DK twice enters the diaeresis).
	const french = 'Ça ? Où « Noël » : être, naïf, cœur.';
	for (const [id, text] of [
		['azerty_afnor', french],
		['azerty_latin9', french],
		['dvorak_fr', french],
		['ergol_iso', 'Ça ? Où « Noel » : être, cœur.'],
		// x-keyboard's national layouts have no Ç or œ on their four levels.
		['azerty_be', 'ça ? Où « Noël » : être, naïf, coeur.'],
		['qwertz_ch_fr', 'ça ? Où « Noël » : être, naïf, coeur.'],
		// Béopy's file states no diaeresis (its only dead key is the comma below).
		['beopy', 'Ça ? Où « Noel » : être, cœur.'],
		...KALAMINE_FRENCH.filter((kalamine) => kalamine !== 'beopy').map((kalamine) => [
			kalamine,
			french
		])
	]) {
		const result = E.analyse(byId.get(id), E.ngramsFromText(text), {});
		check(
			Object.keys(result.coverage.unsupportedChars).join('') === '',
			`collections: ${id} cannot type ${Object.keys(result.coverage.unsupportedChars).join('')}`
		);
	}
	// x-keyboard's other national layouts type their language, dead keys
	// included; the Brazilian ABNT2 types « / » on the ABNT board's Ro only.
	for (const [id, text, keyboard] of [
		['qwertz_ch', 'Grüezi: Müller, Bär, Öl, Ärger, café.', 'iso'],
		['qwerty_it', 'Città, perché è così: però più.', 'iso'],
		['qwerty_no', 'Blåbær, øl og Ærø.', 'iso'],
		['qwerty_se', 'Smörgåsbord, älg och Öland.', 'iso'],
		['qwerty_pt', 'Ação, não é? Coração: pão, avó.', 'iso'],
		['qwerty_br', 'Ação, não é? Coração: pão, avó / sim.', 'abnt']
	]) {
		const result = E.analyse(byId.get(id), E.ngramsFromText(text), { keyboard });
		check(
			byId.get(id) !== undefined && Object.keys(result.coverage.unsupportedChars).join('') === '',
			`collections: ${id} cannot type ${Object.keys(result.coverage.unsupportedChars).join('')} on ${keyboard}`
		);
	}
	// cyanophage's Hands Down Vibranium types its R with its left thumb.
	check(
		((byId.get('hd_vibranium') || { rows: {} }).rows.NonConvert || [])[0] === 'r',
		'collections: cyanophage’s Hands Down Vibranium has no thumb R'
	);
	// KLAnext's copy of a library layout is left out, naming the one held.
	check(
		(left.get('layouts/colemak.en.ansi.json') || {}).same_as === 'colemak',
		'collections: KLAnext’s Colemak is not the library’s colemak'
	);
	// A collection's credit names the author its file states (KLAnext's « author »).
	check(
		(credits.fargas || {}).authors[0] === 'Peter Fargas, captured by Ian Douglas',
		'collections: Fargas is not credited as its KLAnext file states'
	);
}

// ==============================
// ======= 15/ Typed via =======
// ==============================

// (typed-via-legend) Ergopti types « î » through its circumflex dead key and
// « _ » through AltGr+Space on Don Quichotte.
{
	const ergopti = byId.get('ergopti');
	const rows = E.typingRows(E.analyse(ergopti, goldenCorpora.fr_don_quichotte, {}), ergopti);
	const keys = rows.flatMap((row) => row.ways.map((way) => way.keys));
	check(keys.length > 0, 'typed via: Ergopti shows no way on Don Quichotte');
	check(
		keys.every((text) => !/\[|\]/.test(text)),
		`typed via: a dead state id is shown: ${keys.filter((text) => /\[/.test(text)).join(' · ')}`
	);
	const ways = (char) => (rows.find((row) => row.char === char) || { ways: [] }).ways;
	check(
		ways('î').some((way) => way.kind === 'dead' && way.keys === '^ i'),
		`typed via: î is not « ^ i »: ${JSON.stringify(ways('î'))}`
	);
	check(
		ways('_').some((way) => way.keys === 'AltGr+␣'),
		`typed via: _ is not « AltGr+␣ »: ${JSON.stringify(ways('_'))}`
	);
	const bare = {};
	vm.createContext(bare);
	for (const file of [DATA_PATH, ENGINE_PATH])
		vm.runInContext(fs.readFileSync(file, 'utf8'), bare, { filename: file });
	const engine = vm.runInContext('LAYOUT_ANALYSIS', bare);
	let refused = false;
	try {
		engine.typingRows(E.analyse(ergopti, goldenCorpora.fr_don_quichotte, {}), ergopti);
	} catch (error) {
		refused = /key legend/.test(error.message);
	}
	check(refused, 'typed via: rows without the key legend did not refuse');
}

// ===================================================
// ======= 16/ Ideas from the other analysers =======
// ===================================================

// (analyser-ideas) The metrics, floors and reference added after the analyser
// study (packages/analysis/analyzer/docs/layout-analysers/report.md, section 10): each weighed by
// hand on QWERTY ISO, where E to D is 0.25 u across and 1 u down (19.6363 mm).
{
	const qwerty = byId.get('qwerty');
	const ed = E.analyse(qwerty, E.ngramsFromText('ed'), { keyboard: 'iso' });
	const edMm = 100 * Math.hypot(0.25, 1) * 19.05;
	// The maintainer weighed sfb_distance 0.26 beside sfb 5 (2026-11-19) and
	// pinky_ring 0.14 (2026-11-24: Oxeylyzer's ratio to its SFB weight).
	for (const [id, weight] of [
		['sfb', 5],
		['sfb_distance', 0.26],
		['pinky_ring', 0.14]
	])
		check(
			E.defaultWeights()[id] === weight,
			`ideas: ${id} has the default weight ${E.defaultWeights()[id]}, not ${weight}`
		);
	const weighed = E.analyse(qwerty, E.ngramsFromText('ed'), {
		keyboard: 'iso',
		weights: { sfb_distance: 1 }
	});
	check(
		near(weighed.score.contributions.sfb_distance, -edMm) &&
			near(weighed.score.total, ed.score.total - edMm * (1 - 0.26)),
		`ideas: a weight of 1 on sfb_distance takes ${-weighed.score.contributions.sfb_distance} points`
	);
	// Floors: « ed » is 100 % SFB at 5 points a point; a floor of 30 leaves 70 points of it.
	check(
		E.defaultFloors().sfb === 0 && near(ed.score.contributions.sfb, -500),
		'ideas: no default floor'
	);
	const floored = E.score(ed, undefined, { sfb: 30 });
	check(
		near(floored.contributions.sfb, -350) && near(floored.total, ed.score.total + 150),
		`ideas: a floor of 30 on sfb leaves ${floored.contributions.sfb} points`
	);
	check(
		E.score(ed, undefined, { sfb: 150 }).contributions.sfb === 0,
		'ideas: under its floor, free'
	);
	const analysedFloor = E.analyse(qwerty, E.ngramsFromText('ed'), {
		keyboard: 'iso',
		floors: { sfb: 30 }
	});
	check(near(analysedFloor.score.total, floored.total), 'ideas: analyse() reads the floors');
	const refloored = E.rescore([E.analyse(qwerty, E.ngramsFromText('ed'), {})], undefined, {
		sfb: 30
	})[0];
	check(near(refloored.score.contributions.sfb, -350), 'ideas: rescore() reads the floors');
	const keySum = (costs) => Object.values(costs).reduce((sum, v) => sum + v, 0);
	check(
		near(keySum(E.keyScoreCost(ed)) - keySum(E.keyScoreCost(ed, undefined, { sfb: 30 })), 150),
		'ideas: the keys share only the part above the floor'
	);
	check(
		near(
			E.scoreSession(qwerty, E.ngramsFromText('ed'), { keyboard: 'iso', floors: { sfb: 30 } })
				.total,
			floored.total
		),
		'ideas: scoreSession() reads the floors'
	);
	for (const [floors, why] of [
		[{ roll_in: 1 }, 'a higher-is-better metric'],
		[{ repeat: 1 }, 'a metric not scored'],
		[{ sfb: -1 }, 'a negative floor'],
		[{ sfb: Infinity }, 'an infinite floor']
	]) {
		let refused = false;
		try {
			E.score(ed, undefined, floors);
		} catch {
			refused = true;
		}
		check(refused, `ideas: a floor on ${why} is refused`);
	}
	// The optimizer's session counts the weighted travel as analyse() does.
	const swann = E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8').slice(0, 20000));
	const heavy = { weights: { sfb_distance: 0.4, pinky_ring: 3 }, floors: { sfs: 1 } };
	for (const id of ['azerty', 'ergopti']) {
		const full = E.analyse(byId.get(id), swann, heavy);
		const session = E.scoreSession(byId.get(id), swann, heavy).total;
		check(
			Math.abs(full.score.total - session) <= 1e-9 * Math.abs(full.score.total),
			`ideas: ${id} session ${session}, analyse ${full.score.total}`
		);
		check(
			full.metrics.sfb_distance > 0 && full.metrics.pinky_ring > 0,
			`ideas: ${id} measures both`
		);
		// A word made of one SFB carries its travel in its effort.
		const words = E.wordEfforts(byId.get(id), { ed: 1 }, heavy).words;
		check(
			words[0].parts.sfb_distance >= 0 && 'pinky_ring' in words[0].parts,
			`ideas: ${id} word effort parts ${Object.keys(words[0].parts).join(' ')}`
		);
	}
	// The pair matrix: an SFB pair's points carry its travel times the weight.
	const pair = E.bigramMatrix(qwerty, E.ngramsFromText('ed'), {
		keyboard: 'iso',
		weights: { sfb_distance: 1 }
	}).pairs[0];
	check(
		near(pair.points, -500 - edMm) && !pair.events.includes('sfb_cost'),
		`ideas: the « ed » pair is worth ${pair.points} points (${pair.events.join(' ')})`
	);
	// The heatmap blames a pinky–ring pair on both its keys.
	const aw = E.analyse(qwerty, E.ngramsFromText('aw'), { keyboard: 'iso' });
	check(
		aw.keys.KeyA.cost.pinky_ring === 50 && aw.keys.KeyW.cost.pinky_ring === 50,
		'ideas: both keys of « aw » carry its pinky–ring pair'
	);
	// The reference of the relative view and the marks: QWERTY on every corpus,
	// a French one included (maintainer, 2026-11-23).
	check(
		E.referenceLayout() === 'qwerty' && E.referenceLayout('fr') === 'qwerty',
		'ideas: the reference layout'
	);

	// The typing choice and its cost read the new weights when they are the
	// defaults: an engine whose score_weights give pinky_ring 5 (and one more
	// point to sfb_distance) types « b »
	// after « a » (left pinky, KeyA) on the right index (KeyU) instead of the
	// ring on the same row (KeyS, no row jump), whose pair now costs 5 − 1
	// (inward roll) points a point.
	const weighted = {};
	vm.createContext(weighted);
	for (const file of [LEGEND_PATH, DATA_PATH])
		vm.runInContext(fs.readFileSync(file, 'utf8'), weighted, { filename: file });
	vm.runInContext(
		'LAYOUT_ANALYSIS_DATA.weights.pinky_ring = 5; LAYOUT_ANALYSIS_DATA.weights.sfb_distance += 1;',
		weighted
	);
	vm.runInContext(fs.readFileSync(ENGINE_PATH, 'utf8'), weighted, { filename: ENGINE_PATH });
	const W = vm.runInContext('LAYOUT_ANALYSIS', weighted);
	const choice = toy('toy_pinky_ring', { KeyA: 'a', KeyS: 'b', KeyU: 'b' });
	const before = E.measure(choice, E.ngramsFromText('ab'), { keyboard: 'iso' });
	const after = W.measure(choice, E.ngramsFromText('ab'), { keyboard: 'iso' });
	check(
		firstStep(before, 'b') === 'KeyS' && firstStep(after, 'b') === 'KeyU',
		`ideas: « ab » types b on ${firstStep(before, 'b')}, then ${firstStep(after, 'b')} with pinky_ring 5`
	);
	// typing.cost: the travel of « ed » (1963.63 mm per 100 bigrams, over 2
	// characters per bigram) and the pinky–ring pair of « aw » ((5 − the
	// default weight) × 100).
	const edW = W.measure(qwerty, E.ngramsFromText('ed'), { keyboard: 'iso' });
	check(
		near(edW.typing.cost - ed.typing.cost, edMm),
		`ideas: sfb_distance adds ${edW.typing.cost - ed.typing.cost} to « ed »'s typing cost`
	);
	const awW = W.measure(qwerty, E.ngramsFromText('aw'), { keyboard: 'iso' });
	check(
		near(awW.typing.cost - aw.typing.cost, (5 - E.defaultWeights().pinky_ring) * 100),
		`ideas: pinky_ring adds ${awW.typing.cost - aw.typing.cost} to « aw »'s typing cost`
	);
}

// ==================================
// ======= 16b/ Graded costs =======
// ==================================

// (graded-costs-2026-11-21) Each grade of score_weights.json « grades »
// weighed by hand on QWERTY ISO (rows 1, digits, to 4, bottom), the other
// grades flat (E.flatGrades: every factor 1, the alternation rewarded).
{
	const qwerty = byId.get('qwerty');
	const w = E.defaultWeights();
	const flat = E.flatGrades();
	// A toy text where QWERTY may cost nothing has no mark: its contributions
	// are scored beside the reference basis of the stream text, which they do
	// not depend on.
	const graded = (text, grades, weights) => {
		const measured = E.measure(qwerty, E.ngramsFromText(text), {
			keyboard: 'iso',
			grades,
			weights
		});
		measured.referenceBasis = result.referenceBasis;
		measured.score = E.score(measured, weights, undefined, grades);
		return measured;
	};
	const withGrades = (metric, values) =>
		Object.assign({}, flat, { [metric]: Object.assign({}, flat[metric], values) });
	// SFB by rows: F→G one finger on one row (index), E→D one row, E→C two rows (middle).
	for (const [text, grade] of [
		['fg', 'same_row'],
		['ed', 'one_row'],
		['ec', 'two_rows']
	]) {
		const r = graded(text, withGrades('sfb', { [grade]: 3 }));
		check(
			r.parts.sfb[grade] === 100 && r.metrics.sfb === 100,
			`grades: « ${text} » is a ${grade} SFB ${JSON.stringify(r.parts.sfb)}`
		);
		check(
			near(r.score.contributions.sfb, -3 * w.sfb * 100),
			`grades: « ${text} » weighs its SFB ${r.score.contributions.sfb} at 3 × the weight`
		);
		const other = E.GRADES.sfb.find((id) => id !== grade);
		check(
			near(graded(text, withGrades('sfb', { [other]: 7 })).score.contributions.sfb, -w.sfb * 100),
			`grades: « ${text} » ignores the ${other} grade`
		);
	}
	// Row jumps (the maintainer's « skipgram »): two fingers of one hand on
	// different rows, by fingers × rows. E→X middle and ring two rows apart,
	// W→D ring and middle one row, 4→S index and ring two rows, Q→D pinky and
	// middle one row, 4→A index and pinky two rows, R→A index and pinky one row.
	for (const [text, fingers, rows] of [
		['ex', 'adjacent', 'two_rows'],
		['wd', 'adjacent', 'one_row'],
		['4s', 'one_apart', 'two_rows'],
		['qd', 'one_apart', 'one_row'],
		['4a', 'index_pinky', 'two_rows'],
		['ra', 'index_pinky', 'one_row']
	]) {
		const r = graded(text, withGrades('row_jump', { [fingers]: 0.5, [rows]: 0.3 }), {
			row_jump: 2
		});
		check(
			r.parts.row_jump[`${fingers}_${rows}`] === 100 && r.metrics.row_jump === 100,
			`grades: « ${text} » is an ${fingers} ${rows} row jump ${JSON.stringify(r.parts.row_jump)}`
		);
		check(
			near(r.score.contributions.row_jump, -0.5 * 0.3 * 2 * 100),
			`grades: « ${text} » weighs ${r.score.contributions.row_jump}`
		);
	}
	// One finger two rows apart is a two-row SFB, never a row jump; the same
	// row on two fingers is neither.
	const qz = graded('qz', flat);
	check(
		qz.metrics.row_jump === 0 && qz.parts.sfb.two_rows === 100,
		'grades: one finger two rows apart is a two-row SFB, no row jump'
	);
	check(graded('sd', flat).metrics.row_jump === 0, 'grades: one row, two fingers, no jump');
	// The maintainer's order with the shipped scale and weights: a two-row
	// SFB costs more than a one-row SFB, which costs more than any row jump,
	// adjacent fingers more than one apart, more than index and pinky.
	const pointsOf = (text) =>
		-E.analyse(qwerty, E.ngramsFromText(text), { keyboard: 'iso' }).score.total;
	const order = ['ec', 'ed', 'ex', '4s', '4a'].map(pointsOf);
	check(
		order.every((points, i) => i === 0 || order[i - 1] > points),
		`grades: SFB 2 rows > SFB 1 row > adjacent > one apart > index–pinky, ${order.map((p) => p.toFixed(1)).join(' > ')}`
	);
	// Travel by finger: Q (left pinky) and U (right index); their parts add
	// up to the distance metric and each is weighed by its finger's grade.
	const qu = graded('qu', withGrades('distance', { pinky: 2 }));
	const travel = qu.parts.distance;
	check(
		travel.pinky > 0 &&
			travel.index > 0 &&
			travel.ring === 0 &&
			near(travel.pinky + travel.index, qu.metrics.distance),
		`grades: « qu » travels ${JSON.stringify(travel)}`
	);
	check(
		near(qu.score.contributions.distance, -w.distance * (2 * travel.pinky + travel.index)),
		`grades: the pinky's travel weighs twice, ${qu.score.contributions.distance}`
	);
	// The alternation switch: « sjd » alternates (left, right, left); off, it
	// earns nothing whatever its weight.
	const sjd = graded('sjd', flat);
	check(
		near(sjd.score.contributions.alternation, w.alternation * 100),
		`grades: « sjd » earns its alternation ${sjd.score.contributions.alternation}`
	);
	check(
		graded('sjd', withGrades('alternation', { rewarded: false })).score.contributions
			.alternation === 0,
		'grades: an alternation not rewarded earns nothing'
	);
	// Refusals: an unknown table or grade, a negative factor, a value of the
	// wrong type, a run multiplier under 1.
	for (const [grades, why] of [
		[{ lsb: { one_row: 1 } }, 'an unknown table'],
		[{ sfb: { three_rows: 1 } }, 'an unknown grade'],
		[{ sfb: { one_row: -1 } }, 'a negative factor'],
		[{ distance: { pinky: '2' } }, 'a factor that is no number'],
		[{ sfs: { adjacent: 1 } }, 'the removed skipgram grades'],
		[{ alternation: { rewarded: 1 } }, 'a switch that is no boolean'],
		[{ hand_run: { length_3: 0.5 } }, 'a run multiplier under 1'],
		[{ hand_run: { growth: -1 } }, 'a negative run growth'],
		[{ row_jump: 1 }, 'a table that is no object']
	]) {
		let refused = false;
		try {
			E.score(qu, undefined, undefined, grades);
		} catch {
			refused = true;
		}
		check(refused, `grades: ${why} is refused`);
	}

	// (hand-run-2026-11-21) Same-hand runs, by hand: in « en vacances », on
	// Ergo-L, « vacances » is typed by the left hand alone. The key stream's
	// runs read as a chain: a run that starts carries on with chance 6 / 7
	// (« vacances » and the space after it), so a keystroke weighs far more
	// than in an alternating word; Ergopti alternates and weighs nothing.
	const ergol = byId.get('ergol');
	const ergopti = byId.get('ergopti');
	const runOf = (layout, text, grades) =>
		E.analyse(layout, E.ngramsFromText(text), { keyboard: 'iso', grades });
	const vacances = runOf(ergol, ' vacances ');
	check(
		near(vacances.parts.hand_run.carry, 6 / 7) && vacances.parts.hand_run.start === 1,
		`hand runs: « vacances » on Ergo-L carries on ${JSON.stringify(vacances.parts.hand_run)}`
	);
	const alternating = runOf(ergopti, ' vacances ');
	check(
		alternating.metrics.hand_run === 0 && vacances.metrics.hand_run > 300,
		`hand runs: Ergo-L ${vacances.metrics.hand_run} %, Ergopti ${alternating.metrics.hand_run} %`
	);
	// At 1 point per %, « vacances » on Ergo-L costs hundreds of points more.
	const runPoints = (r) => -E.score(r, { hand_run: 1 }).contributions.hand_run;
	check(
		runPoints(vacances) > runPoints(alternating) + 300,
		`hand runs: « vacances » costs ${runPoints(vacances)} on Ergo-L, ${runPoints(alternating)} on Ergopti`
	);
	// The scale worked by hand: carry 0 (no run longer than 2) and start ½
	// give runs of 1 and 2 in equal number, so 2 keystrokes in 3 are in a run
	// of 2; with length_2 at 4, the mean multiplier is (1 + 2 × 4) / 3 = 3.
	const scale = E.defaultGrades().hand_run;
	const links = { start: 0.5, carry: 0, keystrokes: 10 };
	const half = E.score(
		{
			metrics: Object.assign({}, vacances.metrics),
			parts: Object.assign({}, vacances.parts, { hand_run: links }),
			referenceBasis: vacances.referenceBasis
		},
		{ hand_run: 1 },
		undefined,
		{ hand_run: Object.assign({}, scale, { length_2: 4 }) }
	);
	check(
		near(half.contributions.hand_run, -200),
		`hand runs: the scale gives ${half.contributions.hand_run}`
	);
	// A run that always carries on is the whole stream: ten keys weigh
	// length_6 + 4 × growth.
	const whole = E.score(
		{
			metrics: vacances.metrics,
			parts: Object.assign({}, vacances.parts, {
				hand_run: { start: 1, carry: 1, keystrokes: 10 }
			}),
			referenceBasis: vacances.referenceBasis
		},
		{ hand_run: 1 }
	);
	check(
		near(whole.contributions.hand_run, -100 * (scale.length_6 + 4 * scale.growth - 1)),
		`hand runs: an endless run weighs ${whole.contributions.hand_run}`
	);
	// The linear growth beyond the last length, summed in closed form, matches
	// the series summed key by key.
	const series = { start: 0.6, carry: 0.7, keystrokes: 1000 };
	let weighted = 1 - series.start;
	let keys = 1 - series.start;
	for (let k = 2; k < 400; k++) {
		const p = series.start * series.carry ** (k - 2) * (1 - series.carry);
		const m = k <= 6 ? scale[`length_${k}`] : scale.length_6 + scale.growth * (k - 6);
		weighted += k * p * m;
		keys += k * p;
	}
	const closed = E.score(
		{
			metrics: vacances.metrics,
			parts: Object.assign({}, vacances.parts, { hand_run: series }),
			referenceBasis: vacances.referenceBasis
		},
		{ hand_run: 1 }
	);
	check(
		near(-closed.contributions.hand_run, 100 * (weighted / keys - 1)),
		`hand runs: closed form ${-closed.contributions.hand_run}, series ${100 * (weighted / keys - 1)}`
	);
	// rescore() follows an edited scale and shows it in the metric.
	const steeper = E.rescore([runOf(ergol, ' vacances ')], undefined, undefined, {
		hand_run: Object.assign({}, scale, { growth: 3 })
	})[0];
	check(
		steeper.metrics.hand_run > vacances.metrics.hand_run,
		`hand runs: a steeper growth shows ${steeper.metrics.hand_run} %`
	);

	// The flat model is the single weights' score: with E.flatGrades() and
	// row_jump and hand_run at 0, the total is the sum of ± weight × metric,
	// to the last bit, as before the graded costs (2026-11-21).
	const swann = E.ngramsFromText(fs.readFileSync(SPEED_CORPUS, 'utf8').slice(0, 20000));
	const flatWeights = Object.assign(E.defaultWeights(), { row_jump: 0, hand_run: 0 });
	for (const id of ['azerty', 'qwerty', 'bepo', 'ergopti']) {
		const r = E.analyse(byId.get(id), swann, { grades: flat, weights: flatWeights });
		let total = 0;
		for (const [metric, weight] of Object.entries(r.score.weights)) {
			const sign = E.METRICS[metric].better === 'higher' ? 1 : -1;
			total += sign * weight * r.metrics[metric];
		}
		check(r.score.total === total, `grades: ${id} flat ${r.score.total}, single weights ${total}`);
	}

	// Every scorer reads the grades: rescore(), scoreSession(), the keys'
	// costs, the word efforts and the pair matrix.
	const custom = E.scoreGrades({
		sfb: { two_rows: 2 },
		row_jump: { one_apart: 0.5, index_pinky: 0.1, one_row: 0.5 },
		distance: { pinky: 1.7, ring: 1.3 },
		alternation: { rewarded: false },
		hand_run: { growth: 2 }
	});
	const weights = { row_jump: 2.5, hand_run: 0.1 };
	const keySum = (costs) => Object.values(costs).reduce((sum, v) => sum + v, 0);
	for (const id of ['azerty', 'ergopti']) {
		const full = E.analyse(byId.get(id), swann, { grades: custom, weights });
		const session = E.scoreSession(byId.get(id), swann, { grades: custom, weights }).total;
		check(
			Math.abs(full.score.total - session) <= 1e-9 * Math.abs(full.score.total),
			`grades: ${id} session ${session}, analyse ${full.score.total}`
		);
		const plain = E.analyse(byId.get(id), swann, { weights });
		const again = E.rescore([plain], weights, undefined, custom)[0];
		check(near(again.score.total, full.score.total), `grades: ${id} rescore ${again.score.total}`);
		const costs = E.KEY_COST_METRICS.reduce(
			(sum, metric) => sum - full.score.contributions[metric],
			0
		);
		const keyed = keySum(E.keyScoreCost(full, weights, undefined, custom));
		check(near(keyed, costs), `grades: ${id} keys cost ${keyed}, the score ${costs}`);
	}
	const ecWord = (grades) =>
		E.wordEfforts(qwerty, { ec: 1 }, { keyboard: 'iso', grades }).words[0].parts.sfb;
	check(
		near(ecWord(custom) - ecWord(flat), w.sfb * 100),
		`grades: « ec » word effort ${ecWord(custom)}`
	);
	const ecPair = (grades) =>
		E.bigramMatrix(qwerty, E.ngramsFromText('ec'), { keyboard: 'iso', grades }).pairs[0].points;
	check(
		near(ecPair(custom) - ecPair(flat), -w.sfb * 100),
		`grades: the « ec » pair is worth ${ecPair(custom)}`
	);

	// The typing choice's cost reads the default grades: an engine whose
	// score_weights give two-row SFBs 3 and row_jump 1 makes « ec » and « ex »
	// cost that much more per 100 bigrams.
	const steep = {};
	vm.createContext(steep);
	for (const file of [LEGEND_PATH, DATA_PATH])
		vm.runInContext(fs.readFileSync(file, 'utf8'), steep, { filename: file });
	vm.runInContext(
		'LAYOUT_ANALYSIS_DATA.grades.sfb.two_rows = 3; LAYOUT_ANALYSIS_DATA.weights.row_jump = 1;',
		steep
	);
	vm.runInContext(fs.readFileSync(ENGINE_PATH, 'utf8'), steep, { filename: ENGINE_PATH });
	const S = vm.runInContext('LAYOUT_ANALYSIS', steep);
	const defaults = E.defaultGrades();
	for (const [text, added] of [
		['ec', (3 - defaults.sfb.two_rows) * w.sfb * 100],
		['ex', (1 - w.row_jump) * defaults.row_jump.adjacent * defaults.row_jump.two_rows * 100]
	]) {
		const before = E.analyse(qwerty, E.ngramsFromText(text), { keyboard: 'iso' }).typing.cost;
		const after = S.analyse(qwerty, E.ngramsFromText(text), { keyboard: 'iso' }).typing.cost;
		check(
			near(after - before, added),
			`grades: « ${text} »'s typing cost grows by ${after - before}`
		);
	}
}

// ================================
// ======= 17/ Thumb keys =========
// ================================

{
	const qwerty = byId.get('qwerty');
	const thumbLayout = (rows) => ({
		id: 'thumb_test',
		rows: Object.assign({}, qwerty.rows, { KeyT: [null, null, null, null] }, rows)
	});
	const text = E.ngramsFromText('t t t t t');
	// The right thumb types t and the space (KanaMode and Convert): every pair
	// is two keys of one thumb, an SFB.
	const sameThumbRows = {
		KanaMode: ['t', 'T', null, null],
		Convert: [' ', ' ', null, null],
		Space: [null, null, null, null]
	};
	const sameThumb = E.analyse(thumbLayout(sameThumbRows), text, { keyboard: 'corne' });
	check(
		near(sameThumb.metrics.sfb, 100),
		`thumb keys: t and the space on the right thumb are not all SFBs (${sameThumb.metrics.sfb} %)`
	);
	// (left-thumb-one-key, maintainer 2026-11-21) The left thumb types on one
	// key: its second is Alt (Cmd on macOS), the others further away. With
	// the space on the Corne's Space, NonConvert is the left thumb's second
	// key: t there is on a key the board lacks, never a thumb SFB.
	const leftTwice = E.analyse(thumbLayout({ NonConvert: ['t', 'T', null, null] }), text, {
		keyboard: 'corne'
	});
	check(
		leftTwice.incomplete &&
			leftTwice.coverage.missingRequired.includes('t') &&
			leftTwice.coverage.missingKeys.includes('NonConvert') &&
			leftTwice.metrics.sfb === 0,
		`left thumb one key: t on NonConvert beside the space bar is typed ` +
			`(missing keys ${leftTwice.coverage.missingKeys}, ${leftTwice.metrics.sfb} % SFB)`
	);
	// The same layout on the Kinesis, whose space is the right thumb's: NonConvert
	// is the left thumb's only key, and t is typed.
	const leftOnKinesis = E.analyse(thumbLayout({ NonConvert: ['t', 'T', null, null] }), text, {
		keyboard: 'kinesis_advantage'
	});
	check(
		!leftOnKinesis.incomplete && !leftOnKinesis.coverage.missingKeys.includes('NonConvert'),
		`left thumb one key: t on the Kinesis's NonConvert is missing (${leftOnKinesis.coverage.missingKeys})`
	);
	// The space on NonConvert and t on the Corne's Space: the space's key is the
	// one, t is missing.
	const spaceOnRest = E.analyse(
		thumbLayout({ NonConvert: [' ', ' ', null, null], Space: ['t', 'T', null, null] }),
		text,
		{ keyboard: 'corne' }
	);
	check(
		spaceOnRest.incomplete &&
			spaceOnRest.coverage.missingKeys.includes('Space') &&
			!spaceOnRest.coverage.missingKeys.includes('NonConvert'),
		`left thumb one key: the space on NonConvert leaves t on Space typed (${spaceOnRest.coverage.missingKeys})`
	);
	// The ErgoDox's other left thumb keys (idle_thumb_keys) type nothing, even
	// alone: they are not on the board, nor are they thumb keys the optimizer fills.
	const ergodox = E.keyboard('ergodox');
	const idle = sandbox.LAYOUT_ANALYSIS_DATA.model.idle_thumb_keys || [];
	check(
		idle.length === 4 &&
			idle.every((code) => !ergodox.index.has(code) && !E.thumbKeys().includes(code)) &&
			ergodox.leftThumbCodes.join() === 'Space,NonConvert',
		`left thumb one key: the ErgoDox left thumb types on ${ergodox.leftThumbCodes}`
	);
	const idleAlone = E.analyse(
		thumbLayout({
			LeftThumbMiddle: ['t', 'T', null, null],
			Convert: [' ', ' ', null, null],
			Space: [null, null, null, null]
		}),
		text,
		{ keyboard: 'ergodox' }
	);
	check(
		idleAlone.incomplete && idleAlone.coverage.missingKeys.includes('LeftThumbMiddle'),
		`left thumb one key: t on the ErgoDox's LeftThumbMiddle is typed (${idleAlone.coverage.missingKeys})`
	);
	// The incremental objective agrees with analyse() on a dropped key.
	check(
		near(
			E.scoreSession(thumbLayout({ NonConvert: ['t', 'T', null, null] }), text, {
				keyboard: 'corne'
			}).total,
			leftTwice.score.total
		),
		'left thumb one key: scoreSession and analyse() disagree on the dropped key'
	);
	// The space on the right thumb instead: no pair of one thumb, none counted.
	const twoThumbs = E.analyse(
		thumbLayout({
			NonConvert: ['t', 'T', null, null],
			Convert: [' ', ' ', null, null],
			Space: [null, null, null, null]
		}),
		text,
		{ keyboard: 'corne' }
	);
	check(
		twoThumbs.metrics.sfb === 0 && !twoThumbs.incomplete,
		`thumb keys: t and the space on two thumbs make ${twoThumbs.metrics.sfb} % SFB`
	);
	// The incremental objective counts the thumb SFB as analyse() does.
	const session = E.scoreSession(thumbLayout(sameThumbRows), text, { keyboard: 'corne' });
	check(
		near(session.total, sameThumb.score.total),
		`thumb keys: scoreSession ${session.total} is not analyse()'s ${sameThumb.score.total}`
	);
	// A rest key costs no travel; KanaMode is reached from the nearest rest.
	const corne = E.keyboard('corne');
	const reach = (code) => corne.reach[corne.index.get(code)];
	check(
		reach('NonConvert') === 0 && reach('Convert') === 0 && near(reach('KanaMode'), 19.05),
		`thumb keys: Corne reach ${reach('NonConvert')} ${reach('Convert')} ${reach('KanaMode')} mm`
	);
	// ISO and ANSI have no thumb key: there the layout lacks its t.
	for (const keyboardId of ['iso', 'ansi'])
		check(
			E.thumbKeys().every((code) => !E.keyboard(keyboardId).index.has(code)),
			`thumb keys: ${keyboardId} has a thumb key`
		);
	const onIso = E.analyse(thumbLayout({ NonConvert: ['t', 'T', null, null] }), text, {});
	check(
		onIso.incomplete && onIso.coverage.missingRequired.includes('t'),
		'thumb keys: a thumb t is not missing on ISO'
	);
	// JIS has them physically, on its own thumbs: its three, not the
	// ErgoDox's board-only thumb keys (board_only_keys).
	const jis = E.keyboard('jis');
	const boardOnly = new Set(sandbox.LAYOUT_ANALYSIS_DATA.model.board_only_keys);
	check(
		E.thumbKeys()
			.filter((code) => !boardOnly.has(code))
			.every((code) => jis.index.has(code)) &&
			E.thumbKeys()
				.filter((code) => boardOnly.has(code))
				.every((code) => !jis.index.has(code)) &&
			jis.finger[jis.index.get('NonConvert')] === 4 &&
			jis.finger[jis.index.get('Convert')] === 5,
		'thumb keys: JIS lacks its thumb keys or their thumbs'
	);

	// (thumb-pairs, maintainer 2026-11-19) A thumb letter takes part in the
	// pair and trigram metrics like a finger's key; only the space stays out,
	// but for the thumb SFB. On the Corne, t on the left thumb's NonConvert
	// (row 5) and the space on the right thumb's Convert, worked by hand:
	const N = [null, null, null, null];
	const tLeft = thumbLayout({
		NonConvert: ['t', 'T', null, null],
		Convert: [' ', ' ', null, null],
		Space: N
	});
	const onCorne = (layout, typed) =>
		E.analyse(layout, E.ngramsFromText(typed), { keyboard: 'corne' });
	// « dft »: D→F (middle to index) and F→t (index to thumb) both roll
	// inward, 2 bigrams; d f t is one inward trigram roll. The thumb's row is
	// below every finger's: F→t is neither a scissor nor a row jump.
	const dft = onCorne(tLeft, 'dft');
	check(
		dft.coverage.bigrams === 2 &&
			dft.metrics.roll_in === 100 &&
			dft.metrics.scissors === 0 &&
			dft.metrics.half_scissors === 0 &&
			dft.metrics.row_jump === 0,
		`thumb pairs: « dft » has ${dft.coverage.bigrams} bigrams, roll in ${dft.metrics.roll_in} %, ` +
			`scissors ${dft.metrics.scissors} %, row jumps ${dft.metrics.row_jump} %`
	);
	check(
		dft.coverage.trigrams === 1 && dft.metrics.roll3_in === 100,
		`thumb pairs: « dft » has ${dft.coverage.trigrams} trigrams, roll3 in ${dft.metrics.roll3_in} %`
	);
	// « tjf »: t (left thumb), j (right index), f (left index): two hand
	// changes and one alternation.
	const tjf = onCorne(tLeft, 'tjf');
	check(
		tjf.coverage.bigrams === 2 &&
			tjf.metrics.hand_change === 100 &&
			tjf.coverage.trigrams === 1 &&
			tjf.metrics.alternation === 100,
		`thumb pairs: « tjf » has hand changes ${tjf.metrics.hand_change} % of ` +
			`${tjf.coverage.bigrams}, alternation ${tjf.metrics.alternation} % of ${tjf.coverage.trigrams}`
	);
	// « ft f »: F→t counts; t→space and space→F (the space on its own thumb
	// key, the other thumb) count in no metric, nor do the two trigrams.
	const ftf = onCorne(tLeft, 'ft f');
	check(
		ftf.coverage.bigrams === 1 &&
			ftf.metrics.roll_in === 100 &&
			ftf.metrics.hand_change === 0 &&
			ftf.coverage.trigrams === 0,
		`thumb pairs: « ft f » counts ${ftf.coverage.bigrams} bigrams and ` +
			`${ftf.coverage.trigrams} trigrams (hand changes ${ftf.metrics.hand_change} %)`
	);
	// (thumb-sfb) t and the space on one thumb (KanaMode and Convert, 1 key
	// across and 0.25 up: 19.636 mm, thumb factor 1): each of the
	// 8 bigrams of « t t t t t », t then space and space then t, is an SFB
	// with its travel, sfb_distance = 100 × 19.636 = 1963.629 mm.
	const thumbMm = Math.hypot(1, 0.25) * 19.05;
	check(
		sameThumb.coverage.bigrams === 8 &&
			near(sameThumb.metrics.sfb_distance, 100 * thumbMm) &&
			near(sameThumb.score.contributions.sfb, -5 * 100) &&
			near(sameThumb.score.contributions.sfb_distance, -0.26 * 100 * thumbMm),
		`thumb SFB: t and the space on one thumb travel ${sameThumb.metrics.sfb_distance} mm ` +
			`over ${sameThumb.coverage.bigrams} bigrams`
	);
	check(
		sameThumb.keys.KanaMode.sfb === 100 && sameThumb.keys.Convert.sfb === 100,
		'thumb SFB: both thumb keys carry the SFB'
	);
	// Two letters on two keys of the right thumb (e on Convert, n on KanaMode,
	// 19.636 mm apart), the space on the left thumb: « en » and « ne » are
	// SFBs with that travel.
	const twoLetters = thumbLayout({
		KeyE: N,
		KeyN: N,
		Convert: ['e', 'E', null, null],
		KanaMode: ['n', 'N', null, null],
		NonConvert: [' ', ' ', null, null],
		Space: N
	});
	for (const typed of ['en', 'ne']) {
		const r = onCorne(twoLetters, typed);
		check(
			r.metrics.sfb === 100 && near(r.metrics.sfb_distance, 100 * thumbMm),
			`thumb SFB: « ${typed} » on one thumb is ${r.metrics.sfb} % SFB, ${r.metrics.sfb_distance} mm`
		);
	}
	// (thumb-travel) Convert is a rest key (0 mm); KanaMode is 1 key from the
	// right thumb's home key (AltGr's), 19.05 mm: the distance metric of n
	// typed alone, and of « en » ((0 + 19.05) / 2 per character).
	check(
		onCorne(twoLetters, 'e').metrics.distance === 0 &&
			near(onCorne(twoLetters, 'n').metrics.distance, 19.05) &&
			near(onCorne(twoLetters, 'en').metrics.distance, 19.05 / 2),
		'thumb travel: a rest key costs 0 mm, KanaMode its 19.05 mm from the nearest rest'
	);
	// (thumb-shared-bar) The shared space bar is the left thumb's (the
	// fingering's Space), as before: on JIS, t on NonConvert beside the space
	// on the bar is the left thumb's second key, so missing (2026-11-21), t on
	// Convert and the bar two thumbs (no pair counted).
	const leftOnJis = E.analyse(thumbLayout({ NonConvert: ['t', 'T', null, null] }), text, {
		keyboard: 'jis'
	});
	const rightOnJis = E.analyse(thumbLayout({ Convert: ['t', 'T', null, null] }), text, {
		keyboard: 'jis'
	});
	check(
		leftOnJis.incomplete &&
			leftOnJis.coverage.missingKeys.includes('NonConvert') &&
			!rightOnJis.incomplete &&
			rightOnJis.coverage.bigrams === 0,
		`thumb shared bar: JIS left thumb missing ${leftOnJis.coverage.missingKeys}, ` +
			`right thumb ${rightOnJis.coverage.bigrams} bigrams`
	);
	// The incremental objective follows every rule, thumb letters included.
	for (const [layout, typed] of [
		[tLeft, 'dft tjf ft f'],
		[twoLetters, 'en ne dense']
	]) {
		const ngrams = E.ngramsFromText(typed);
		const full = E.analyse(layout, ngrams, { keyboard: 'corne' }).score.total;
		const incremental = E.scoreSession(layout, ngrams, { keyboard: 'corne' }).total;
		check(
			near(incremental, full),
			`thumb keys: scoreSession ${incremental} is not analyse()'s ${full} on « ${typed} »`
		);
	}
}

// ==========================================
// ======= 18/ A layout's own levels =======
// ==========================================

// (layout-levels-2026-11-20) Neo's Mod3 and Mod4 are levels of their own:
// before, the model had four levels, so Neo's ¿ ¡ and its level-4 dead ¨
// were unsupported and its Mod3 was costed as AltGr on a thumb.
{
	// Every library layout of four levels declared again with a fifth, empty
	// level and its third and fourth held on AltGr's key: the declared path
	// measures exactly what the four default levels do.
	const declared = (layout) => ({
		id: layout.id,
		name: layout.name,
		fingering: layout.fingering,
		rows: Object.fromEntries(
			Object.entries(layout.rows).map(([code, row]) => [code, row.concat([null])])
		),
		dead: layout.dead,
		command: layout.command,
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['third'] },
			{ id: 'shift_altgr', shift: true, hold: ['third'] },
			{ id: 'spare', hold: ['spare'] }
		],
		modifiers: {
			third: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
			spare: { label: 'Spare', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] }
		}
	});
	let differing = [];
	for (const layout of library) {
		if (layout.levels) continue;
		const plain = E.analyse(layout, prepared, {});
		const again = E.analyse(declared(layout), prepared, {});
		if (
			JSON.stringify(metricIds.map((id) => plain.metrics[id])) !==
				JSON.stringify(metricIds.map((id) => again.metrics[id])) ||
			plain.score.total !== again.score.total
		)
			differing.push(layout.id);
	}
	check(
		differing.length === 0,
		`levels: declared levels move the metrics of ${differing.length} layouts (${differing.slice(0, 5).join(', ')})`
	);

	// A QWERTY with Neo's levels: Mod3 on Caps Lock and the ISO key left of
	// Enter, Mod4 on the key right of left Shift and on AltGr, each held by
	// the other hand when the board has its key.
	const qwerty = byId.get('qwerty');
	const neoLevels = (extra) => ({
		id: 'levels_test',
		// Its modifier keys type nothing.
		rows: Object.assign(
			Object.fromEntries(
				Object.entries(qwerty.rows)
					.filter(([code]) => code !== 'Backslash' && code !== 'IntlBackslash')
					.map(([code, row]) => [code, row.concat([null, null])])
			),
			extra
		),
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'mod3', hold: ['mod3'] },
			{ id: 'shift_mod3', shift: true, hold: ['mod3'] },
			{ id: 'mod4', hold: ['mod4'] },
			{ id: 'mod3_mod4', hold: ['mod3', 'mod4'] }
		],
		modifiers: {
			mod3: {
				label: 'Mod3',
				for_left_hand: ['Backslash', 'CapsLock'],
				for_right_hand: ['CapsLock', 'Backslash']
			},
			mod4: {
				label: 'Mod4',
				for_left_hand: ['AltRight'],
				for_right_hand: ['IntlBackslash', 'AltRight']
			}
		}
	});
	const neo = neoLevels({
		KeyF: ['f', 'F', null, null, '¡', null],
		KeyJ: ['j', 'J', null, null, '¿', null],
		KeyK: ['k', 'K', null, null, null, '∀']
	});
	const text = E.ngramsFromText('¿¡∀');
	const presses = (keyboard) => {
		const k = E.keyNgrams(neo, text, { keyboard });
		const at = (code) => (k.board.index.has(code) ? k.presses[k.board.index.get(code)] : null);
		return {
			unsupported: k.unsupported,
			caps: at('CapsLock'),
			bksl: at('Backslash'),
			lsgt: at('IntlBackslash'),
			ralt: at('AltRight')
		};
	};
	const iso = presses('iso');
	check(
		iso.unsupported === 0 && iso.lsgt === 2 && iso.ralt === 1 && iso.caps === 1 && iso.bksl === 0,
		`levels: ¿ ¡ ∀ on ISO press ${JSON.stringify(iso)}, not Mod4 twice on the left key, once on AltGr, Mod3 once on Caps Lock`
	);
	// ANSI has no key right of left Shift: Mod4 falls to AltGr, as declared.
	const ansi = presses('ansi');
	check(
		ansi.unsupported === 0 && ansi.lsgt === null && ansi.ralt === 3 && ansi.caps === 1,
		`levels: ¿ ¡ ∀ on ANSI press ${JSON.stringify(ansi)}, not Mod4 three times on AltGr`
	);
	// The Corne has no key for Mod3: its level types nothing there.
	const corne = presses('corne');
	check(
		corne.unsupported === 1 && corne.ralt === 2,
		`levels: on the Corne, ∀ (Mod3+Mod4) is not unsupported or ¿ ¡ not on AltGr: ${JSON.stringify(corne)}`
	);
	const result = E.analyse(neo, text, {});
	check(
		result.metrics.unsupported === 0 && near(result.metrics.altgr_usage, 100),
		`levels: Neo's levels count ${result.metrics.altgr_usage} % of their characters as held beyond Shift`
	);
	const session = E.scoreSession(neo, text, {});
	check(
		near(session.total, result.score.total),
		`levels: scoreSession ${session.total} is not analyse()'s ${result.score.total}`
	);
	let kept = false;
	try {
		session.trial(Object.assign({}, neo, { levels: neo.levels.slice() }));
	} catch (error) {
		kept = /keeps the levels/.test(error.message);
	}
	check(kept, 'levels: a score session took a trial with other levels');
	// The pages write each level's modifiers before the key: after e, ¿ is
	// typed on j (no SFB with e's middle finger), after u on d.
	const twice = neoLevels({
		KeyD: ['d', 'D', '¿', null, null, null],
		KeyJ: ['j', 'J', null, null, '¿', null]
	});
	const rows = E.typingRows(E.analyse(twice, E.ngramsFromText('e¿ u¿ e¿ u¿'), {}), twice);
	const ways = (rows.find((row) => row.char === '¿') || { ways: [] }).ways.map((way) => way.keys);
	check(
		ways.includes('Mod3+d') && ways.includes('Mod4+j'),
		`levels: ¿ is typed via ${JSON.stringify(ways)}, not « Mod3+d » and « Mod4+j »`
	);
	// Malformed levels are refused.
	for (const [what, layout] of [
		[
			'a row of four cells',
			Object.assign(neoLevels({}), { rows: { KeyA: ['a', 'A', null, null] } })
		],
		['a character on a modifier key', neoLevels({ CapsLock: ['x', 'X', null, null, null, null] })],
		['no modifiers', Object.assign(neoLevels({}), { modifiers: undefined })],
		[
			'a third level with Shift',
			Object.assign(neoLevels({}), {
				levels: neoLevels({}).levels.map((level, i) =>
					i === 2 ? Object.assign({}, level, { shift: true }) : level
				)
			})
		],
		[
			'an unknown modifier',
			Object.assign(neoLevels({}), {
				levels: neoLevels({}).levels.map((level, i) =>
					i === 4 ? { id: 'mod5', hold: ['mod5'] } : level
				)
			})
		]
	]) {
		let refused = false;
		try {
			E.analyse(layout, text, {});
		} catch (error) {
			refused = /layout_analysis/.test(error.message);
		}
		check(refused, `levels: ${what} was not refused`);
	}
	// (levels-cache-rows-2026-11-24) A copy sharing a checked layout's levels
	// (the optimizer's trials, Object.assign) that types on a key holding its
	// modifier was taken: the levels' cache skipped the rows. Neo 2 with x on
	// Caps Lock, its Mod3, is refused.
	const neoCopy = byId.get('neo2_new');
	let typedOnMod3 = false;
	try {
		E.analyse(
			Object.assign({}, neoCopy, {
				id: 'neo_caps',
				rows: Object.assign({}, neoCopy.rows, {
					CapsLock: ['x'].concat(neoCopy.rows.KeyA.slice(1).map(() => null))
				})
			}),
			text,
			{}
		);
	} catch (error) {
		typedOnMod3 = /types on CapsLock, which holds its modifier mod3/.test(error.message);
	}
	check(typedOnMod3, 'levels: a copy of Neo 2 types on Caps Lock, which holds its Mod3');
}

// ===================================
// ======= 19/ Optional keys =========
// ===================================

{
	// (standard-board-character-keys-2026-11-24) KLA's TypeMatrix, BvoFRak
	// (ANSI), Arensito and AOEYK type on Tab, Caps Lock, Enter and the right
	// Control, which had no code of a typing key: their files stayed out.
	// Tab, Enter and the right Control are optional keys (on a layout's board
	// only when it types on one), Caps Lock a held key a layout typing on it
	// keeps as a character key.
	const optional = ['Tab', 'Enter', 'ControlRight'];
	for (const id of ['iso', 'ansi', 'ortho', 'iso_angle', 'jis', 'abnt'])
		check(
			optional.every((code) => !E.keyboard(id).index.has(code)) &&
				optional.every((code) => E.layoutKeyboard(byId.get('arensito_kla'), id).index.has(code)),
			`optional keys: ${id} has them for every layout, or not for one typing on Enter`
		);
	check(
		E.layoutKeyboard(byId.get('qwerty'), 'iso') === E.keyboard('iso'),
		'optional keys: a layout typing on none of them is not measured on the ISO board'
	);
	for (const code of ['Tab', 'CapsLock', 'Enter', 'ControlRight'])
		check(E.typingCodes().includes(code), `optional keys: ${code} is no typing code`);
	// ISO Enter is pressed on its lower part, level with the home row; ANSI's
	// is a home-row key; Tab is the left pinky's, Enter and the right Control
	// the right pinky's.
	for (const id of ['iso', 'ansi']) {
		const board = E.layoutKeyboard(byId.get('arensito_kla'), id);
		const at = (code) => board.index.get(code);
		check(
			board.row[at('Enter')] === board.row[at('KeyA')] &&
				board.finger[at('Enter')] === board.finger[at('Semicolon')] &&
				board.finger[at('Tab')] === board.finger[at('KeyA')] &&
				board.finger[at('ControlRight')] === board.finger[at('Semicolon')],
			`optional keys: ${id} Enter row ${board.row[at('Enter')]}, fingers ` +
				`${board.finger[at('Tab')]} ${board.finger[at('Enter')]} ${board.finger[at('ControlRight')]}`
		);
	}
	// Each file's characters there, typed and complete on ISO and ANSI; on a
	// board without the key (the Corne), a letter there makes the layout
	// incomplete.
	for (const [id, code, cells] of [
		['typematrix', 'Tab', 'qQ'],
		['typematrix', 'CapsLock', 'aA'],
		['bvofrak1_kla', 'Tab', 'qQ'],
		['arensito_kla', 'Enter', 'àÀ|'],
		['aoeyk', 'ControlRight', '\\|']
	]) {
		const row = byId.get(id).rows[code] || [];
		check(
			row.filter((cell) => cell !== null).join('') === cells,
			`optional keys: ${id} ${code} holds ${JSON.stringify(row)}, its KLA file ${cells}`
		);
		for (const keyboard of ['iso', 'ansi']) {
			const result = E.analyse(byId.get(id), prepared, { keyboard });
			check(
				!result.incomplete &&
					!result.coverage.missingKeys.includes(code) &&
					(code === 'ControlRight' || result.keys[code].presses > 0),
				`optional keys: ${id} on ${keyboard} does not type on ${code}`
			);
		}
	}
	const corne = E.analyse(byId.get('typematrix'), prepared, { keyboard: 'corne' });
	check(
		corne.incomplete && corne.coverage.missingRequired.join('') === 'aqAQ',
		`optional keys: TypeMatrix on the Corne lacks ${corne.coverage.missingRequired.join('')}`
	);
	// A drawing shows Caps Lock as a key of the layouts typing on it only.
	check(
		!E.heldCodesOf(byId.get('typematrix')).includes('CapsLock') &&
			E.heldCodesOf(byId.get('qwerty')).includes('CapsLock'),
		'optional keys: heldCodesOf keeps Caps Lock for TypeMatrix, or drops it for QWERTY'
	);
}

if (errors.length > 0) {
	for (const error of errors) console.error(`  ✗ ${error}`);
	console.error(`test-layout-analysis-engine: ${errors.length} problem(s)`);
	process.exit(1);
}
console.log(
	`test-layout-analysis-engine: OK (${vectors.length} vectors, ${compared} values, ` +
		`${library.length} layouts in ${elapsedMs.toFixed(0)} ms (${speed.ratio.toFixed(1)} table walks), ` +
		`${goldenValues} golden values, ` +
		`largest gap ${goldenGap.toExponential(1)})`
);
