// packages/analysis/analyzer/tests/common/unit/analysers/api_results.test.cjs

/**
 * ==============================================================================
 * MODULE: Analyser Scores Public API
 * DESCRIPTION:
 * The published functions of the other analysers' scorers
 * (analyser scores documentation, « API »): the analysers' descriptions,
 * the fields of a score, both fingerings side by side, the levels a layout is
 * read on and the refusals of invalid input.
 *
 * WHAT IS CHECKED:
 * 1. analysers() gives each analyser's published description, as a copy.
 * 2. score() and scoreAll() give the analyser's id, direction, unit and
 *    fidelity with its value and parts, under both fingerings.
 * 3. A layout with more than four levels scores as its four levels.
 * 4. An unknown analyser, keyboard, fingering or profile, and a non-text
 *    corpus of textTables, are refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('fs');
const { loadAnalysis, createChecks, SCORES_PATH } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: api_results');

// Two reference layouts stand for keycraft's 150: its statistics are not what
// this file checks, and 150 layouts would be scored for every new corpus.
const {
	engine: E,
	scores: S,
	data
} = loadAnalysis({
	change: (given) => {
		const { model } = given.analysers.keycraft;
		model.reference_layouts = model.reference_layouts.slice(0, 2);
	}
});

const FIELDS = [
	'name',
	'author',
	'url',
	'repository',
	'revision',
	'licence',
	'better',
	'unit',
	'digits'
];

const LAYOUT = {
	id: 'test',
	rows: {
		KeyA: ['a', 'A', null, null],
		KeyJ: ['b', 'B', null, null],
		KeyD: ['c', 'C', 'd', null],
		KeyQ: ['e', 'E', 'f', 'F'],
		Space: [' ', ' ', null, null]
	}
};
const TEXT = 'abc cab dab abac bad cad add baccab bee ae ';

// ===============================
// ======= 1/ Descriptions =======
// ===============================

check('each analyser is described as published, in display order', () => {
	const listed = S.analysers();
	assert.deepStrictEqual(
		listed.map((a) => a.id),
		S.ORDER
	);
	for (const analyser of listed) {
		const entry = data.analysers[analyser.id];
		for (const field of FIELDS)
			assert.equal(analyser[field], entry[field], `${analyser.id}.${field}`);
		assert.deepStrictEqual(analyser.fidelity, entry.fidelity);
		assert.deepStrictEqual(analyser.headline, entry.headline || []);
	}
	const cyanophage = listed.find((a) => a.id === 'cyanophage');
	assert.equal(cyanophage.name, 'Cyanophage optimiser');
	assert.deepStrictEqual(cyanophage.headline, []);
	// The analyser without a score names the parts to show.
	assert.ok(listed.some((a) => a.headline.length > 0));
});

check('changing a description changes no score', () => {
	S.analysers()[0].fidelity.tables = 'changed';
	assert.equal(S.fidelity(S.ORDER[0], E.ngramsFromText(TEXT)), S.analysers()[0].fidelity.tables);
	assert.notEqual(S.analysers()[0].fidelity.tables, 'changed');
});

// =========================
// ======= 2/ Scores =======
// =========================

check('a score names its analyser, direction, unit and fidelity', () => {
	const tables = E.ngramsFromText(TEXT);
	for (const { id, better, unit, fidelity } of S.analysers()) {
		const result = S.score(id, LAYOUT, tables);
		assert.deepStrictEqual(
			[result.id, result.better, result.unit, result.fidelity],
			[id, better, unit, fidelity.tables]
		);
		assert.equal(result.value === null, better === 'none', id);
		assert.ok(Object.keys(result.parts).length > 0, `${id} parts`);
	}
});

check('scoreAll gives every analyser under its fingering and the user one', () => {
	const tables = E.ngramsFromText(TEXT);
	// « e » on a thumb changes the custom numbers only.
	const options = { keyboard: 'ansi', profile: { fingers: { KeyQ: 'rt' } } };
	const all = S.scoreAll(LAYOUT, tables, options);
	assert.deepStrictEqual(Object.keys(all), S.ORDER);
	for (const id of S.ORDER) {
		assert.deepStrictEqual(Object.keys(all[id]), ['official', 'custom'], id);
		for (const fingering of ['official', 'custom'])
			assert.deepStrictEqual(
				all[id][fingering],
				S.score(id, LAYOUT, tables, { ...options, fingering }),
				`${id} ${fingering}`
			);
	}
	assert.notDeepStrictEqual(all.cyanophage.custom, all.cyanophage.official);
});

check('without options the board is ISO and the fingering the analyser one', () => {
	const tables = E.ngramsFromText(TEXT);
	const keys = {
		id: 'test',
		rows: { IntlBackslash: ['a', null, null, null], KeyJ: ['b', null, null, null] }
	};
	for (const options of [undefined, {}])
		assert.deepStrictEqual(
			S.score('keycraft', keys, tables, options),
			S.score('keycraft', keys, tables, { keyboard: 'iso', fingering: 'official' })
		);
	assert.notDeepStrictEqual(
		S.score('keycraft', keys, tables).parts,
		S.score('keycraft', keys, tables, { keyboard: 'ansi' }).parts
	);
});

check('a text with its own counts is read as a text', () => {
	const own = S.textTables('abc');
	// genkey's one skipgram of « abc », and Oxeylyzer's three characters.
	assert.deepStrictEqual(own.genkey, { skipgrams: { ac: 1 } });
	assert.equal(own.oxeylyzer.chars, 3);
	const plain = E.ngramsFromText(TEXT);
	const withText = { ...E.ngramsFromText(TEXT), analysers: S.textTables(TEXT) };
	for (const [tables, corpus] of [
		[plain, 'tables'],
		[withText, 'text']
	]) {
		const expected = data.analysers.genkey.fidelity[corpus];
		assert.equal(S.fidelity('genkey', tables), expected, corpus);
		assert.equal(S.score('genkey', LAYOUT, tables).fidelity, expected, corpus);
	}
});

check('a script run with a module object gets the API as its exports', () => {
	const given = { exports: {} };
	// The classic script as a CommonJS host runs it, without the engine: that is
	// only needed by a score.
	new Function('module', fs.readFileSync(SCORES_PATH, 'utf8'))(given);
	assert.deepStrictEqual(given.exports.ORDER, S.ORDER);
});

// =========================
// ======= 3/ Levels =======
// =========================

// Neo's shape: a fifth level behind its own modifier.
const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'altgr', hold: ['altgr'] },
	{ id: 'shift_altgr', hold: ['altgr'], shift: true },
	{ id: 'mod4', hold: ['mod4'] }
];
const MODIFIERS = {
	altgr: { label: 'AltGr', for_left_hand: ['AltRight'], for_right_hand: ['AltRight'] },
	mod4: { label: 'Mod4', for_left_hand: ['CapsLock'], for_right_hand: ['Backslash'] }
};

check('the levels beyond the fourth are left out of every analyser', () => {
	// « z » sits on the fifth level only, on a letter key and on the Tab key.
	const rows = {};
	for (const [code, row] of Object.entries(LAYOUT.rows)) rows[code] = [...row, null];
	rows.KeyK = [null, null, null, null, 'z'];
	rows.Tab = [null, null, null, null, 'z'];
	const levelled = { id: 'test', rows, levels: LEVELS, modifiers: MODIFIERS };
	const tables = E.ngramsFromText(`${TEXT}zaz zz`);
	for (const keyboard of ['iso', 'ansi'])
		assert.deepStrictEqual(
			S.scoreAll(levelled, tables, { keyboard }),
			S.scoreAll(LAYOUT, tables, { keyboard }),
			keyboard
		);
});

// ===========================
// ======= 4/ Refusals =======
// ===========================

check('an unknown analyser is refused before the input is read', () => {
	const refusal = { name: 'Error', message: 'analyser_scores: unknown analyser nope' };
	assert.throws(() => S.score('nope', null, null), refusal);
	assert.throws(() => S.fidelity('nope', E.ngramsFromText(TEXT)), refusal);
});

check('an unknown fingering, board or profile is refused by every analyser', () => {
	const tables = E.ngramsFromText(TEXT);
	assert.throws(() => S.score('cyanophage', LAYOUT, tables, { fingering: 'mine' }), {
		message: 'analyser_scores: unknown fingering mine'
	});
	assert.throws(() => S.score('cyanophage', LAYOUT, tables, { keyboard: 'nope' }), {
		message: 'layout_analysis: unknown keyboard nope'
	});
	// Checked even where the official fingering does not read it.
	assert.throws(
		() => S.score('cyanophage', LAYOUT, tables, { profile: { fingers: { KeyA: 'sixth' } } }),
		{ name: 'AnalysisError' }
	);
});

check('textTables needs a text', () => {
	for (const input of [undefined, null, 7, {}])
		assert.throws(() => S.textTables(input), {
			message: 'analyser_scores: textTables needs a text'
		});
});
